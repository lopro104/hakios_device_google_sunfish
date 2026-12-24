# Building and booting iOS 27.2 on the Pixel 4a

This builds everything from source on a Linux PC and boots it with `fastboot boot`: U-Boot and the HakiOS loader run
from RAM, the kernel and its RAM disk come over USB, and the iOS system image is read from a partition of its own on
the phone's flash. A reboot without the PC gives you Android again.

> **Read this first.** You need an unlocked bootloader and root in Android. Step 7 changes the phone's partition table
> and **erases Android's user data**. Apple's files (the IPSW) and Google's and Qualcomm's firmware are never in these
> repositories: you take them from your own IPSW and your own phone. `ios27/firmware/` ends up holding your phone's
> radio calibration and IMEI: keep it private.

Tested on: Fedora 43 (x86-64), Pixel 4a running EvolutionX (Android 16, KernelSU), iOS 27.2 (24B119) for the iPhone 11.
The phone now runs iOS 27.3 (24C65), built the same way from that IPSW; this guide's file names are still 27.2's.

## 1. What you need

- A Pixel 4a (`sunfish`) with an unlocked bootloader, root in Android (KernelSU or Magisk; allow `su` for the shell),
  USB debugging on.
- A Linux PC with about 80 GB free, and: `git clang lld python3 perl make flex bison m4 autoconf automake gawk curl
  unzip mtools` plus `adb` and `fastboot` (Android platform tools), `7z` 23 or newer (reads
  APFS), [ipsw](https://github.com/blacktop/ipsw), and LLVM 20 (`llvm20` on Fedora: Mesa's compiler for the GPU).
- [theos](https://theos.dev/docs/installation-linux) in `~/theos` with its Linux toolchain and `iPhoneOS16.5.sdk`.
  The kernel repository's [Documentation/building.md](https://github.com/lopro104/hakios_kernel_google_sunfish/blob/sunfish-27/Documentation/building.md#linux)
  has the details and alternatives.
- The iOS 27.2 IPSW for the iPhone 11: `iPhone12,1_27.2_24B119_Restore.ipsw`.

## 2. Get the sources

Everything sits side by side in one directory (`ios27/env.sh` finds it there; `ios27/local.env` can move any part):

```sh
mkdir ios-port && cd ios-port
git clone -b sunfish-27 https://github.com/lopro104/hakios_kernel_google_sunfish hakios26      # kernel, loader, iOS side
git clone -b sunfish    https://github.com/lopro104/hakios_kernel_google_sunfish hakios-u-boot  # U-Boot and its tools
git clone -b sunfish-27 https://github.com/lopro104/hakios_device_google_sunfish hakios-u-boot/devices/sunfish
cd hakios-u-boot/devices/sunfish            # this repository: every command below runs from here
```

## 3. Unpack the IPSW

```sh
../../../hakios26/darwin/tools/unpack.sh ~/Downloads/iPhone12,1_27.2_24B119_Restore.ipsw ../../../ios27
```

This makes `ios-port/ios27/` (rootfs, cryptexes, shared cache, the iPhone's device tree). Then, once, the shared cache
without pointer authentication and with the FIPS self-test's values for this build:

```sh
cd ../../../hakios26
cc -O2 -o arch/arm64/tools/pacstrip arch/arm64/tools/pacstrip.c -lcrypto
arch/arm64/tools/pacstrip cache ../ios27/dyld-strip ../ios27/dyld/dyld_shared_cache_arm64e{,.[0-9]*}
python3 darwin/tools/fips26.py ../ios27/dyld-strip compute
python3 darwin/tools/motion26.py ../ios27/dyld-strip      # CoreMotion without a sensor processor
cd -
```

## 4. U-Boot

```sh
u-boot/build.sh
```

This downloads sm7150-mainline's U-Boot, puts HakiOS's changes and this phone's files on it, and makes
`hakios-u-boot/u-boot/build-sunfish_storage/u-boot.bin`. [u-boot/README.md](../u-boot/README.md) says what is in it.

## 5. Firmware from your phone

Boot the phone into Android, plug it in, then:

```sh
ios27/extract-firmware.sh
```

It copies (read only) the GPU, Bluetooth, audio DSP, sensors, modem and Wi-Fi firmware, the SoC's ids, the modem's own
partitions (`modemst1/2`, `fsg`, `fsc`) and the device tree of the boot partition into `ios27/firmware/` and
`prebuilt/` (both git-ignored). With an Android build or factory image at hand, `--vendor DIR --modem modem.img`
takes the common files from there instead; the phone-specific ones still come over adb.

## 6. Build

```sh
ios27/build.sh
```

The first run takes a long time (the kernel, Mesa, and a 4.4 GB system image). It makes:

- `ios27/out/boot26.img`: U-Boot and the loader, for `fastboot boot`
- `ios-port/ios27/dsuboot.apfs`: the RAM disk every boot sends (HakiOS's programs and the firmware above)
- `ios27/out/darwin27.img`: the iOS system image and the firmware container, for the `darwin` partition

`ios27/build.sh kernel dsuboot` and so on runs single steps; `SSH=1` adds an SSH server (see the comments in `build.sh`).

### Apple's baseband folder (mobile data)

With `baseband=1` iOS looks for the baseband firmware of the iPhone it thinks it is, an iPhone 12's `Mav20`. It is never
loaded into this phone's modem, but without it the phone searches for a network for ever. It is a zip inside the iPhone 12's
IPSW of the same iOS version (27.2's also works with 27.3):

```sh
ipsw download ipsw --device iPhone13,2 --build 24B119 --pattern 'Mav20.*bbfw$'
mkdir -p ios27/firmware/container/baseband/Mav20
unzip Mav20-*.bbfw -d ios27/firmware/container/baseband/Mav20      # wherever ipsw put it; 16 files, 117 MB
```

`ios27/build.sh darwin` then takes it into the firmware container. (A copy in `/private/var/hakios/baseband/Mav20` on the data
volume works too, but goes with it.)

## 7. The darwin partition

iOS lives in a partition named `darwin` (20 GiB or more; we split the space with Android, 54.8 GiB each), cut off the end of `userdata`. **This erases Android's data** (userdata
must be formatted again afterwards) and a mistake here can leave the phone unbootable until reflashed with a factory
image. There is no script for it: we did it once, by hand, and you should only do it if you know what a GPT is.

What has to be true at the end:

- LUN 0 (`/dev/block/sda`) has a partition named exactly `darwin` at the end of the space `userdata` used to have;
  `userdata` is smaller by as much. From 40 GiB on, its first 16 GiB are the system's, enough for the whole system image
  (`FULL=1`); a smaller one has 8 GiB for it, enough for the pruned image only. The data volume gets the rest.
- Its type GUID is Apple's APFS one (`7C3457EF-0000-11AA-AA11-00306543ECAC`).
- Nothing else moved: bootloaders, `modem`, `persist`, `modemst1/2`, `fsg` and everything before `userdata` untouched.

One way is `sgdisk` from a recovery with root (back up the table first with `sgdisk --backup`, delete and re-create
`userdata` with the same start and unique GUID but a nearer end, create `darwin` after it), then format `userdata` from
recovery. Then, back in Android:

```sh
ios27/storage.sh          # the partition's GUIDs and LBAs into board.dts and darwin.json (not in git)
ios27/build.sh kernel loader
```

## 8. Install the system image

From Android, with root, over adb. `darwin-write.py` checks the partition against `darwin.json` before it writes, writes
only inside `darwin`, and reads every block back:

```sh
cd ../../../hakios26
HAKIOS_BOARD=sunfish python3 darwin/tools/darwin-write.py plan  ../hakios-u-boot/devices/sunfish/ios27/out/darwin27.img 0
HAKIOS_BOARD=sunfish DARWIN_WRITE=yes python3 darwin/tools/darwin-write.py write ../hakios-u-boot/devices/sunfish/ios27/out/darwin27.img 0
cd -
```

Without root in Android (a phone just wiped, say): the bootloader refuses to flash `darwin` and fastbootd cannot open it, but
a recovery with "Enable ADB" (Advanced) gives a root shell after `adb root`. Check there that `by-name/darwin` has the size
and start in `darwin.json`, then send the image with `adb shell -T "dd of=/dev/block/by-name/darwin bs=1048576
conv=notrunc,fsync" < darwin27.img` and read it back with `sha256sum`. If the partition held something else before, boot once
with `var_apfs=format`.

Run it again whenever `ios27/build.sh` made a new `darwin27.img` (a new system image or new firmware).

## 9. Boot

Power the phone off, hold volume down + power for the bootloader, plug it in:

```sh
ios27/boot.sh
```

The lock screen comes about 90 seconds later. The first boot makes the data volume (`/private/var`), so it is slower.
Restarting the phone without the PC brings Android back. The kernel's log, at any time:
`fastboot -s xnuloader oem log && fastboot -s xnuloader get_staged log.txt`.

[BOOT-ARGS.md](BOOT-ARGS.md) explains every boot argument `boot.sh` passes.

To boot from Windows as well, `ios27/windows-kit.sh [DIR]` makes a folder with the built files, Google's
platform-tools and `boot.cmd` (a PowerShell copy of `boot.sh`, no Python needed); it holds the phone's identity, so keep
it private. Run it again after each build. Its README.txt covers the USB driver for the loader.

## Notes

- `DATA=hfs` in `ios27/local.env` keeps `/private/var` on an HFS Plus volume made beforehand (how the first install
  was done) instead of the APFS volume the first boot makes (`DATA=apfs`, the default, which has not been tried on a
  Pixel yet).
- The Metal driver is built for the Adreno 618 (`HAKIOS_METAL_CHIP=618`, `build.sh` does it). Built for another Adreno it
  refuses this GPU and everything draws in software, without Liquid Glass.
- The boot image `build.sh` makes uses the current loader as its USB payload; the image the port was developed with
  carried an older copy there (U-Boot starts the loader given with `-l`), so the two should behave the same: not yet
  confirmed on the phone.
