#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Root certificates over the upgrade from our Wine 10 (patches/sg/0042; David 2026-12-24: as Windows, an upgrade keeps
# what administrators added). Wine 10 recorded the roots it had imported itself (HKLM\Software\Wine\Crypt32); what is in
# the machine's store and not in that record an administrator or Group Policy added. Wine 12 has another record
# (HostImportedCertificates), and without it took everything for imported and deleted what the host has not.
#   kept:      an administrator's root: in the store, trusted, not taken for imported, also after the next starts
#   not kept:  a root Wine 10 had imported and the host has no more; any root when there is no valid record
#              (none, broken, or only one in the user's or the 32-bit registry view)
#   not added: a root that is on the record or was removed, and is not in the store
#   removed:   one an administrator removes after the upgrade stays removed
# test/rootupgrade-probe.c makes the Wine 10 prefix out of the tested one; WINE10=/path/to/wine (a Wine 10 of ours)
# does the real upgrade as well. In a VM, with a standard user and the package: test/rootupgrade-vm-gate.sh.
#   WINE=/opt/wine-sg/bin/wine test/rootupgrade-gate.sh
# Mutants (dlls/crypt32/rootstore.c): SG_MUTANT_ROOTS_WINE10_RECORD_IGNORED, SG_MUTANT_ROOTS_NO_RECORD_KEEPS.
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
for t in openssl x86_64-w64-mingw32-gcc i686-w64-mingw32-gcc; do command -v "$t" >/dev/null || { echo "SKIP: $t not installed"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-rootupgrade.XXXXXX)
export WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER TMPDIR=/var/tmp
W12=$WINE S12=$WINESERVER
cleanup() { for p in "$T"/p*; do [ -d "$p" ] || continue; WINEPREFIX="$p" "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$p"; done; rm -rf "$T"; }
trap cleanup EXIT INT TERM
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
x86_64-w64-mingw32-gcc -O1 -o "$T/p64.exe" "$HERE/rootupgrade-probe.c" -lcrypt32 -ladvapi32 -luser32 &&
i686-w64-mingw32-gcc -O1 -o "$T/p32.exe" "$HERE/rootupgrade-probe.c" -lcrypt32 -ladvapi32 -luser32 || { echo "FAIL  probe did not build"; exit 1; }
for c in admin gone removed listed later; do   # each a root of our own, on no host
    openssl req -x509 -newkey rsa:2048 -nodes -keyout "$T/key" -out "$T/pem" -days 2 -subj "/CN=Stained Glass Gate $c" \
        -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign" 2>/dev/null
    openssl x509 -in "$T/pem" -outform DER -out "$T/$c.der"
done
P() { (cd "$T" && timeout -s KILL 120 "$WINE" "./p${B:-64}.exe" "$@" 2>/dev/null </dev/null | tr -d '\r'); }
is() { [ "$2" = "$3" ] && pass "$1" || fail "$1: '$2', not '$3'"; }
stop() { "$WINESERVER" -k; "$WINESERVER" -w; }
KEPT="registry=1 trusted=1 imported=0" OUT="registry=0 trusted=0 imported=0"
prefix() { export WINEPREFIX="$T/$1"; mkdir -p "$WINEPREFIX"; timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w; }

prefix p1
for c in admin gone removed; do P add $c.der >/dev/null; done
P del removed.der >/dev/null
P wine10 record admin.der removed.der | sed 's/^/      /'; P list listed.der >/dev/null; stop
N=$(P count)
is "the first program of Wine 12: the administrator's root is kept" "$(P state admin.der)" "admin.der $KEPT"
is "... one Wine 10 had imported and the host has no more goes" "$(P state gone.der)" "gone.der $OUT"
is "... one an administrator had removed stays removed" "$(P state removed.der)" "removed.der $OUT"
is "... one that is only on the record is not added" "$(P state listed.der)" "listed.der $OUT"
stop
is "the next start: still kept" "$(P state admin.der)" "admin.der $KEPT"
is "... for a 32-bit program too" "$(B=32 P state admin.der)" "admin.der $KEPT"
is "... and no other certificate came or went" "$(P count)" "$N"
P add later.der >/dev/null; P del admin.der >/dev/null; stop
is "removed by an administrator after the upgrade: it stays removed" "$(P state admin.der)" "admin.der $OUT"
is "... and one added after it stays" "$(P state later.der)" "later.der $KEPT"

for how in none short text empty user; do
    P add admin.der >/dev/null; P wine10 $how admin.der | sed 's/^/      /'; stop
    is "no valid record ($how): nothing is kept on trust" "$(P state admin.der)" "admin.der $OUT"
done
P add admin.der >/dev/null; P wine10 record admin.der | sed 's/^/      /'; stop
is "a 32-bit program is the first after the upgrade: kept" "$(B=32 P state admin.der)" "admin.der $KEPT"
stop

if [ -n "${WINE10:-}" ] && [ -x "$WINE10" ]; then
    WINE=$WINE10 WINESERVER=$(dirname "$WINE10")/wineserver; export WINESERVER
    prefix p2
    for c in admin removed; do P add $c.der >/dev/null; done; P del removed.der >/dev/null; stop; P state admin.der >/dev/null; stop
    WINE=$W12 WINESERVER=$S12; timeout -s KILL 300 "$WINE" wineboot -u >/dev/null 2>&1; "$WINESERVER" -w
    is "a real Wine 10 prefix, upgraded: the administrator's root is kept" "$(P state admin.der)" "admin.der $KEPT"
    is "... the removed one stays removed" "$(P state removed.der)" "removed.der $OUT"
    stop; is "... after the next start too" "$(P state admin.der)" "admin.der $KEPT"
else echo "NOTE  no WINE10: the real upgrade was not run here"; fi
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
