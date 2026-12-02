#!/bin/bash
# The Pixel 4a's firmware for iOS 27, gathered into ios27/firmware/ (git-ignored: Google's and Qualcomm's files, and
# this phone's own data, are never committed). Same idea as LineageOS's extract-files (EvolutionX's
# device/google/sunfish/extract-files.py): take the blobs from the phone over adb, or from a vendor tree on disk.
#
#   ios27/extract-firmware.sh                     everything from the phone, booted into Android, over adb
#   ios27/extract-firmware.sh --vendor DIR --modem modem.img
#                                                 the common blobs from a vendor tree (DIR/firmware, DIR/etc/sensors:
#                                                 e.g. an Android build's vendor/google/sunfish/proprietary/vendor, or
#                                                 a mounted vendor.img) and the radio's modem.img (a FAT image: mtools);
#                                                 the phone's own part still from the phone over adb
#   --boot boot.img                               the Android device tree from this boot image (the stock one of a
#                                                 factory image) instead of the phone's boot partition
#
# What it makes:
#   firmware/image/       GPU (a615_zap.*, a618_gmu.bin, a630_sqe.fw), Bluetooth (crbtfw21.tlv, crnv21.bin) and the
#                         audio DSP (adsp.mdt, adsp.bNN): copied into the boot image's fw/
#   firmware/sensors-fw/  sensors/ (Android's /vendor/etc/sensors) and soc0/ (this phone's /sys/devices/soc0, without
#                         its serial number): what hakios-fastrpc serves the sensors DSP
#   firmware/container/   the firmware container written after the system image: modem/ (the modem partition's
#                         image/), tftp/wlanmdsp.mbn, wlan/bdwlan-sunfish.bin, the GPU's files, and rmtfs/ -- THIS
#                         PHONE'S modemst1, modemst2, fsg and fsc partitions, read (never written) under root: they
#                         hold its radio calibration and IMEI. Keep firmware/ private; never share or commit it.
#   ../prebuilt/          device-tree.dtb (the Android boot image's, which U-Boot is started with) and AOSP's
#                         mkbootimg.py: what tools/mkubootimg.py of the u-boot tree takes from here
#
# Needs: adb, and for rmtfs root in Android (KernelSU/Magisk: `su` for the shell). mtools for --modem.
set -e -o pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=$here/firmware
vendor= modem= boot=
while [ $# -gt 0 ]; do
	case $1 in
	--vendor) vendor=$2; shift 2 ;;
	--modem) modem=$2; shift 2 ;;
	--boot) boot=$2; shift 2 ;;
	-h|--help) sed -n '2,25p' "$0"; exit 0 ;;
	*) echo "extract-firmware.sh: unknown argument $1" >&2; exit 2 ;;
	esac
done
[ -n "$vendor" ] && [ -z "$modem" ] && { echo "extract-firmware.sh: --vendor needs --modem modem.img too" >&2; exit 2; }

IMAGE_FILES="a615_zap.mdt a615_zap.b00 a615_zap.b01 a615_zap.b02 a618_gmu.bin a630_sqe.fw crbtfw21.tlv crnv21.bin"
SOC0_FILES="family hw_platform machine platform_subtype platform_subtype_id platform_version raw_id raw_version revision soc_id vendor"
RMTFS="modemst1 modemst2 fsg fsc"

