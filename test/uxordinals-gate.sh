#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# uxtheme's OpenNcThemeData (#49) and GetThemeClass (#74), exported by ordinal only (patches/sg/win32u/9975), 64- and
# 32-bit. Without entries of their own these ordinals were whichever exports the build gave the numbers: on Wine 12
# GetThemeBackgroundExtent, and NanaZip's file list lost its column header (a crash each time it was painted).
#   WINE=/opt/wine-sg/bin/wine test/uxordinals-gate.sh
# Mutant (dlls/uxtheme/msstyles.c): SG_MUTANT_NO_THEME_CLASS_NAME.
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
for t in x86_64-w64-mingw32-gcc i686-w64-mingw32-gcc; do
    command -v "$t" >/dev/null || { echo "SKIP: $t not installed"; exit 77; }
done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-uxordinals.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER TMPDIR=/var/tmp
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T" "${SG_GATE_HOME:-$T}"; }
trap cleanup EXIT INT TERM
sg_gate_display || exit $?
for a in x86_64 i686; do
    "$a-w64-mingw32-gcc" -O1 -o "$T/$a.exe" "$HERE/uxordinals-probe.c" -luxtheme -luser32 ||
        { echo "FAIL  the probe did not build"; exit 1; }
done
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
RC=0
for a in x86_64 i686; do
    echo "== $a"
    out=$(timeout -s KILL 120 "$WINE" "$T/$a.exe" 2>/dev/null </dev/null | tr -d '\r')
    printf '%s\n' "$out"
    printf '%s\n' "$out" | grep -qx 'RESULT: PASS' || RC=1
done
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
