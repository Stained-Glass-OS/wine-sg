#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A .dll (and .sys) file has our application extension icon, a page with a cog (patches/sg/8342,
# ledger i1438): dllfile had no DefaultIcon and shell32's library icon (154) was the blank page, so
# a .dll looked like any unknown file (WinDirStat's and File Explorer's lists). test/dllicon-probe.c.
#   WINE=/opt/wine-sg/bin/wine test/dllicon-gate.sh
# Mutant: SG_MUTANT_DLL_DOCUMENT_ICON (dlls/shell32/shell32.rc).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-dllicon.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
unset DISPLAY WAYLAND_DISPLAY
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/dllicon-probe.exe" "$HERE/dllicon-probe.c" -lshell32 -lgdi32 -luser32 \
    || { echo "FAIL  probe did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
out=$(timeout -s KILL 120 "$WINE" "$T/dllicon-probe.exe" 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$out"
printf '%s\n' "$out" | grep -qx 'RESULT: PASS' && exit 0
printf '%s\n' "$out" | grep -q '^RESULT:' || echo "RESULT: FAIL"
exit 1
