#!/bin/bash
# This phone's darwin partition into the kernel's copy of board.dts ($HAKIOS/arch/arm64/boot/dts/sunfish/board.dts,
# not in git): its GUIDs and LBAs, read from the GPT of the first logical unit over adb (Android, root; read only).
# And $HAKIOS/firmware/sunfish/darwin.json (git-ignored), which darwin/tools/darwin-write.py checks before every write.
# Run once after the partition is made (BUILDING.md, "The darwin partition"), then ios27/build.sh kernel loader.
set -euo pipefail
. "$(cd "$(dirname "$0")" && pwd)/env.sh"
dts=$HAKIOS/arch/arm64/boot/dts/sunfish/board.dts
[ -f "$dts" ] || { echo "storage.sh: no $dts: ios27/build.sh board first" >&2; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
stage=/data/local/tmp/hakios-gpt
# LBA 0 to 5 of LUN 0 (sda): the protective MBR, the GPT header and its entries
adb shell "su -c 'dd if=/dev/block/sda of=$stage bs=4096 count=6 2>/dev/null && chmod 644 $stage'" >/dev/null 2>&1 || true
got=0; adb pull "$stage" "$tmp/gpt.bin" >/dev/null 2>&1 || got=1
adb shell "su -c 'rm -f $stage'" >/dev/null 2>&1 || true
[ $got -eq 0 ] || { echo "storage.sh: cannot read the partition table under su (root in Android is needed)" >&2; exit 1; }
mkdir -p "$HAKIOS/firmware/sunfish"
python3 "$IOS27_DIR/storage.py" "$tmp/gpt.bin" "$dts" "$HAKIOS/firmware/sunfish/darwin.json"
