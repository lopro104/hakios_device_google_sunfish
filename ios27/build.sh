#!/bin/bash
# Build iOS 27.2 for the Pixel 4a: the kernel, the loader, HakiOS's libraries and Metal driver, the small boot image and,
# with the firmware from extract-firmware.sh, the system and firmware image for the phone's darwin partition and the
# boot image `fastboot boot` starts. ios27/BUILDING.md says what has to be there first.
#
#   ios27/build.sh              all of it
#   ios27/build.sh STEP...      some: board kernel loader userland root dsuboot system darwin bootimg, and standalone (a start without a PC)
#
#   SSH=1        the job list with an SSH server (darwin/userland/ssh.sh; keys in ../ssh beside the kernel's repository)
#   FULL=1       with SYSTEM=1: everything Apple's system has (10.8 GB with 27.3: needs a bigger system part than 8.4 GB)
#   SYSTEM=1     make the iOS system image again even when $IOS/system27-metal.apfs is there (it takes a while)
#
# Paths: ios27/env.sh. What it makes: $IOS/dsuboot.apfs (the RAM disk boot.sh sends), $OUT/darwin27.img (what
# goes to the darwin partition, BUILDING.md "Installing"), $OUT/boot26.img (U-Boot and the loader).
set -euo pipefail
. "$(cd "$(dirname "$0")" && pwd)/env.sh"
REPO=$(cd "$IOS27_DIR/.." && pwd)
say() { printf '\n== %s\n' "$*"; }
die() { echo "build.sh: $*" >&2; exit 1; }
[ -d "$HAKIOS/kernel" ] || die "no kernel repository at $HAKIOS (HAKIOS=...; BUILDING.md)"
[ -d "$IOS/rootfs" ] && [ -e "$IOS/dyld" ] || die "no unpacked IPSW in $IOS (darwin/tools/unpack.sh; BUILDING.md)"
mkdir -p "$OUT"

steps=${*:-board kernel loader userland root dsuboot system darwin bootimg}

for step in $steps; do
case $step in
board)
	# the board package, brought into the kernel's tree once; a copy that is there already is kept: it may hold this
	# phone's storage { } (storage.sh)
	say "board package"
	if [ ! -f "$HAKIOS/arch/arm64/boot/dts/sunfish/board.dts" ]; then
		python3 "$HAKIOS/tools/device.py" add sunfish --from "$REPO"
	else
		echo "kept $HAKIOS/arch/arm64/boot/dts/sunfish (remove it to take this repository's again)"
	fi
	;;
kernel)
	say "kernel"
	if [ -d "$XNU_SRC" ]; then bash "$HAKIOS/kernel/assemble.sh" --update "$XNU_SRC"; else bash "$HAKIOS/kernel/assemble.sh" "$XNU_SRC"; fi
	bash "$HAKIOS/kernel/build.sh"
	;;
loader)
	say "loader"
	bash "$HAKIOS/arch/arm64/boot/build.sh"
	;;
userland)
	say "libraries and the Metal driver (Adreno 618)"
	(
		cd "$HAKIOS"
		. darwin/userland/env.sh
		[ "${SSH:-0}" = 1 ] && bash darwin/userland/ssh.sh
		# the earpiece is the upper speaker (0x40), the left channel; the microphone is at full level, an iPhone's 18 dB under it
		HAKIOS_EARPIECE=0 HAKIOS_MIC_SHIFT=3 bash darwin/userland/inj26.sh
		# CHIP=618: the A618's tables; the plug-in built for another Adreno refuses this one (no GPU, no Liquid Glass)
		HAKIOS_METAL_CHIP=618 bash darwin/userland/metal.sh
	)
	;;
root)
	say "the small image (/hakios)"
	jobs=$IOS27_DIR/rc.jobs
	[ "${SSH:-0}" = 1 ] && jobs=$HAKIOS/darwin/userland/rc.jobs.ssh
	# RC_JOBS=FILE: another job list for this build (a test run from boot, say, when no network will come up)
	[ -n "${RC_JOBS:-}" ] && jobs=$RC_JOBS
	# the empty data volume (var_apfs=1) as big as this phone's window: darwin from ufs_var_first on, less 3 blocks
	read -r var_first darwin_blocks < <(darwin_layout) || die "no darwin.json: run ios27/storage.sh first"
	( cd "$HAKIOS" && . darwin/userland/env.sh && RC_JOBS=$jobs VAR_APFS_BLOCKS=$((darwin_blocks - var_first - 3)) bash darwin/userland/root26-darwin.sh )
	;;
