#!/usr/bin/env python3
"""The device tree of an Android boot image (header version 2: its dtb section), which U-Boot's boot image is
started with (tools/mkubootimg.py: devices/sunfish/prebuilt/device-tree.dtb).

usage: dtb-of-boot.py BOOT.img OUT.dtb
"""
import struct
import sys

d = open(sys.argv[1], 'rb').read()
assert d[:8] == b'ANDROID!', 'not an Android boot image'
kernel, _, ramdisk, _, second, _, _, page, version = struct.unpack_from('<9I', d, 8)
assert version == 2, f'boot image header version {version}, not 2'
recovery_dtbo, = struct.unpack_from('<I', d, 1632)
size, = struct.unpack_from('<I', d, 1648)
pages = lambda n: (n + page - 1) // page * page
at = page + pages(kernel) + pages(ramdisk) + pages(second) + pages(recovery_dtbo)
assert d[at:at + 4] == b'\xd0\x0d\xfe\xed', 'no device tree where the header says'
open(sys.argv[2], 'wb').write(d[at:at + size])
print(f'{sys.argv[2]}: {size} bytes')
