# The Pixel 4a's boot arguments, in plain words

`ios27/boot.sh` boots with the arguments below. To try another value for one boot, pass it:
`ios27/boot.sh "gpu=0 touch_delay=10"` replaces those two and keeps the rest.

Every argument the kernel knows (about 400) is listed, with the comment from its source, in the kernel repository's
[Documentation/boot-args.md](https://github.com/lopro104/hakios_kernel_google_sunfish/blob/sunfish-27/Documentation/boot-args.md).
That list is generated from the code, so it is always current; this page only explains the ones the Pixel uses.

## Starting up

| Argument | What it does |
| --- | --- |
| `cpus=8` | Use all eight CPU cores (the loader starts the other seven). |
| `bootcpu=7` | Run the kernel on core 7, a big core, and leave the loader's core to it. |
| `vtimer_intid=19` | Which interrupt the CPU timer uses on this SoC (19 on the SM7150; the default is wrong here). |
| `loader_return_after=0` | Never hand the phone back to the loader on a timer. A number N returns after N seconds, with the log: useful for tests. |
| `launchd_unsecure_cache=1` | Let launchd read its list of system services without Apple's signature, which this kernel cannot check. |
| `identity=SEED` | The seed the made-up iPhone identity (serial number, ECID, Wi-Fi and Bluetooth addresses) is made from. `boot.sh` makes one per phone the first time and keeps it in `~/.config/hakios/identity/sunfish`. **Without it the phone is a different iPhone at every boot** and SpringBoard redraws every icon. |
| `epoch=...` | The current time, added by `boot.sh`: the phone has no clock the kernel can read yet. |

## Storage

| Argument | What it does |
| --- | --- |
| `ufs=2` | The kernel reads the phone's flash through the loader's storage service. |
| `ufs_write=1` | Allow writes, and only inside the `darwin` partition, past the system image. Nothing else on the flash can be written. |
| `root_darwin=1` | The iOS system image is the one in the `darwin` partition (not an Android DSU image). |
| `ufs_var_first=N` | The block of `darwin` where the data volume starts, from `darwin.json`: 4194304 (16 GiB in), or 2097152 (8 GiB in) when `darwin` is smaller than 40 GiB. |
| `var_apfs=1` | `/private/var` (settings, apps' data) on an APFS volume that the first boot creates by itself. `DATA=apfs`, the default. |
| `var_hfs=ufs_darwin_data` | `/private/var` on a journaled HFS Plus volume made beforehand instead. `DATA=hfs`. |
| `var_apfs=over_hfs` | Once, to move from `DATA=hfs` to APFS: the APFS volume is made over the HFS Plus one, whose data is lost. `var_apfs=1` never writes over it. |

## Speed and heat

| Argument | What it does |
| --- | --- |
| `cpufreq=1` | CPU frequency scaling: cores speed up under load and slow down when idle. |
| `thermal=2` | Watch the temperature sensors and lower the CPU's top speed when the phone gets hot. |
| `ddr=0` | Don't vote for extra memory bandwidth (it only added heat). |

## Screen, touch and buttons

| Argument | What it does |
| --- | --- |
| `panel_autorefresh=1` | Keep refreshing the panel by itself (it is a "command mode" panel that otherwise shows only what is pushed to it). |
| `panel_sleep=1` | Put the panel to sleep while the screen is off (and stop the display engine sending it frames): about 95 mA less while locked (565 -> 470 mA, measured). Without it the screen is only made black. |
| `backlight=2` | Brightness control: the slider in Control Center and Settings, auto-brightness, screen off when locked. |
| `touchscreen=1` | The touch screen (FTM5). |
| `touch_delay=3` | Start touch 3 seconds after the kernel. |
| `buttons=1` | Power and volume keys. |

## Graphics

| Argument | What it does |
| --- | --- |
| `gpu=1` | Start the Adreno 618 GPU (needs its firmware in the boot image). |
| `metal=1` | Give iOS the Metal driver: Liquid Glass, blur, wallpapers. With `gpu=0 metal=0` everything is drawn in software (slow, no glass). |
| `metal_off=NAME,...` | (optional) Processes that should draw in software anyway, e.g. to compare. |

## Power, light and vibration

| Argument | What it does |
| --- | --- |
| `pm6150_battery=1` | Battery level and charging from the PM6150 power chip. |
| `battery_limit_mv=3950` | Not on by default. Charges the battery to 3.95 V at most (any value from 3600 to 4450), for phones with the Lishen battery that can overheat: see [the battery](../README.md#the-battery-read-this-first). |
| `torch=3` | The flashlight (Control Center's button). |
| `haptic=5` | The vibration motor, for iOS's taps, vibrations and haptic feedback. |
| `usb_device=2` | Not on by default. The phone shows itself to a computer on the cable as a USB device whose connections go to iOS's own servers, as an iPhone's do. |
| `usb_id=VVVV:PPPP` | The USB IDs it gives (default `1209:0001`, a test ID that nothing recognises). Computers look for iPhones by Apple's (`05ac:12a8`): use those only for yourself, on your own phone, and don't share builds that have them. |

## Wi-Fi and Bluetooth

| Argument | What it does |
| --- | --- |
| `mpss=1` | Start the modem processor, which runs the Wi-Fi firmware. |
| `wlanprobe=8` | The full Wi-Fi bring-up: scan, join from Settings, internet. |
| `mpss_no_shutdown=1` | Don't try to stop the modem at shutdown (it hangs). |
| `bt=2` | Bluetooth: start the controller and hand it to iOS. `bt=0` turns it off. |

## Sound and sensors

| Argument | What it does |
| --- | --- |
| `adsp=9` | Start the audio DSP and give iOS the speaker (all 9 steps; lower numbers stop early for testing, `adsp=10` records from the microphone in the kernel only). |
| `adsp_delay=40` | Start the DSP 40 s after the kernel, once the modem is up (they share some hardware). |
| `fastrpc=1` | The channel the sensors DSP uses to read its configuration files. |
| `sensors=0` | The older in-kernel sensor driver: off, the user-space one below is used. |
| `sns=2` | Accelerometer, gyroscope and light sensor into iOS: auto-rotate and auto-brightness. |
