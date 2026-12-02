#!/bin/bash
# A folder to boot iOS 27 on the Pixel 4a from Windows: ios27/windows/ (boot.ps1, boot.cmd, README.txt), the built
# kernel, RAM disk and loader image, Google's platform-tools for Windows, and bootargs.txt -- boot.sh's arguments
# with this phone's identity in them, so the folder is private (never in a repository).
#
#   ios27/windows-kit.sh [DIR]        default /windows/hakios-sunfish (C:\hakios-sunfish when Windows is mounted there)
#
# DATA= (local.env) picks the data volume as in boot.sh. Run again after each build to bring the new kernel over.
set -euo pipefail
. "$(cd "$(dirname "$0")" && pwd)/env.sh"
DIR=${1:-/windows/hakios-sunfish}
K=$XNU_SRC/BUILD/obj/mach.development.bcm2837
for f in "$K" "$IOS/dsuboot.apfs" "$OUT/boot26.img"; do [ -f "$f" ] || { echo "windows-kit.sh: no $f: run ios27/build.sh" >&2; exit 1; }; done
mkdir -p "$DIR"
cp -L "$K" "$DIR/kernel"; cp "$IOS/dsuboot.apfs" "$DIR/dsuboot.apfs"; cp "$OUT/boot26.img" "$DIR/boot26.img"
cp "$(dirname "$0")"/windows/{boot.ps1,boot.cmd,README.txt} "$DIR/"
if [ ! -x "$DIR/platform-tools/fastboot.exe" ] && [ ! -f "$DIR/platform-tools/fastboot.exe" ]; then
	T=$(mktemp -d); curl -sSfL -o "$T/pt.zip" https://dl.google.com/android/repository/platform-tools-latest-windows.zip
	(cd "$T" && unzip -q pt.zip) && cp -r "$T/platform-tools" "$DIR/"; rm -rf "$T"
fi
# boot.sh's arguments, as it would pass them
ARGS=$(PRINT_ARGS=1 "$(dirname "$0")/boot.sh")
echo "$ARGS" > "$DIR/bootargs.txt"
echo "$DIR: ready (boot.cmd)"
