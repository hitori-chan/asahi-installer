#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# build.sh WORKDIR PACKAGE_URL: the Arch Linux Ports image the installer lays down, built as root on an aarch64 Arch
# system. Out of WORKDIR: arch.zip (esp/ and root.img) and installer_data.json, whose entry downloads PACKAGE_URL.
# The port's bootstrap, checked against its key, installs the packages of ./packages from ./pacman.conf's
# repositories. The image holds no password, machine ID or key: the first boot asks for the root password, makes
# the machine ID and pacman's keyring, and gives both filesystems new UUIDs (asahi-scripts' first-boot).
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
W=${1:?usage: build.sh WORKDIR PACKAGE_URL} URL=${2:?usage: build.sh WORKDIR PACKAGE_URL}
PORT=https://arch-linux-repo.drzee.net/arch
PORT_KEY=9B2C213B21883BB65CE2FB900CF25682E6BA0751
BOOTSTRAP=archlinux-bootstrap-latest-aarch64.tar.zst
ROOT_UUID=5e3c0a7a-6f0d-4d52-9a0e-0d6f27203a34 EFI_ID=3A34-2720

[ "$(id -u)" = 0 ] || { echo "build.sh: run as root" >&2; exit 1; }
[ "$(uname -m)" = aarch64 ] || { echo "build.sh: an aarch64 system builds the image" >&2; exit 1; }
mkdir -p "$W"
W=$(cd "$W" && pwd)
BOOT=$W/boot/root.aarch64 ROOT=$W/root IMG=$W/img
cleanup() (
	set +e
	for m in "$IMG" "$BOOT" "$ROOT"; do mountpoint -q "$m" && umount -R "$m"; done
	[ ! -d "$W/gnupg" ] || gpgconf --homedir "$W/gnupg" --kill all
	true
)
trap cleanup EXIT
cleanup
[ -z "$(findmnt -rno TARGET | grep "^$W/" || true)" ] || { echo "build.sh: mounts left under $W" >&2; exit 1; }
rm -rf "${W:?}/boot" "${W:?}/root" "${W:?}/img" "${W:?}/zip" "${W:?}/arch.zip" "${W:?}/gnupg"
mkdir -p "$W/boot" "$ROOT" "$IMG" "$W/zip/esp/EFI/BOOT" "$W/zip/esp/m1n1"
install -d -m 700 "$W/gnupg"

echo "== the port's bootstrap"
cd "$W"
curl -fsSL -O "$PORT/tarballs/os/aarch64/$BOOTSTRAP" -O "$PORT/tarballs/os/aarch64/$BOOTSTRAP.sig" \
	-o public.key "$PORT/extra/os/aarch64/public.key"
gpg --homedir "$W/gnupg" -q --batch --import public.key
SIG=$(gpg --homedir "$W/gnupg" --batch --status-fd 1 --verify "$BOOTSTRAP.sig" "$BOOTSTRAP" 2> /dev/null || true)
grep -q "^\[GNUPG:\] VALIDSIG .*$PORT_KEY" <<< "$SIG" || { echo "build.sh: the bootstrap's signature is not $PORT_KEY's" >&2; exit 1; }
bsdtar --numeric-owner -xpf "$BOOTSTRAP" -C "$W/boot"

