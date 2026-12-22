#!/bin/bash
# build/BootSwitch.ipa, for ios27/install-ipa.sh. Needs theos' iPhoneOS 16.5 SDK, xnu-clang and ldid (as the port's other programs)
# and Pillow for the icon.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
export PATH="$HOME/hakios/xnu-deps/host/bin:$HOME/theos/toolchain/linux/iphone/bin:$PATH"
rm -rf build/Payload build/BootSwitch.ipa
app=build/Payload/BootSwitch.app
mkdir -p "$app"
xnu-clang -arch arm64 -isysroot "$HOME/theos/sdks/iPhoneOS16.5.sdk" -miphoneos-version-min=16.0 -O1 -Wall -fobjc-arc \
	-framework UIKit -framework Foundation main.m -o "$app/BootSwitch"
cp Info.plist "$app/"
python3 -I - "$app" <<'PY'
import sys
from PIL import Image, ImageDraw
n = 1024
im = Image.new('RGB', (n, n))
d = ImageDraw.Draw(im)
for y in range(n):
    t = y / n
    d.line([(0, y), (n, y)], fill=(int(64 - 34 * t), int(140 - 60 * t), int(255 - 45 * t)))
def arrow(y, right, fill):
    a, b, h = 210, 814, 58
    s = 1 if right else -1
    tip, tail = (b, a) if right else (a, b)
    d.rounded_rectangle([min(tail, tip - s * 130), y - h // 2, max(tail, tip - s * 130), y + h // 2], h // 2, fill=fill)
    d.polygon([(tip, y), (tip - s * 190, y - 135), (tip - s * 190, y + 135)], fill=fill)
arrow(380, True, (255, 255, 255))
arrow(644, False, (190, 255, 205))
for name, size in (('AppIcon60x60@2x.png', 120), ('AppIcon60x60@3x.png', 180)):
    im.resize((size, size), Image.LANCZOS).save(f'{sys.argv[1]}/{name}')
PY
# "made with the iOS 27 SDK": UIKit draws an application linked against an older one the way that iOS looked (alerts, bars, lists)
python3 -I - "$app/BootSwitch" <<'PY'
import struct, sys
data = bytearray(open(sys.argv[1], 'rb').read())
at, done = 32, 0
for _ in range(struct.unpack_from('<I', data, 16)[0]):
    cmd, size = struct.unpack_from('<II', data, at)
    if cmd == 0x32:                     # LC_BUILD_VERSION: platform, minos, sdk
        struct.pack_into('<I', data, at + 16, 27 << 16); done += 1
    elif cmd == 0x25:                   # LC_VERSION_MIN_IPHONEOS: version, sdk
        struct.pack_into('<I', data, at + 12, 27 << 16); done += 1
    at += size
assert done == 1, done
open(sys.argv[1], 'wb').write(data)
PY
ldid -S "$app/BootSwitch"
(cd build && zip -qr BootSwitch.ipa Payload)
ls -l build/BootSwitch.ipa
