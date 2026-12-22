#!/bin/bash
# U-Boot for the Pixel 4a, from nothing: sm7150-mainline's tree at the commit below, HakiOS's changes (common/), this
# phone's files (files/), built into u-boot/build-VARIANT/u-boot.bin where ios27/build.sh looks for it.
#
#   u-boot/build.sh [VARIANT]       sunfish_storage (the default: what ios27/ boots) or sunfish (touches no storage)
#
# U_BOOT: the tree, made if it is not there; default: u-boot/ in the directory that holds devices/sunfish (BUILDING.md 2).
# A tree that is there is built as it is: move it away for a fresh one. CROSS_COMPILE: an AArch64 GCC.
set -euo pipefail
URL=https://github.com/sm7150-mainline/u-boot
COMMIT=f8c04469e8284aa2f1691a30aa3b7dc59fa0b8cd
HERE=$(cd "$(dirname "$0")" && pwd)
UB=${U_BOOT:-$(cd "$HERE/../../.." && pwd)/u-boot}
VARIANT=${1:-sunfish_storage}
[ -f "$HERE/files/configs/hakios_${VARIANT}_defconfig" ] || { echo "u-boot/build.sh: no variant $VARIANT" >&2; exit 1; }
if [ -z "${CROSS_COMPILE:-}" ]; then
	for c in aarch64-linux-gnu- aarch64-none-elf- aarch64-elf-; do
		command -v "${c}gcc" > /dev/null && { CROSS_COMPILE=$c; break; }
	done
	[ -n "${CROSS_COMPILE:-}" ] || { echo "u-boot/build.sh: no AArch64 GCC on PATH (CROSS_COMPILE=...)" >&2; exit 1; }
fi
# Fedora 46 keeps the cross linker and its kin in /usr/aarch64-linux-gnu/bin under their short names: named here as U-Boot calls them
if ! command -v "${CROSS_COMPILE}ld" > /dev/null && [ -x "/usr/${CROSS_COMPILE%-}/bin/ld" ]; then
	NAMED=$(mktemp -d)
	trap 'rm -rf "$NAMED"' EXIT
	for t in "/usr/${CROSS_COMPILE%-}/bin/"*; do ln -s "$t" "$NAMED/$CROSS_COMPILE$(basename "$t")"; done
	PATH=$PATH:$NAMED
fi
for t in gcc ld objcopy; do
	command -v "$CROSS_COMPILE$t" > /dev/null || { echo "u-boot/build.sh: no $CROSS_COMPILE$t on PATH (GCC and binutils for AArch64 are separate packages on some systems)" >&2; exit 1; }
done
if [ ! -e "$UB" ]; then
	# (made beside it and renamed at the end: a download that broke off is not taken for a tree)
	rm -rf "$UB.new"
	git init -q "$UB.new"
	git -C "$UB.new" fetch -q --depth 1 "$URL" "$COMMIT"
	git -C "$UB.new" checkout -q FETCH_HEAD
	git -C "$UB.new" apply --whitespace=nowarn "$HERE/common/hakios.patch" "$HERE/common/openssl-no-engine.patch"
	cp -r "$HERE/common/files/." "$HERE/files/." "$UB.new/"
	mv "$UB.new" "$UB"
fi
make -C "$UB" -s O="$UB/build-$VARIANT" CROSS_COMPILE="$CROSS_COMPILE" "hakios_${VARIANT}_defconfig"
make -C "$UB" -s O="$UB/build-$VARIANT" CROSS_COMPILE="$CROSS_COMPILE" -j"$(nproc)"
ls -la "$UB/build-$VARIANT/u-boot.bin"
