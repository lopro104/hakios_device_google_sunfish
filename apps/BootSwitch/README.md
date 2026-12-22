# Boot Switch

Where the phone starts next: iOS again, Android (the other slot), Android's recovery, or the bootloader. The app only asks; the work is
done by `hakios-bootd` (hakios `components/bootswitch/bootd.m`), a root helper that listens to this app and no other, the kernel
(`kern.hakios.next_start`), the loader and U-Boot (`android_next`).

    apps/BootSwitch/build.sh
    ios27/install-ipa.sh apps/BootSwitch/build/BootSwitch.ipa PHONE

Android and the recovery make the other slot the active one: back to iOS with `ksu-module/` in Android, or `fastboot set_active a`.
The first version was written by Antigravity for the 16.5 port; it posted notifications, which any app could have done.