echo "== the packages"
mapfile -t PKGS < "$HERE/packages"
cp "$HERE/pacman.conf" "$BOOT/etc/pacman.conf"
# a mount point of its own, or pacman finds no space to check
mount --bind "$BOOT" "$BOOT"
mount --bind "$ROOT" "$BOOT/mnt"
arch-chroot "$BOOT" pacman-key --init
# each repository's key, held to its fingerprint, before any package of it is installed; asahi-alarm's is taken out of
# its keyring package, which is only downloaded and opened until then
ALARM_KEY=12CE6799A94A3F1B5DDFFE88F576553597FB8FEB
sed 's/^SigLevel = Required.*/SigLevel = Never/' "$HERE/pacman.conf" > "$BOOT/etc/pacman-get.conf"
mkdir -p "$BOOT/keys"
arch-chroot "$BOOT" pacman --config /etc/pacman-get.conf -Syw --noconfirm --cachedir /keys asahi-alarm-keyring
rm "$BOOT/etc/pacman-get.conf"
bsdtar -xOf "$BOOT"/keys/asahi-alarm-keyring-*.pkg.tar.*[!g] usr/share/pacman/keyrings/asahi-alarm.gpg > "$BOOT/keys/asahi-alarm.gpg"
cp public.key "$BOOT/keys/archports.gpg"
for k in "archports:$PORT_KEY" "asahi-alarm:$ALARM_KEY"; do
	arch-chroot "$BOOT" pacman-key --add "/keys/${k%%:*}.gpg"
	arch-chroot "$BOOT" pacman-key --lsign-key "${k#*:}"
done
arch-chroot "$BOOT" pacman -Sy --noconfirm archports-keyring asahi-alarm-keyring
arch-chroot "$BOOT" pacman-key --populate archports asahi-alarm
# the packages' hooks write boot.bin into the image's ESP tree, not this machine's
mkdir -p "$ROOT/boot/efi/EFI/BOOT" "$ROOT/boot/efi/m1n1" "$ROOT/boot/grub" "$ROOT/etc"
touch "$ROOT/boot/efi/.builder"
# never the building machine's ESP: the package hook is off, and update-m1n1 runs below with its target given
mkdir -p "$ROOT/etc/default"
echo 'M1N1_UPDATE_DISABLED=1' > "$ROOT/etc/default/update-m1n1"
cat > "$ROOT/etc/mkinitcpio.conf" <<-'X'
	MODULES=()
	BINARIES=()
	FILES=()
	HOOKS=(base asahi udev microcode modconf kms keyboard keymap consolefont block filesystems fsck)
X
printf 'KEYMAP=us\n' > "$ROOT/etc/vconsole.conf"
arch-chroot "$BOOT" pacstrap -C /etc/pacman.conf /mnt "${PKGS[@]}"
cp "$HERE/pacman.conf" "$ROOT/etc/pacman.conf"
umount -R "$BOOT"

echo "== the system"
mount --bind "$ROOT" "$ROOT"
sed -i 's/^#en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' "$ROOT/etc/locale.gen"
arch-chroot "$ROOT" locale-gen
printf 'LANG=en_US.UTF-8\n' > "$ROOT/etc/locale.conf"
cat > "$ROOT/etc/fstab" <<-X
	UUID=$ROOT_UUID / ext4 rw,relatime,x-systemd.growfs 0 1
	UUID=$EFI_ID /boot/efi vfat rw,relatime,fmask=0077,dmask=0077,errors=remount-ro 0 2
X
printf '[zram0]\n' > "$ROOT/etc/systemd/zram-generator.conf"
echo '%wheel ALL=(ALL:ALL) ALL' > "$ROOT/etc/sudoers.d/wheel" && chmod 440 "$ROOT/etc/sudoers.d/wheel"
# asahi-scripts' first-boot ends by populating Arch Linux ARM's keyring, which the port has not: populated after it
mkdir -p "$ROOT/etc/systemd/system/first-boot.service.d"
cat > "$ROOT/etc/systemd/system/first-boot.service.d/ports.conf" <<-'X'
	[Service]
	ExecStart=
	ExecStart=-/usr/bin/first-boot
	ExecStart=/usr/bin/pacman-key --init
	ExecStart=/usr/bin/pacman-key --populate
