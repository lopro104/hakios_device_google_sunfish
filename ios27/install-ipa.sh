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
PHONE=${2:-${PHONE:-}}
[ -n "$PHONE" ] || [ -n "${SIGN_ONLY:-}" ] || { echo "install-ipa.sh: the phone address: ios27/install-ipa.sh APP.ipa ADDRESS (or PHONE=)" >&2; exit 1; }
LDID=${LDID:-$(command -v ldid || true)}
[ -x "$LDID" ] || { . "$HAKIOS/darwin/userland/env.sh"; }
command -v rcodesign >/dev/null || { echo "install-ipa.sh: rcodesign is needed" >&2; exit 1; }
SSHOPT=(-o ConnectTimeout=8 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR)
[ -n "${SSH_PROXY:-}" ] && SSHOPT+=(-o "ProxyCommand=$SSH_PROXY")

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
# Each bundle with code is signed on its own, innermost first, with its own entitlements and the app's team, then the
# app itself (rcodesign carries neither the team nor entitlements into nested bundles, and an extension is a process
# of its own). The team goes into the signature as the App Store's did: the kernel takes an ad hoc binary WITH a team
# for a third-party one, without for a platform binary (as Apple's are), and an app run as a platform binary is
# killed the first time it sets an exception port (crash reporters do). Bundles without code (resources) are left be.
exe_of() {
	python3 -I - "$1" <<'EOF'
import plistlib, sys, os
for p in ('Info.plist', 'Contents/Info.plist'):
    try:
        info = plistlib.load(open(os.path.join(sys.argv[1], p), 'rb'))
    except Exception:
        continue
    e = info.get('CFBundleExecutable')
    if e and os.path.isfile(os.path.join(sys.argv[1], e)):
        print(e)
    break
EOF
}
"$LDID" -e "$app/$exe" > "$work/entitlements.plist" 2>/dev/null || true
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
sign_bundle() {
	local dir=$1 x ents=$work/ents.$RANDOM.plist
	x=$(exe_of "$dir")
	[ -n "$x" ] || return 0
	local sign=(rcodesign sign --exclude '**' --team-name "$team")
	"$LDID" -e "$dir/$x" > "$ents" 2>/dev/null || true
	grep -q '<dict' "$ents" && sign+=(-e "$ents")
	"${sign[@]}" "$dir" >> "$work/sign.log" 2>&1 || { cat "$work/sign.log" >&2; exit 1; }
}
while IFS= read -r b; do
	sign_bundle "$b"
done < <(find "$app" -mindepth 1 -type d \( -name '*.appex' -o -name '*.framework' -o -name '*.app' -o -name '*.xpc' -o -name '*.bundle' \) |
    awk -F/ '{ print NF "\t" $0 }' | sort -rn | cut -f2-)
sign_bundle "$app"
if [ -n "${SIGN_ONLY:-}" ]; then          # (SIGN_ONLY=DIR: the signed bundle goes there, not to the phone)
	cp -a "$app" "$SIGN_ONLY/" && echo "install-ipa.sh: $SIGN_ONLY/$name" && exit 0
fi
echo "install-ipa.sh: $name signed; to the phone ($(du -sh "$app" | cut -f1))"
# (staged under its own name -- installd keeps the bundle's directory name -- and taken, not copied, by installd)
stage="/private/var/tmp/$name"
# (scp -r onto an existing directory would put the bundle inside it: an interrupted run leaves one)
if ssh "${SSHOPT[@]}" "root@$PHONE" "[ -e '$stage' ]" </dev/null; then
	echo "install-ipa.sh: $stage is already on the phone (an interrupted run?): move it away first" >&2
	exit 1
fi
scp -O -q -r -p "${SSHOPT[@]}" "$app" "root@$PHONE:'$stage'" </dev/null
ssh "${SSHOPT[@]}" "root@$PHONE" "/hakios/bin/hakios-install install '$stage'" </dev/null
# an application the image gives OpenGL ES (/hakios/etc/inject.conf names it for libhakios-eagl) gets the libraries
# too when the data volume lacks them (wiped since): install-eagl.sh
if ssh "${SSHOPT[@]}" "root@$PHONE" "grep -qE '^/private/var/hakios/eagl/libhakios-eagl.dylib (.* )?${exe// /%20}( |\$)' /hakios/etc/inject.conf &&
	! [ -f /private/var/hakios/eagl/libOSMesa.8.dylib ]" </dev/null; then
	echo "install-ipa.sh: $exe draws with OpenGL ES: its libraries to the phone too"
	"$(dirname "${BASH_SOURCE[0]}")/install-eagl.sh" "$PHONE"
fi
