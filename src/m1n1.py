# SPDX-License-Identifier: MIT

def build(src, dest, vars):
    if isinstance(vars, (list, tuple)):
        vars = b"".join(i.encode("ascii") + b"\n" for i in vars) + b"\0\0\0\0"

    with open(src, "rb") as fd:
        m1n1_data = fd.read()

    # macOS 27's mBoot places the next segment at the copied image's end and
    # panics unless that end is 16 KiB-aligned. m1n1 stops reading payloads at
    # the vars' four NULs, so zeros after them change nothing for it.
    data = m1n1_data + vars
    data += b"\0" * (-len(data) % 0x4000)

    with open(dest, "wb") as fd:
        fd.write(data)

def extract_vars(src):
    with open(src, "rb") as fd:
        m1n1_data = fd.read()

    try:
        vars = m1n1_data.split(b"STACKBOT")[1].split(b"\0")[0].decode("ascii")
    except Exception:
        return None

    return [i for i in vars.split("\n") if i]

def get_version(path):
    data = open(path, "rb").read()
    if b"##m1n1_ver##" in data:
        return data.split(b"##m1n1_ver##")[1].split(b"\0")[0].decode("ascii")
    else:
        return None
