# shellcheck shell=bash
# Where the pieces of the Pixel 4a's iOS 27 build are. Sourced by build.sh, boot.sh and storage.sh; every path can be
# set before them, or once in ios27/local.env (git-ignored), e.g.
#     HAKIOS=$HOME/src/hakios_kernel_google_sunfish
#
# The default layout, all side by side in one directory (ios27/BUILDING.md):
#     hakios26/                 the kernel's repository, branch sunfish-27        (HAKIOS)
#     hakios-u-boot/            the same repository, branch sunfish: U-Boot and the boot image's tools (UBOOT_TREE)
#     hakios-u-boot/devices/sunfish/   this repository, checked out there too (mkubootimg.py looks for it)
#     ios27/                    the unpacked iOS 27.2 IPSW and everything built from it (IOS; darwin/tools/unpack.sh)
#     xnu-12377-hakios/         the kernel's assembled source tree (made by build.sh)
IOS27_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
[ -f "$IOS27_DIR/local.env" ] && . "$IOS27_DIR/local.env"
_top=$(cd "$IOS27_DIR/../.." && pwd)
# (this repository may sit inside hakios-u-boot/devices/ or beside the others)
case $_top in */devices) _top=$(cd "$_top/../.." && pwd) ;; esac
export HAKIOS=${HAKIOS:-$_top/hakios26}
export UBOOT_TREE=${UBOOT_TREE:-$_top/hakios-u-boot}
export IOS=${IOS:-$_top/ios27}
export XNU_SRC=${XNU_SRC:-$_top/xnu-12377-hakios}
export FIRMWARE=${FIRMWARE:-$IOS27_DIR/firmware}
export OUT=${OUT:-$IOS27_DIR/out}
unset _top
# where the data volume begins inside darwin, and darwin's size, in blocks of 4096: storage.sh's darwin.json
darwin_layout() {
	python3 -c 'import json, sys
d = json.load(open(sys.argv[1]))
print(d.get("data_first", 2097152), d["last"] - d["first"] + 1)' "$HAKIOS/firmware/sunfish/darwin.json"
}
