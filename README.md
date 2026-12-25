# Device: Qualcomm Technologies, Inc. SDMMAGPIE SoC (sunfish)

> **iOS 27.3 runs on the Pixel 4a**: home screen, touch, buttons, Wi-Fi, 4G mobile data and SMS, phone calls (new, with
> the boot-arg `voice_call=1`; the other side hears an echo on speakerphone; not over 4G yet), Personal Hotspot
> (new; tried with one Android phone), Bluetooth, the speaker and the microphone, the headphone jack (new: iOS switches to the
> headphones and back by itself; no calls through it and no headset microphone yet), both cameras (photos and video), screen recording (new), a screen passcode (new, with the boot-arg `passcode=1`; it locks the screen but encrypts nothing), location, sensors (auto-rotate, auto-brightness), flashlight, vibration, and the Adreno 618
> drawing Liquid Glass through Metal. Partial: the battery percentage is often wrong, and many Metal games draw with errors
> (the OpenGL game tested runs at 60 frames/s). Not working: fingerprint, compass, Apple ID.
> **To build and boot it: [ios27/BUILDING.md](ios27/BUILDING.md)**; what works: [sunfish/README.md](sunfish/README.md);
> the boot arguments in plain words: [ios27/BOOT-ARGS.md](ios27/BOOT-ARGS.md). The kernel is
> lopro104/hakios_kernel_google_sunfish, branch `sunfish-27`. The rest of this repository is the Darwin 16.5 port
> (the old tree).

## The battery: read this first

