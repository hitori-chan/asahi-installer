# Asahi Linux installer, for the M3 Max on macOS 27.2

A fork of [asahi-installer](https://github.com/AsahiLinux/asahi-installer) for one machine: the MacBook Pro 14"
M3 Max with the 14-core CPU (`j514map`, `t6034`). It refuses every other Mac. It is not Asahi Linux's: do not report
its problems to them. It is written with AI coding agents, as is [the project it belongs to](https://github.com/hitori-chan).

What it changes:

- **macOS 27.2's boot stub** (26B123) in place of 14.8.3's: a 3.5 GB stub, 27's restore layout, and BaseSystem from the
  running macOS's own Recovery, since 27's IPSW has it encrypted. The running macOS must be that same build; it is
  checked before any change to the disk.
- **The boot object padded to 16 KiB:** macOS 27's mBoot panics on an unaligned one.
- **m1n1** from [the fork](https://github.com/hitori-chan/m1n1/tree/m3).
- **One choice of system:** the UEFI environment (m1n1, U-Boot and an ESP, Asahi's package). Linux is installed from
  there.
- No usage reports are sent, and nothing here is released to Asahi's servers.

**Not tested as it is here:** the stub on the author's Mac was made by an earlier copy of these changes run by hand.
This tree has not been built or run on a Mac.

---

# Asahi Linux installer
The Asahi Linux installer provides a way to install [Asahi Linux](https://asahilinux.org)
on Apple Silicon Macs. These systems have a bespoke [boot process](https://asahilinux.org/docs/platform/introduction/)
that requires special considerations to support [alternative operating systems](https://asahilinux.org/docs/platform/open-os-interop/).
The Asahi Installer takes care of preparing the system for the installation,
downloading an image of the distribution to install and laying it on disk.

This repository provides the installer itself, supporting scripts, and the
`asahi_firmware` Python module (which is also used by [asahi-scripts](https://github.com/AsahiLinux/asahi-scripts)).

## Building
Run `./build.sh`, which will produce an installer tree under `releases/`. By
default this will build m1n1 with chainloading support. You can optionally set
`M1N1_STAGE1` to a prebuilt m1n1 stage 1 binary, and `LOGO` to a logo in icns format.
These are mostly useful for downstream distributions that would like to customize
or brand the installer. By default, the build will fetch required dependencies from
the Internet and cache them under `dl/`. If this isn't desired, place the required
files there before running the build.

## Bootstrapping and branding
The installer is meant to be executed via a bootstrap script. We provide reference
implementation for [local development](scripts/bootstrap.sh). Following
our [distribution guidelines](https://asahilinux.org/docs/alt/policy/), downstream
distributions are encouraged to host their own modified copy of these, alongside
their downstream build of the installer and their installation images. Downstreams
will also want to customize the variable definitions at the beginning of the script,
as those will be consumed by the installer and used for its branding. These include:

* `VERSION_FLAG`: a URI pointing to the `latest` file within the installer tree
* `INSTALLER_BASE`: a URL pointing to your installer tree
* `INSTALLER_DATA`: a URI pointing to your installer medatata file (see
  [asahi-installer-data](https://github.com/AsahiLinux/asahi-installer-data) for
  the one we're using for alx.sh)
* `INSTALLER_DATA_ALT`: optionally, a URI pointing to an alternative location for
  your installer metadata file; this can be useful in locations where the
  primary location might be blocked by local network policies
* `REPO_BASE`: a URI pointing to your OS images root (meaning, the parent folder
  of the relative paths referenced inside the metadata file)
* `REPORT`: a URI pointing to the stats server for installation metrics collection
* `REPORT_TAG`: a string used to identify your distribution for metrics collection

## License
Copyright The Asahi Linux Contributors

The Asahi Linux installer is distributed under the MIT license. See LICENSE for the
license text.

This installer vendors [python-asn1](https://github.com/andrivet/python-asn1), which
is distributed under the same license.
