#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The media types of a CD drive (patches/sg/3749), 64- and 32-bit, with a disc and without one. The drive is a
# file whose ioctls test/cdmediatypes-shim.c answers (LD_PRELOAD): no CD drive is needed or touched.
#   WINE=/opt/wine-sg/bin/wine test/cdmediatypes-gate.sh
# Mutant (dlls/mountmgr.sys/cdrom.c): SG_MUTANT_CD_NO_MEDIA_TYPES.
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
for t in gcc x86_64-w64-mingw32-gcc i686-w64-mingw32-gcc; do
    command -v "$t" >/dev/null || { echo "SKIP: $t not installed"; exit 77; }
done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-cdmediatypes.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
export TMPDIR=/var/tmp
{ gcc -shared -fPIC -O1 -o "$T/shim.so" "$HERE/cdmediatypes-shim.c" -ldl &&
    x86_64-w64-mingw32-gcc -O1 -o "$T/p64.exe" "$HERE/cdmediatypes-probe.c" &&
    i686-w64-mingw32-gcc -O1 -o "$T/p32.exe" "$HERE/cdmediatypes-probe.c"; } || { echo "FAIL  the probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINE" reg add 'HKLM\Software\Wine\Drives' /v d: /d cdrom /f >/dev/null 2>&1
"$WINESERVER" -w
truncate -s 1M "$T/cd"
mkdir "$T/disc"
ln -s "$T/cd" "$WINEPREFIX/dosdevices/d::"
ln -s "$T/disc" "$WINEPREFIX/dosdevices/d:"
export SG_FAKE_CD="$T/cd"
RC=0
for state in disc empty; do
    if [ "$state" = empty ]; then touch "$T/cd.empty"; fi
    for p in p64 p32; do
        echo "== $p, $state"
        out=$(LD_PRELOAD="$T/shim.so" timeout -s KILL 120 "$WINE" "$T/$p.exe" "$state" 2>/dev/null </dev/null | tr -d '\r')
        printf '%s\n' "$out"
        printf '%s\n' "$out" | grep -qx 'RESULT: PASS' || RC=1
    done
    "$WINESERVER" -k; "$WINESERVER" -w
done
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
