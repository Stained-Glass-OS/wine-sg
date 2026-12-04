#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A program with no icon of its own shows the application icon (patches/sg/8340, ledger i1436), as
# Windows' File Explorer does, and the .exe type asked by attributes alone (SHGFI_USEFILEATTRIBUTES:
# WinDirStat's extension list) too; it was the blank file. test/exeicon-probe.c (built with no icon).
#   WINE=/opt/wine-sg/bin/wine test/exeicon-gate.sh
# Mutant: SG_MUTANT_EXE_NO_APP_ICON (dlls/shell32/iconcache.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-exeicon.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
unset DISPLAY WAYLAND_DISPLAY
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/exeicon-probe.exe" "$HERE/exeicon-probe.c" -lshell32 -lgdi32 -luser32 \
    || { echo "FAIL  probe did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
out=$(timeout -s KILL 120 "$WINE" "$T/exeicon-probe.exe" 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$out"
printf '%s\n' "$out" | grep -qx 'RESULT: PASS' && exit 0
printf '%s\n' "$out" | grep -q '^RESULT:' || echo "RESULT: FAIL"
exit 1