Some Pixel 4a batteries can overheat ([Google's page](https://support.google.com/pixelphone/answer/15701861)). Google's
Android update of January 2025 charges the affected ones, made by Lishen (LSN), to 3.95 V instead of 4.45 V. **iOS here
does not do that by itself**: without the option below the battery charges to about 4.45 V, whoever made it.

Which battery a phone has:

- in iOS, over SSH: `sysctl kern.hakios.battery_type`
- in Android, with root: `adb shell su -c cat /sys/class/power_supply/bms/battery_type`

`8230015901` is ATL (not affected), `8230020501` is LSN (affected).

With an LSN battery, or to go easy on any battery, add the boot argument `battery_limit_mv=3950`:

```sh
ios27/boot.sh "battery_limit_mv=3950"                                    # started from the PC
STANDALONE_ARGS="battery_limit_mv=3950" ios27/build.sh standalone        # built into the image that starts without one
```

The phone then runs about half as long on a charge, and shows 100 % at the limit. A battery fuller than the limit is let
down to it first, with the cable in too. This lowers the risk; it does not repair a battery. Stop using and charging a phone
whose battery swells or gets unusually hot.

Made by `tools/new-device.py` on 2026-11-04, from the file dtb. Edit it as the port goes.

| What | Value |
|---|---|
| Board (the tree's `model`) | Qualcomm Technologies, Inc. SDMMAGPIE SoC |
| Compatible | `qcom,sdmmagpie` |

## The SoC addresses

**This tree differs from the reference phone's** in 4 value(s) and lacks 5: `soc_smem`, `soc_ipa_stream`, `soc_ipa_stream_uc`, `soc_ipa_fw`, `soc_ipcc`, `soc_rsc`, `soc_cmd_db`, `soc_mpss_mem`, `modem_ipa_fw_at`. Those are this phone's own addresses; `soc.args` carries them to the kernel and the run scripts add the file to the command line.

| Argument | Value | Against the reference |
|---|---|---|
| `soc_ipa_base` | `0x1e40000` | the same as the reference |
| `soc_gsi_base` | `0x1e04000` | the same as the reference |
| `soc_ipcc` | `(not found)` | **missing**: the tree has no node this was read from; see the table in devices/redwood/README.md |
| `soc_aoss` | `0xc300000` | the same as the reference |
| `soc_rsc` | `(not found)` | **missing**: the tree has no node this was read from; see the table in devices/redwood/README.md |
| `soc_apps_smmu` | `0x15000000` | the same as the reference |
| `soc_cmd_db` | `(not found)` | **missing**: the tree has no node this was read from; see the table in devices/redwood/README.md |
| `soc_mpss_mem` | `(not found)` | **missing**: the tree has no node this was read from; see the table in devices/redwood/README.md |
| `modem_ipa_fw_at` | `(not found)` | **missing**: the tree has no node this was read from; see the table in devices/redwood/README.md |
| `soc_smem` | `0x86000000` | **differs from the reference** (`0x80900000`) |
| `soc_imem` | `0x14600000` | the same as the reference |
| `soc_ipa_stream` | `0x520` | **differs from the reference** (`0x480`) |
| `soc_ipa_stream_uc` | `0x522` | **differs from the reference** (`0x482`) |
| `soc_pas_mpss` | `0x4` | the same as the reference |
| `soc_pas_ipa` | `0xf` | the same as the reference |
| `soc_ipa_fw` | `ipa_fws` | **differs from the reference** (`yupik_ipa_fws`) |

`soc.args` is what `tools/soc-args.py` read out of the tree; `pull-soc.sh` makes it again from the phone on
adb. The run scripts add it to the kernel command line. Where each argument comes from in the tree:
`devices/redwood/README.md`.

## What is this phone's own

The kernel, loader and user space know nothing about a phone: addresses, interrupts, rails and firmware
come from its tree and its Android. What is written for one phone is the list below. The head of each file
says where its numbers came from; that is the map of what to rewrite.

- [ ] **UEFI**: the firmware that starts the loader: devices/redwood/uefi/ is a port of Mu-Silicium; the vendor's drivers are extracted from your own phone (uefi/README.md)
- [ ] **Display, buttons, touch**: drivers/input/hakios.input.c, hakios.buttons.c, hakios.goodix.c (the reference phone's controller; another phone has another)
- [ ] **Storage**: hakios.ufs.c and hakios.ufshc.c (UFS); a phone with eMMC needs another driver
- [ ] **CPU clocks**: hakios.cpufreq.c
- [ ] **GPU**: hakios.adreno.c (Adreno 642L here: another generation needs its own firmware and registers)
- [ ] **Wi-Fi**: hakios.wifi.c, hakios.lx.c and wifi/lx/ (the WCN6750 radio of the reference phone)
- [ ] **Audio and battery**: hakios.adsp.c, hakios.audio.c, hakios.sound.c, hakios.speaker.c, hakios.mic.c, hakios.battery.c
- [ ] **Cellular**: hakios.mpss.c, hakios.qmi.c, hakios.nas.c, hakios.ipa.c, hakios.cell.c; soc.args carries the addresses, the IPA layout is for IPA 4.11 (docs/cellular.md)
- [ ] **Haptics and cameras**: hakios.haptic.c, hakios.camera.c

## Is yours Barely Blue? Help wanted

iOS is told the phone's colour: the bootloader has a word for it, U-Boot keeps that word and the loader turns it into an
iPhone 11's number for the colour. The word of a Just Black phone is `BLK`, read on one. **The word of a Barely Blue one is not
known**, so on a blue phone iOS says "unknown" where it would name a colour, and nothing else is different. If you have one,
please open an issue with what this prints in Android (it is the colour only, nothing private):

```
adb shell getprop ro.boot.hardware.color
```

The iPhone 11 has no light blue, so tell us which of its colours you would like best: black, white, yellow, green, purple or
red. The list is `colors[]` in the common repository's `arch/arm64/boot/src/run.c`.

## Configuration

The kernel's settings are layered the way an Android kernel's are: the common kernel, the SoC's, this phone's
(`docs/configs.md`). Two short files make this phone a configuration:

    configs/sunfish.config          CONFIG_DEVICE="sunfish"   and whatever is true of this phone only
    configs/sunfish_defconfig       #include common_defconfig
                                   #include <the SoC's fragment: sc7280.config for the SC7280 family>
                                   #include sunfish.config

Then `make sunfish_defconfig`. Turn on only what this phone has been shown to do; `tools/hakios-config.py check` says what the
choice needs.

The drivers are part of the configuration too (`docs/drivers-config.md`): every one is built unless a configuration leaves it out,
and the addresses, pins and rails in each are the reference phone's. Leave out in `configs/sunfish.config` what has not been
ported to this phone yet (`# CONFIG_HAKIOS_GOODIX is not set`, ...; `configs/qemu_defconfig` leaves out all of them), and put
each one back when it has been made to work here. `tools/hakios-config.py show` lists what is built in.

## Firmware

Pulled from your own phone, never committed: `devices/redwood/pull-firmware.sh`, or
`pull-firmware-root.sh` where the firmware is readable by root only. Check with `make doctor`.

## Before you open a pull request

`tools/provenance-check.py` must pass: no vendor firmware, no UEFI drivers, no Apple files in the tree.

## The repository

A HakiOS device repository: what is true of this device and of no other. The kernel, the loader, the drivers and the tools are
the common repository's; the sm7150 family's facts are in `soc/`, carried with the device. How the three are put together:
[docs/porting/repositories.md](https://github.com/oosexgang/hakios-xnu-kernel/blob/main/docs/porting/repositories.md).

| File | What |
|---|---|
| `device.conf` | what the device is, and how far each part of it works: its page in the documentation is made from it |
| `configs/sunfish_defconfig` | the common kernel, the SoC's fragment, this device's: `make sunfish_defconfig` |
| `configs/sunfish.config` | what is this device's own: the drivers built in, the arguments it needs |
| `soc/` | its SoC family's layer (sm7150): `soc.conf`, `configs/sm7150.config`, the SoC's drivers; carried here so that this one repository is all the device needs |
| `drivers/` | drivers of its own, if it needs any (`drivers/<subsystem>/conf`, as in the common repository) |

Every phone driver of the common repository is left out to begin with: their addresses and pins are the phone they were written
for. Put one back in `configs/sunfish.config` when it has been made to work here, and say so in `device.conf`.

Check with `tools/hakios-device.py check sunfish`.

## Licence

MIT ([LICENSE](LICENSE)); the files that keep another licence are listed in [NOTICE](NOTICE).
