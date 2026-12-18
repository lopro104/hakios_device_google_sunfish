#!/bin/bash
# ios27/install-eagl.sh [PHONE]: OpenGL ES for the applications that want it -- libhakios-eagl.dylib and Mesa's
# libOSMesa.8.dylib (16 MB in all) into /private/var/hakios/eagl on the phone's data volume. The boot image's
# /hakios/etc/inject.conf names the applications that get it (darwin/userland/root26-darwin.sh); the image itself has
# no room for Mesa. Kept across boots; gone with a wiped data volume, as the applications are (install-ipa.sh runs
# this again for one that wants it).
#
# Built by darwin/userland/eagl26.sh into $IOS/obj/eagl when not there yet (or REBUILD=1). PHONE as for install-ipa.sh.
# Each file goes up as NAME.new and is renamed: a signed library written over in place keeps the signature the kernel
# had cached for it, and dyld then skips it without a word.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/env.sh"
PHONE=${1:-${PHONE:-}}
[ -n "$PHONE" ] || { echo "install-eagl.sh: the phone address: ios27/install-eagl.sh ADDRESS (or PHONE=)" >&2; exit 1; }
DIR=/private/var/hakios/eagl
E=$IOS/obj/eagl
SSHOPT=(-o ConnectTimeout=8 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR)
[ -n "${SSH_PROXY:-}" ] && SSHOPT+=(-o "ProxyCommand=$SSH_PROXY")

if [ -n "${REBUILD:-}" ] || [ ! -f "$E/libhakios-eagl.dylib" ] || [ ! -f "$E/libOSMesa.8.dylib" ]; then
	(cd "$HAKIOS" && EAGL_DIR=$DIR bash darwin/userland/eagl26.sh)
fi
# (built for another place: the install names say where dyld looks)
# (grep -q would stop strings early, a failure under pipefail)
strings "$E/libhakios-eagl.dylib" | grep -c "^$DIR/libOSMesa.8.dylib$" > /dev/null ||
	{ echo "install-eagl.sh: $E was built for another place than $DIR: REBUILD=1" >&2; exit 1; }

ssh "${SSHOPT[@]}" "root@$PHONE" "mkdir -p $DIR && chmod 755 /private/var/hakios $DIR" </dev/null
for f in libOSMesa.8.dylib libhakios-eagl.dylib; do
	scp -O -q -p "${SSHOPT[@]}" "$E/$f" "root@$PHONE:$DIR/$f.new" </dev/null
	ssh "${SSHOPT[@]}" "root@$PHONE" "chmod 755 $DIR/$f.new && mv -f $DIR/$f.new $DIR/$f" </dev/null
done
echo "install-eagl.sh: $DIR on the phone; for: $(ssh "${SSHOPT[@]}" "root@$PHONE" \
	"grep '^$DIR/libhakios-eagl.dylib ' /hakios/etc/inject.conf | cut -d' ' -f2- | sed 's/%20/ /g'" </dev/null)"