dsuboot)
	# the RAM disk of a boot: the small image, stage0dsu as /sbin/launchd (it mounts the system from the darwin
	# partition, boot-arg root_darwin=1), and the firmware the kernel and the sensors read from it
	say "the boot's RAM disk ($IOS/dsuboot.apfs)"
	for d in image sensors-fw/sensors sensors-fw/soc0; do
		[ -d "$FIRMWARE/$d" ] || die "no $FIRMWARE/$d: run ios27/extract-firmware.sh first (no GPU, sound, Bluetooth or sensors without it)"
	done
	(
		cd "$HAKIOS" && . darwin/userland/env.sh
		cd "$IOS"
		xnu-clang -arch arm64 -Os -static -nostdlib -ffreestanding -fno-stack-protector -fno-builtin -Wall -Wextra \
			-I"$HAKIOS/lib/libmini" -Wl,-e,_start -Wl,-pagezero_size,0x100000000 \
			-o obj/stage0dsu "$HAKIOS/init/stage0dsu.c" obj/mini.o obj/start.o
		rm -rf dsuboot-tree && cp -a root26-darwin-tree dsuboot-tree
		cp obj/stage0dsu dsuboot-tree/sbin/launchd && "$LDID" -Cadhoc -S dsuboot-tree/sbin/launchd
		mkdir -p dsuboot-tree/flash dsuboot-tree/dev dsuboot-tree/fw dsuboot-tree/sensors-fw
		# GPU, Bluetooth and audio DSP firmware: read raw by the kernel from the RAM disk's fw/
		cp "$FIRMWARE"/image/* dsuboot-tree/fw/
		# the video test clip, for user space too (hakios-vttest): it sees the firmware container on /hakios/fw
		mkdir -p dsuboot-tree/share && cp "$FIRMWARE"/image/venus-test*.h264 dsuboot-tree/share/ 2>/dev/null || true
		# the cameras' colour tuning (extract-firmware.sh): in share/ too, for cameracaptured sees the container on /hakios/fw
		cp "$FIRMWARE"/image/camera-*.isp dsuboot-tree/share/ 2>/dev/null ||
			echo "build.sh: no $FIRMWARE/image/camera-*.isp (extract-firmware.sh makes them): pictures without colour tuning" >&2
		# the sensors DSP's configuration and the SoC's ids (not in fw/: the firmware container is mounted over it)
		cp -r "$FIRMWARE/sensors-fw/sensors" "$FIRMWARE/sensors-fw/soc0" dsuboot-tree/sensors-fw/
		# ... and the modules the audio DSP loads as files: a phone call's echo canceller
		[ ! -d "$FIRMWARE/sensors-fw/dsp" ] || cp -r "$FIRMWARE/sensors-fw/dsp" dsuboot-tree/sensors-fw/
		python3 "$HAKIOS/tools/apfs/mkapfs.py" -o dsuboot.apfs hakios=dsuboot-tree | tail -1
	)
	;;
system)
	say "the iOS system image ($IOS/system27-metal.apfs)"
	if [ -f "$IOS/system27-metal.apfs" ] && [ "${SYSTEM:-0}" != 1 ]; then
		echo "kept (SYSTEM=1 makes it again)"
	else
		[ -d "$IOS/dyld-strip" ] || die "no $IOS/dyld-strip: BUILDING.md, \"The system image\" (pacstrip and fips26.py, once)"
		( cd "$HAKIOS" && LAUNCHDAEMONS="$IOS/jobs26" WORK="$IOS/image-tree-prune" \
			python3 darwin/tools/mkimage26.py $([ "${FULL:-0}" = 1 ] && echo --full || echo --prune) --metal "$IOS/system27-metal.apfs" )
	fi
	;;
darwin)
	# what the darwin partition holds from block 0: the system image, then the firmware container right after it
	# (stage0dsu mounts "/dev/ufs_darwin,c=1" on /hakios/fw): the modem's and the Wi-Fi's firmware, and this phone's
	# modem file system (rmtfs)
	say "the darwin partition's image ($OUT/darwin27.img)"
	[ -d "$FIRMWARE/container/rmtfs" ] || die "no $FIRMWARE/container: run ios27/extract-firmware.sh first"
	python3 "$HAKIOS/tools/apfs/mkapfs.py" -o "$OUT/fw.apfs" fw="$FIRMWARE/container" | tail -1
	# (the whole system image, when there is one: FULL=1; --reflink: no second copy of it on a disk that can share it)
	sys=$IOS/system27-full.apfs; [ -f "$sys" ] || sys=$IOS/system27-metal.apfs
	echo "system image: $sys"
	cp --reflink=auto "$sys" "$OUT/darwin27.img" && cat "$OUT/fw.apfs" >> "$OUT/darwin27.img"
	chmod 600 "$OUT/fw.apfs" "$OUT/darwin27.img"     # (this phone's radio data is in it: not to be shared)
	ls -la "$OUT/darwin27.img"
	;;
bootimg)
	# U-Boot and the HakiOS loader as an Android boot image for `fastboot boot`: started from RAM, nothing flashed
	say "the boot image ($OUT/boot26.img)"
	ub=$UBOOT_TREE/u-boot/build-sunfish_storage/u-boot.bin
	[ -f "$ub" ] || die "no $ub: build U-Boot first (BUILDING.md, \"U-Boot\")"
	[ -f "$UBOOT_TREE/devices/sunfish/prebuilt/device-tree.dtb" ] || die "no device tree in $UBOOT_TREE/devices/sunfish/prebuilt: run ios27/extract-firmware.sh with this repository checked out there"
	loader=$HAKIOS/arch/arm64/boot/loader.efi
	# the payload U-Boot hands the loader: "usb", the loader stays resident and takes boot.sh's payload over USB
	python3 "$HAKIOS/arch/arm64/boot/mkpayload.py" -o "$OUT/usb-payload.bin" --usb loader.efi="$loader" >/dev/null
	python3 "$UBOOT_TREE/tools/mkubootimg.py" -d sunfish -u "$ub" -l "$loader" -p "$OUT/usb-payload.bin" \
		--header-version 2 --pagesize 4096 -o "$OUT/boot26.img"
	# (no hash footer: that is for flashing, and pads the image to the partition's 64 MB, 3 s more to send at every boot)
	ls -la "$OUT/boot26.img"
	;;
standalone)
	# a start without a PC: U-Boot, the loader, the kernel and the RAM disk in one image, with boot.sh's arguments (STANDALONE_ARGS:
	# more of them). iOS itself is on the darwin partition already. Try it with `fastboot boot`, which writes nothing; not to be
	# published: this phone's made-up identity is in the arguments. No epoch=: init takes the time from the PMIC's clock and the
	# offset it keeps (/private/var/db/rtc-offset, written when boot.sh gives the time); an old epoch= would spoil both
	say "the boot image that needs no PC ($OUT/standalone.img)"
	ub=$UBOOT_TREE/u-boot/build-sunfish_storage/u-boot.bin; loader=$HAKIOS/arch/arm64/boot/loader.efi
	kernel=$XNU_SRC/BUILD/obj/mach.development.bcm2837
	for f in "$ub" "$loader" "$kernel" "$IOS/dsuboot.apfs"; do [ -f "$f" ] || die "no $f"; done
	args=$(PRINT_ARGS=1 bash "$IOS27_DIR/boot.sh" "${STANDALONE_ARGS:-}")
	python3 "$HAKIOS/arch/arm64/boot/mkpayload.py" -o "$OUT/standalone-payload.bin" kernel="$kernel" ramdisk="$IOS/dsuboot.apfs" \
		"--cmdline=$args ${STANDALONE_ARGS:-}" >/dev/null
	python3 "$UBOOT_TREE/tools/mkubootimg.py" -d sunfish -u "$ub" -l "$loader" -p "$OUT/standalone-payload.bin" \
		--header-version 2 --pagesize 4096 -o "$OUT/standalone.img"
	# the same for the boot partition: ABL gives up on a slot after 7 starts nothing marked successful (Android does it once it is up),
	# so U-Boot marks the active slot at each start. Only for flashing: with `fastboot boot` it would mark the slot Android is in
	printf 'hakios_start=setenv stdout serial; hakios slot successful; setenv stdout serial,vidconsole; hakios boot\n' > "$OUT/standalone.env"
	python3 "$UBOOT_TREE/tools/mkubootimg.py" -d sunfish -u "$ub" -l "$loader" -p "$OUT/standalone-payload.bin" --env "$OUT/standalone.env" \
		--header-version 2 --pagesize 4096 -o "$OUT/standalone-flash.img"
	chmod 600 "$OUT/standalone.img" "$OUT/standalone-flash.img" "$OUT/standalone-payload.bin"
	# the boot partition is 64 MiB, its last 64 KiB at most the hash footer's
	[ "$(stat -c %s "$OUT/standalone-flash.img")" -le $((64 * 1024 * 1024 - 65536)) ] || die "standalone-flash.img does not fit the boot partition"
	# (the hash footer pads it to the partition's size)
	avbtool add_hash_footer --image "$OUT/standalone-flash.img" --partition_size $((64 * 1024 * 1024)) --partition_name boot --algorithm NONE
	ls -la "$OUT/standalone.img" "$OUT/standalone-flash.img"
	;;
*) die "unknown step $step (board kernel loader userland root dsuboot system darwin bootimg standalone)" ;;
esac
done
say "done"
