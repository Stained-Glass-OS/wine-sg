#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The mouse passes through a window answering HTTRANSPARENT to the window under it in its thread
# (patches/sg/8336, ledger i1432). File Explorer's info tip (a topmost tooltip, TTF_TRANSPARENT)
# took the right click meant for the row under it and the list saw no moves, whenever another
# topmost window -- the taskbar -- came between the tip and its owner in the z-order: win32u only
# tried the very next window, and only if it was the owner. test/mousethrough-probe.c under Xvfb
# (a real click through SendInput).
#
#   WINE=/opt/wine-sg/bin/wine test/mousethrough-gate.sh
# Mutant: SG_MUTANT_TRANSPARENT_NO_BELOW (dlls/win32u/message.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v Xvfb >/dev/null || { echo "SKIP: needs Xvfb"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: x86_64-w64-mingw32-gcc not installed"; exit 77; }
DPY=${SG_MOUSETHROUGH_DPY:-139}; XP=""
T=$(mktemp -d /var/tmp/sg-mousethrough.XXXXXX)
# before WINEPREFIX is set: sg_kill_prefix ends whatever carries it
Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER DISPLAY=":$DPY"
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -f "/tmp/.X$DPY-lock"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -o "$T/mousethrough-probe.exe" "$HERE/mousethrough-probe.c" -lgdi32 -luser32 \
    || { echo "FAIL  probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
out=$(cd "$T" && timeout -s KILL 120 "$WINE" "$T/mousethrough-probe.exe" 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$out"
printf '%s\n' "$out" | grep -qx 'RESULT: PASS' && exit 0
printf '%s\n' "$out" | grep -q '^RESULT:' || echo "RESULT: FAIL"
exit 1
