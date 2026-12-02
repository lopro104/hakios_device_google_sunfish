HakiOS: boot iOS 27.2 on the Pixel 4a from Windows
=================================================

Nothing is flashed. Holding power until the phone is off and starting it normally gives Android back.

1. Turn the phone off, then hold volume down + power: the bootloader screen.
2. Connect it by USB.
3. Double-click boot.cmd (or in PowerShell: .\boot.ps1).
   The lock screen comes about 90 s later; Wi-Fi a minute or two after.

Extra boot arguments replace the defaults of the same name:  boot.cmd panel_sleep=0
The defaults are in bootargs.txt (made on Linux; they include this phone's iPhone identity, so keep this folder private).

USB drivers (first time only)
-----------------------------
Two USB devices take part:
 - the phone's bootloader (Google, "Android Bootloader Interface"): the Google USB driver,
   https://developer.android.com/studio/run/win-usb (or Windows Update usually finds it);
 - the HakiOS loader that boot26.img starts (fastboot name "xnuloader", USB ID 18D1:D00D).
   If boot.cmd says the loader did not show up and Device Manager has an unknown device
   (often "USB download gadget"): install WinUSB on it with Zadig (https://zadig.akeo.ie,
   Options > List All Devices, pick it, WinUSB, Install Driver). Then hold power to restart
   the phone into the bootloader and run boot.cmd again.

Kernel log, any time while iOS runs:
   platform-tools\fastboot -s xnuloader oem log
   platform-tools\fastboot -s xnuloader get_staged log.txt

This folder is a copy made on 2026-12-02; Linux's ios27/boot.sh stays the main way.
To bring a newer kernel over, copy the newer kernel / boot26.img / dsuboot.apfs here.
