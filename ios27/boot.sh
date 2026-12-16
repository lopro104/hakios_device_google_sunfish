#!/bin/bash
# Boot iOS 27.2 on the Pixel 4a from RAM. Nothing is flashed: a reboot gives the phone back to Android.
#
#   ios27/boot.sh ["extra boot-args"]        an extra argument replaces the default of the same name
#
# Start with the phone in its bootloader (hold volume down + power), connected by USB. The script starts U-Boot and the
# HakiOS loader with `fastboot boot` (ios27/out/boot26.img), then sends the kernel and the RAM disk to the loader, which
# appears on USB as the fastboot device "xnuloader". The lock screen comes about 90 s later; Wi-Fi a minute or two after.
# To boot again: hold power until the phone is off, start it into the bootloader, run this again. If the loader is
# already running (a previous run returned to it), only the second half is done.
#
# The boot arguments are explained one by one in ios27/BOOT-ARGS.md.
set -euo pipefail
. "$(cd "$(dirname "$0")" && pwd)/env.sh"
K=$XNU_SRC/BUILD/obj/mach.development.bcm2837
for f in "$K" "$IOS/dsuboot.apfs" "$OUT/boot26.img"; do [ -f "$f" ] || { echo "boot.sh: no $f: run ios27/build.sh" >&2; exit 1; }; done

# this phone's made-up iPhone identity: one seed, kept in ~/.config/hakios/identity/sunfish (never in a repository);
# without the same one every boot the phone is another iPhone each time and SpringBoard renders all its icons again
IDENTITY=$(python3 "$HAKIOS/tools/identity.py" sunfish | head -1)
read -r VAR_FIRST _ < <(darwin_layout) || { echo "boot.sh: no darwin.json: run ios27/storage.sh" >&2; exit 1; }
# /private/var on the flash, in darwin from the data volume's block on (ufs_var_first): DATA=apfs (the default) an APFS volume the first
# boot makes by itself (var_apfs=1); DATA=hfs a journaled HFS Plus volume made beforehand (var_hfs=, BUILDING.md); an
# HFS Plus volume that is there is never written over by var_apfs
case ${DATA:-apfs} in
apfs) DATA_ARG=var_apfs=1 ;;
hfs) DATA_ARG=var_hfs=ufs_darwin_data ;;
*) echo "boot.sh: DATA=apfs or DATA=hfs" >&2; exit 1 ;;
esac

ARGS="cpus=8 bootcpu=7 vtimer_intid=19 loader_return_after=0 launchd_unsecure_cache=1 $IDENTITY
ufs=2 ufs_write=1 root_darwin=1 ufs_var_first=$VAR_FIRST $DATA_ARG
cpufreq=1 thermal=2 ddr=0
panel_autorefresh=1 panel_sleep=1 backlight=2 touchscreen=1 touch_delay=3 buttons=1
gpu=1 metal=1 metal_gmem_binning=1
pm6150_battery=1 torch=3 cam=5 haptic=5
mpss=1 wlanprobe=8 mpss_no_shutdown=1 bt=2
adsp=9 adsp_delay=40 amp_fw=1 fastrpc=1 sensors=0 sns=2"
ARGS=$(echo $ARGS)
for e in ${1:-}; do ARGS=$(echo " $ARGS " | sed "s/ ${e%%=*}=[^ ]*//"); done
# PRINT_ARGS=1: only print them (ios27/windows-kit.sh)
[ -z "${PRINT_ARGS:-}" ] || { echo "$ARGS"; exit 0; }

F="timeout 60 fastboot -s xnuloader"
if ! fastboot devices | grep -q xnuloader; then
	echo "waiting for the phone's bootloader (volume down + power)..."
	until [ "$(fastboot devices | grep -v xnuloader | wc -l)" -ge 1 ]; do sleep 1; done
	[ "$(fastboot devices | grep -v xnuloader | wc -l)" -eq 1 ] || { echo "boot.sh: more than one phone in fastboot" >&2; exit 1; }
	PHONE=$(fastboot devices | grep -v xnuloader | awk '{print $1}')
	[ "$(fastboot -s "$PHONE" getvar product 2>&1 | awk '/^product:/ {print $2}')" = sunfish ] || { echo "boot.sh: that is not a Pixel 4a" >&2; exit 1; }
	# every `fastboot boot` spends one of the active slot's boot tries: setting the same slot active refills them
	SLOT=$(fastboot -s "$PHONE" getvar current-slot 2>&1 | awk '/^current-slot:/ {print $2}')
	[ -n "$SLOT" ] && fastboot -s "$PHONE" set_active "$SLOT" > /dev/null 2>&1 || true
	echo "starting the loader (U-Boot + HakiOS loader, from RAM)..."
	fastboot -s "$PHONE" boot "$OUT/boot26.img"
	for i in $(seq 1 30); do fastboot devices | grep -q xnuloader && break; sleep 2; done
	fastboot devices | grep -q xnuloader || { echo "boot.sh: the loader did not show up on USB; hold power to restart the phone and try again" >&2; exit 1; }
elif ! $F getvar result 2>&1 | grep -q 'result: returned\|result: none\|result: $'; then
	# a loader whose kernel is still running: stop it first
	$F oem stop > /dev/null 2>&1 || true
	for i in $(seq 1 30); do timeout 5 fastboot -s xnuloader getvar result 2>&1 | grep -q returned && break; sleep 2; done
fi

# epoch= is the time the kernel starts (the phone has no clock of its own here): now, plus the upload (as long as the
# last one took) and ~2 s to the kernel
UP=$(cat "$OUT/.stage_secs" 2>/dev/null || echo 20)
python3 "$HAKIOS/arch/arm64/boot/mkpayload.py" -o "$OUT/payload.bin" --usb kernel="$K" ramdisk="$IOS/dsuboot.apfs" \
	"--cmdline=$ARGS ${1:-} epoch=$(( $(date +%s) + UP + 2 ))" > /dev/null
T0=$(date +%s)
$F stage "$OUT/payload.bin" > /dev/null 2>&1
echo $(( $(date +%s) - T0 )) > "$OUT/.stage_secs"
$F oem run > /dev/null 2>&1
echo "iOS 27 is starting ($(date +%T)): lock screen in about 90 s"
echo "the kernel's log, any time: fastboot -s xnuloader oem log && fastboot -s xnuloader get_staged log.txt"