adb_ok() { adb get-state 2>/dev/null | grep -q device; }
adb_ok || { echo "extract-firmware.sh: no phone over adb: boot it into Android with USB debugging on" >&2; exit 1; }
[ "$(adb shell getprop ro.product.device | tr -d '\r')" = sunfish ] || { echo "extract-firmware.sh: the phone over adb is not a sunfish (Pixel 4a)" >&2; exit 1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/image" "$tmp/sensors-fw/soc0" "$tmp/container/modem" "$tmp/container/rmtfs" "$tmp/container/tftp" "$tmp/container/wlan"

# ---- the common blobs: from the vendor tree, or from the phone's /vendor
fetch() {       # fetch VENDOR_RELATIVE_PATH DEST
	if [ -n "$vendor" ]; then cp -a "$vendor/$1" "$2"; else adb pull "/vendor/$1" "$2" >/dev/null; fi
}
for f in $IMAGE_FILES; do fetch "firmware/$f" "$tmp/image/$f"; done
if [ -n "$vendor" ]; then
	cp "$vendor"/firmware/adsp.* "$tmp/image/"
	cp -a "$vendor/etc/sensors" "$tmp/sensors-fw/sensors"
else
	for f in $(adb shell 'ls /vendor/firmware/' | tr -d '\r' | grep '^adsp\.'); do adb pull "/vendor/firmware/$f" "$tmp/image/$f" >/dev/null; done
	adb pull /vendor/etc/sensors "$tmp/sensors-fw/sensors" >/dev/null
fi
fetch firmware/wlanmdsp.mbn "$tmp/container/tftp/wlanmdsp.mbn"
fetch firmware/bdwlan-sunfish.bin "$tmp/container/wlan/bdwlan-sunfish.bin"
if [ -n "$modem" ]; then
	command -v mcopy >/dev/null || { echo "extract-firmware.sh: --modem needs mtools (mcopy)" >&2; exit 1; }
	mcopy -n -i "$modem" '::/image/modem.*' '::/image/qdsp6m.qdb' '::/image/modemr.jsn' '::/image/version.cfg' "$tmp/container/modem/"
else
	# (the modem partition, mounted read-only by Android at /vendor/firmware_mnt)
	for f in $(adb shell 'ls /vendor/firmware_mnt/image/' | tr -d '\r' | grep -E '^(modem\.(mdt|b[0-9]+)|qdsp6m\.qdb|modemr\.jsn|version\.cfg)$'); do
		adb pull "/vendor/firmware_mnt/image/$f" "$tmp/container/modem/$f" >/dev/null
	done
fi
ls "$tmp/image"/adsp.mdt "$tmp/container/modem/modem.mdt" >/dev/null

# ---- this phone's own: soc0 (no serial_number) and the modem's file system partitions (read only, under su)
for f in $SOC0_FILES; do
	adb shell "cat /sys/devices/soc0/$f 2>/dev/null" | tr -d '\r' > "$tmp/sensors-fw/soc0/$f" || true
	[ -s "$tmp/sensors-fw/soc0/$f" ] || rm -f "$tmp/sensors-fw/soc0/$f"
done
stage=/data/local/tmp/hakios-rmtfs
for p in $RMTFS; do
	# dd reads the partition into a staging file the shell can pull; the staging file is removed again
	adb shell "su -c 'dd if=/dev/block/by-name/$p of=$stage bs=4096 2>/dev/null && chmod 644 $stage'" >/dev/null 2>&1 || true
	got=0; adb pull "$stage" "$tmp/container/rmtfs/$p.img" >/dev/null 2>&1 || got=1
	adb shell "su -c 'rm -f $stage'" >/dev/null 2>&1 || true
	[ $got -eq 0 ] || { echo "extract-firmware.sh: cannot read $p under su (root in Android is needed for the modem's partitions)" >&2; exit 1; }
done
cp "$tmp"/image/a6* "$tmp/container/"

# ---- for the boot image: the Android device tree (the boot image's header version 2 dtb section) and mkbootimg.py
prebuilt=$here/../prebuilt
mkdir -p "$prebuilt"
if [ -z "$boot" ]; then
	slot=$(adb shell getprop ro.boot.slot_suffix | tr -d '\r')
	stage=/data/local/tmp/hakios-boot
	adb shell "su -c 'dd if=/dev/block/by-name/boot$slot of=$stage bs=4096 2>/dev/null && chmod 644 $stage'" >/dev/null 2>&1 || true
	got=0; adb pull "$stage" "$tmp/boot.img" >/dev/null 2>&1 || got=1
	adb shell "su -c 'rm -f $stage'" >/dev/null 2>&1 || true
	[ $got -eq 0 ] || { echo "extract-firmware.sh: cannot read boot$slot under su (or give --boot boot.img)" >&2; exit 1; }
	boot=$tmp/boot.img
fi
python3 "$here/dtb-of-boot.py" "$boot" "$prebuilt/device-tree.dtb"
rm -f "$tmp/boot.img"
if [ ! -f "$prebuilt/mkbootimg.py" ]; then
	# AOSP's (Apache-2.0), standalone
	curl -fsSL 'https://android.googlesource.com/platform/system/tools/mkbootimg/+/refs/heads/main/mkbootimg.py?format=TEXT' |
		base64 -d > "$prebuilt/mkbootimg.py.new"
	mv "$prebuilt/mkbootimg.py.new" "$prebuilt/mkbootimg.py" && chmod +x "$prebuilt/mkbootimg.py"
fi

# made aside and moved over: a failure leaves the firmware/ that was there
rm -rf "$out.new" && mv "$tmp" "$out.new" && trap - EXIT
chmod -R go-rwx "$out.new"
rm -rf "$out" && mv "$out.new" "$out"
echo "extract-firmware.sh: $(find "$out" -type f | wc -l) files in $out (private: this phone's radio data is in container/rmtfs)"