X
arch-chroot "$ROOT" systemctl enable NetworkManager bluetooth systemd-timesyncd power-profiles-daemon first-boot
rm "$ROOT/etc/default/update-m1n1"
arch-chroot "$ROOT" update-m1n1 /boot/efi/m1n1/boot.bin
[ -s "$ROOT/boot/efi/m1n1/boot.bin" ] || { echo "build.sh: no boot.bin" >&2; exit 1; }
cp -r "$ROOT/usr/lib/grub/arm64-efi" "$ROOT/boot/grub/"
rm -f "$ROOT"/boot/grub/arm64-efi/*.module
arch-chroot "$ROOT" grub-editenv /boot/grub/grubenv create
# not in /tmp: arch-chroot mounts its own there
printf 'search.fs_uuid %s root\nset prefix=($root)/boot/grub\n' "$ROOT_UUID" > "$ROOT/boot/core.cfg"
arch-chroot "$ROOT" grub-mkimage -d /usr/lib/grub/arm64-efi -c /boot/core.cfg -p /boot/grub -O arm64-efi \
	-o /boot/core.efi ext2 fat part_gpt search
cp "$ROOT/boot/core.efi" "$W/zip/esp/EFI/BOOT/BOOTAA64.EFI"
cp "$ROOT/boot/efi/m1n1/boot.bin" "$W/zip/esp/m1n1/boot.bin"
rm -rf "$ROOT"/boot/core.* "$ROOT"/boot/efi/* "$ROOT/boot/efi/.builder" "$ROOT"/tmp/* "$ROOT"/var/cache/pacman/pkg/* \
	"$ROOT/etc/pacman.d/gnupg" "$ROOT"/var/log/journal/* "$ROOT/var/lib/systemd/random-seed" "$ROOT"/etc/ssh/ssh_host_*
echo uninitialized > "$ROOT/etc/machine-id"
umount -R "$ROOT"

echo "== the image"
SIZE=$(($(du -sm "$ROOT" | cut -f1) * 9 / 8 + 512))
truncate -s "${SIZE}M" "$W/zip/root.img"
mkfs.ext4 -q -b 4096 -U "$ROOT_UUID" -L arch "$W/zip/root.img"
mount -o loop "$W/zip/root.img" "$IMG"
cp -a "$ROOT/." "$IMG/"
arch-chroot "$IMG" grub-mkconfig -o /boot/grub/grub.cfg
grep -q "root=UUID=$ROOT_UUID" "$IMG/boot/grub/grub.cfg" || { echo "build.sh: grub.cfg does not boot $ROOT_UUID" >&2; exit 1; }
[ ! -e "$IMG/etc/pacman.d/gnupg" ] || { echo "build.sh: pacman's keys in the image" >&2; exit 1; }
[ "$(cut -d: -f2 "$IMG/etc/shadow" | grep -cE '^\$')" = 0 ] || { echo "build.sh: a password in the image" >&2; exit 1; }
umount "$IMG"
e2fsck -fn "$W/zip/root.img"
BYTES=$(stat -c %s "$W/zip/root.img")
(cd "$W/zip" && bsdtar --format zip -cf "$W/arch.zip" root.img esp)
[ "$(stat -c %s "$W/arch.zip")" -lt 2147483648 ] || { echo "build.sh: arch.zip is over GitHub's 2 GiB" >&2; exit 1; }
cat > "$W/installer_data.json" <<X
{
    "os_list": [
        {
            "name": "Arch Linux Ports (aarch64)",
            "default_os_name": "Arch Linux",
            "boot_object": "m1n1.bin",
            "next_object": "m1n1/boot.bin",
            "package": "$URL",
            "supported_fw": ["27.2"],
            "partitions": [
                {"name": "EFI", "type": "EFI", "size": "500MB", "format": "fat",
                 "volume_id": "0x${EFI_ID/-/}", "copy_firmware": true, "copy_installer_data": true, "source": "esp"},
                {"name": "Root", "type": "Linux", "size": "${BYTES}B", "expand": true, "image": "root.img"}
            ]
        }
    ]
}
X
ls -l "$W/arch.zip" "$W/installer_data.json"
