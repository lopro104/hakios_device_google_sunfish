# U-Boot for the Pixel 4a

This is not HakiOS's base (v2026.07). Mainline does not have this SoC, so the base is [sm7150-mainline's U-Boot](https://github.com/sm7150-mainline/u-boot),
branch `tauchgang`, commit `f8c04469`, which has its clocks, pins and device tree. Everything on top of it is in this directory:

- `common/hakios.patch`, `common/files/`: HakiOS's changes to U-Boot, from [hakios-uefi](https://github.com/oosexgang/hakios-uefi)'s
  `u-boot/` as it was at `65621b6` (it has been reorganised since: board profiles, another base), with changes made for this phone:
  the slot check, `hakios next`, `hakios logo` and the RPMB pipe (`efi_hakios_rpmb.c`)
- `common/openssl-no-engine.patch`: U-Boot's host tools with an OpenSSL that has no engines (4.0)
- `files/`: the Pixel 4a's own

One script gets the base, puts these on it and builds (an AArch64 GCC with its binutils, bison, flex, and the headers of OpenSSL and GnuTLS are needed):

    u-boot/build.sh

It builds `sunfish_storage`, the variant the iOS boot uses, into `u-boot/build-sunfish_storage/u-boot.bin` of the directory that holds
`devices/sunfish`, where `ios27/build.sh` looks for it. `u-boot/build.sh sunfish` builds the other one.

The device tree is the fork's with the HakiOS payload reservation and every fixed carve-out of the phone's Android tree added.
No `scsi scan`, and the loader writes no log to storage on this phone: a first run with the `sunfish` variant touches no storage.

`sunfish_storage` is the same with `scsi scan` first, so the loader can read partitions. It leaves out EFI variable storage and fastboot flash, which could write once the disks are visible.
