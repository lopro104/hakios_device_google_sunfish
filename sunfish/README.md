# Pixel 4a (sunfish) for HakiOS `common` (xnu-12377, Darwin 26/27)

The device package for upstream's new tree (oosexgang/hakios-xnu-kernel, branch `common`). The kernel with the
Pixel 4a's drivers is lopro104/hakios_kernel_google_sunfish, branch `sunfish-27`; `tools/device.py add sunfish --from
<this repository>` (or `ios27/build.sh board`) copies this directory into its `arch/arm64/boot/dts/sunfish/`.
How to build and boot: [../ios27/BUILDING.md](../ios27/BUILDING.md).

## State (iOS 27.3, 24C65, December 2026)

| What | State |
| --- | --- |
| Boot | From RAM: `fastboot boot` of U-Boot + the HakiOS loader, nothing flashed. Lock screen about 90 s after the kernel starts. |
| System | In the phone's own `darwin` partition (20 GiB or more) (`root_darwin=1`): the iOS system image, then the firmware container (modem, Wi-Fi). |
| Data | `/private/var` on the flash, in `darwin` after the system image (from 16 GiB on, or 8 GiB when `darwin` is smaller than 40 GiB): an HFS Plus volume (`var_hfs=`) or the APFS volume the first boot makes (`var_apfs=1`). APFS keeps what is written across a sudden reset (a file's data is pushed before its size is committed), and gives the volume's real UUID and creation date. |
| CPU | 8 cores, `bootcpu=7`, OSM frequency scaling (`cpufreq=1`), temperature limit (`thermal=2`). |
| Power at rest | Idle cores can power down (`cpuidle=0x7e`, PSCI CPU_SUSPEND; off by default). Touch, haptics, Bluetooth, the modem link, the audio DSP and Wi-Fi wait on their interrupts instead of polling: the idle home screen settles at ~53 C (was 60-62 C). `wakewho=1` and `kern.hakios.wakewho` show what still wakes the cores. |
| Display | Command-mode panel (`panel_autorefresh=1`); brightness slider and auto-brightness (`backlight=2`, light sensor). |
| Touch, buttons | FTM5 touch screen, power and volume keys. |
| Battery | Level and charging from the PM6150 (`pm6150_battery=1`), corrected toward the cell's voltage. The percentage is still often wrong. |
| GPU | Adreno 618 with the Metal plug-in built for it (`HAKIOS_METAL_CHIP=618`): Liquid Glass, blur, wallpapers. ~49 frames/s swiping the home screen. Every process gets Metal except Spotlight (`metal_off=`/`metal_all=` change that): Maps renders, Notes draws. Many Metal games do not draw everything right yet. OpenGL ES apps draw through Mesa (`ios27/install-eagl.sh`): Geometry Dash plays at 60 frames/s. |
| Wi-Fi | Scan, WPA2 join from Settings, DHCP, Safari, SSH (`mpss=1 wlanprobe=8`). 802.11ac with both antennas (866 Mbit/s link); about 250-360 Mbit/s down and 155 up over TCP. No power save on 5 GHz. |
| Bluetooth | WCN3990 over the UART (`bt=2`): on/off in Settings and Control Center, pairing, audio to Bluetooth headphones and speakers. |
| Sound | The speaker through the audio DSP (`adsp=9`): ringtones, clicks, video, music; both amplifiers run Cirrus's protection firmware (`amp_fw=1`) at the stock gain (the per-phone calibration from persist is not read yet). The microphone: see below. |
| Sensors | Accelerometer, gyroscope, light sensor (`fastrpc=1 sns=2`): auto-rotate, auto-brightness, and device motion for apps (about 14 updates/s). No compass yet: iOS is not given the magnetometer. |
| Flashlight, vibration | `torch=3`, `haptic=5`. |
| Video | H.264 and HEVC in hardware (Venus, `venus=7`) for VideoToolbox (YouTube plays through it). Frames are decoded straight into iOS's own buffers (no copy); `hakios_vzc=0` copies instead, `hakios_vdec=0` uses the software decoder. Encoding is in hardware too: Camera films in 1080p with sound (about 17 pictures/s so far), and screen recordings are saved to Photos (about 8 pictures/s in the one looked at). |
| Headphone jack | The WCD937x (`jack=1`): iOS switches to the headphones and back by itself, and the volume buttons work. Calls through it and a headset's microphone are not done. |
| Passcode | With `passcode=1` (off by default): set, change and turn off in Settings, lock and unlock, waiting times after wrong codes. It locks the screen; the data on the flash is NOT encrypted with it. |
| Apps | Decrypted apps install as user apps through installd: `ios27/install-ipa.sh APP.ipa PHONE` signs the bundle ad hoc and installs it into its own container, and it stays after a reboot. Apps in `/private/var/jb/Applications` (shown inside `/Applications`) are re-registered at every boot by `hakios-lsapps`, since LaunchServices drops them at each boot (`lsapps=0` skips that). Spotify, YouTube and others run. |
| Apple ID | The phone activates itself (hactivation, `STOREFRONT=1`); sign-in reaches Apple and stops at device attestation (anisette). |
| Cellular | With `baseband=1 modem_data=1` (off by default), one SIM: registration on 4G, SMS, and mobile data (pages load in Safari with Wi-Fi off; about 30-40 Mbit/s each way). iOS's own baseband manager boots the modem through the Qualcomm bridge (the iPhone 12's Mav20 firmware bundle, which you extract from its IPSW yourself), CommCenter's QMI clients talk to it, and the data goes through the IPA v4.2. Not tried yet: calls, the eSIM. |
| Camera | Both cameras (IMX363 back, IMX355 front) stream into `/dev/hakios-camera` (`cam=5`, powered only while used), and apps see both, with the usual video presets (640x480 up to 1080p60). Camera.app works on both cameras: live preview in the right shape, photos saved to Photos, colour tuning from the phone's own calibration, only the cameras the phone has (no 0.5x). Still rough: slow to start, colours off, grainy in the dark, no manual exposure. |
| Microphone | Apps record through iOS's own audio stack (AVAudioRecorder, tested with the permission granted; the permission prompt not yet seen). |
| Not yet | Siri (its circle shows, it cannot answer requests), the fingerprint sensor, booting without the PC. |

## How it was made

- `tools/boards.py new sunfish --soc sm7150 --dts phone.dts` from EvolutionX's dtb.img + dtbo.img (MP1.0 overlay
  applied with ufdt_apply_overlay), then filled in from the Darwin 16.5 port's measured values: loader fb-base
  0x9c000000, io window, GIC, PON on the PM6150; display clocks from msm-4.14's gcc/dispcc-sdmmagpie.c; OSM cpufreq
  domains.
- The kernel needs `vtimer_intid=19` (the SM7150's virtual timer PPI) and `panel_autorefresh=1`.
- `board.dts`'s `storage { }` is each phone's own (the `darwin` partition's GUIDs and LBAs): a template here,
  filled in by `ios27/storage.sh` into the kernel tree's copy, which is not in git.

## Traps

- Stopping the modem (PAS shutdown) never returns: run with `mpss_no_shutdown=1`, and restart the phone before the next
  run.
- A second GPU bring-up without a phone restart fails at step 16 (RSCC/PDC left programmed).
- The Metal plug-in must be built for the A618 (`HAKIOS_METAL_CHIP=618`); built for another chip it refuses the GPU.
  Its test kernels too (`make air-fixtures fixtures CHIP_ID=0x06010800` with an LLVM 20 `llvm-as`).
- The Bluetooth controller only answers once the modem runs (about a minute after boot); the service bluetoothd looks
  for is published from the start of the bring-up, so iOS waits for it instead of deciding there is no Bluetooth.
