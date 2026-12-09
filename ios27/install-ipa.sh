#!/bin/bash
# ios27/install-ipa.sh APP.ipa [PHONE]: an app installed on the phone as iOS installs one -- through installd, as a
# user application in its own container that LaunchServices keeps across boots (/private/var/jb/Applications and
# hakios-lsapps register "system" applications of the union mount, which LaunchServices drops at every boot).
#
# PHONE is the phone's address (or set PHONE=, or PHONE= in ios27/local.env); SSH as root with your key (SSH=1 builds).
# The IPA must be decrypted (a FairPlay-encrypted app does not start). Here, before it goes over:
#   - SC_Info (FairPlay's leftovers) is taken out;
#   - UISupportedDevices is taken out (a copy thinned for another iPhone lists only that one's models, and installd
#     refuses it on this phone, an iPhone12,1 / iPhone11,8 to iOS);
#   - the whole bundle is signed ad hoc with rcodesign, every framework and plug-in too, the resources sealed, the main
#     executable's own entitlements and the app's team kept (installd: "code signing enforcement is disabled", but it
#     still wants that; the team tells the kernel it is no platform binary).
# Needs: unzip, python3, rcodesign (github.com/indygreg/apple-platform-rs), ldid (darwin/userland/env.sh's).
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/env.sh"
IPA=${1:?usage: ios27/install-ipa.sh APP.ipa [PHONE]}
PHONE=${2:-${PHONE:?the phone address: ios27/install-ipa.sh APP.ipa ADDRESS (or PHONE=)}}
LDID=${LDID:-$(command -v ldid || true)}
[ -x "$LDID" ] || { . "$HAKIOS/darwin/userland/env.sh"; }
command -v rcodesign >/dev/null || { echo "install-ipa.sh: rcodesign is needed" >&2; exit 1; }
SSHOPT=(-o ConnectTimeout=8 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR)

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
unzip -q "$IPA" -d "$work"
chmod -R u+rwX "$work"           # (IPAs keep directories without x for their owner)
app=$(find "$work/Payload" -maxdepth 1 -name '*.app' | head -1)
[ -n "$app" ] || { echo "install-ipa.sh: no Payload/*.app in $IPA" >&2; exit 1; }
name=$(basename "$app")
rm -rf "$app/SC_Info"
exe=$(python3 -I - "$app/Info.plist" <<'EOF'
import plistlib, sys
path = sys.argv[1]
info = plistlib.load(open(path, 'rb'))
if info.pop('UISupportedDevices', None) is not None:
    plistlib.dump(info, open(path, 'wb'), fmt=plistlib.FMT_BINARY)
print(info['CFBundleExecutable'])
EOF
)
"$LDID" -e "$app/$exe" > "$work/entitlements.plist" 2>/dev/null || true
sign=(rcodesign sign)
grep -q '<dict' "$work/entitlements.plist" && sign+=(-e "$work/entitlements.plist")
# The app's team goes into the signature as its own did: the kernel takes an ad hoc binary WITH a team for a
# third-party one, without for a platform binary (as Apple's are), and an app run as a platform binary is
# killed the first time it sets an exception port (crash reporters do).
team=$(python3 -I - "$work/entitlements.plist" <<'EOF'
import plistlib, sys
try:
    e = plistlib.load(open(sys.argv[1], 'rb'))
except Exception:
    e = {}
t = e.get('com.apple.developer.team-identifier') or e.get('application-identifier', '').partition('.')[0]
print(t or 'HAKIOSAPPS')
EOF
)
sign+=(--team-name "$team")
"${sign[@]}" "$app" > "$work/sign.log" 2>&1 || { cat "$work/sign.log" >&2; exit 1; }
echo "install-ipa.sh: $name signed; to the phone ($(du -sh "$app" | cut -f1))"
# (staged under its own name -- installd keeps the bundle's directory name -- and taken, not copied, by installd)
stage="/private/var/tmp/$name"
scp -O -q -r -p "${SSHOPT[@]}" "$app" "root@$PHONE:'$stage'" </dev/null
ssh "${SSHOPT[@]}" "root@$PHONE" "/hakios/bin/hakios-install install '$stage'" </dev/null
