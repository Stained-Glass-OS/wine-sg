#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# What a program paints over its title bar through GetWindowDC is not seen, as on Windows, where
# DWM draws the frame over it (wine-sg 8467, ledger i1515: Java SWT shells with a menu bar fill the
# window outside their client area and menu bar on WM_NCPAINT/WM_NCACTIVATE, and Angry IP Scanner's
# title bar was a blank strip). Its paint in the menu bar still shows, and so does its paint over the
# title bar of a window that turned DWM's frame off (DWMWA_NCRENDERING_POLICY), as on Windows.
#   WINE=/opt/wine-sg/bin/wine test/ncframe-gate.sh   (SG_XDISPLAY=N to use Xvfb :N)
# A window that took its title bar into its client area (WM_NCCALCSIZE) still paints it there.
# Mutants: SG_MUTANT_WINDOWDC_PAINTS_FRAME (dlls/win32u/dce.c), SG_MUTANT_FRAME_RGN_OVER_CLIENT (defwnd.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW=x86_64-w64-mingw32-gcc
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
for t in Xvfb xdotool $MINGW; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
T=$(mktemp -d /var/tmp/sg-ncframe.XXXXXX)
export WINEPREFIX="$T/pfx" WINEDEBUG=-all WINESERVER
export WINEDLLOVERRIDES="mscoree,mshtml=;$WINEDLLOVERRIDES"
unset DISPLAY XAUTHORITY
XP=
# shellcheck disable=SC2317  # invoked via trap
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -mwindows -o "$T/probe.exe" "$HERE/ncframe-probe.c" -ldwmapi  2>"$T/cc.log" ||
    { cat "$T/cc.log"; fail "probe did not build"; exit 1; }
if [ -n "${SG_XDISPLAY:-}" ]; then
    Xvfb ":$SG_XDISPLAY" -screen 0 1024x700x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
    echo "$SG_XDISPLAY" > "$T/display"; sleep 1
else
    Xvfb -displayfd 3 -screen 0 1024x700x24 -nolisten tcp 3>"$T/display" >/dev/null 2>&1 & XP=$!
    i=0; while [ ! -s "$T/display" ] && [ $i -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
fi
[ -s "$T/display" ] || { echo "SKIP: no display of our own"; exit 77; }
export DISPLAY=":$(cat "$T/display")"
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
cp "$T/probe.exe" "$WINEPREFIX/drive_c/probe.exe"
"$WINE" explorer /desktop=shell,1024x700 > "$T/explorer.out" 2>&1 &
sleep 8
"$WINE" explorer /desktop=shell,1024x700 'C:\probe.exe' 'C:\probe.out' >/dev/null 2>&1 &
i=0; while ! grep -q done=1 "$WINEPREFIX/drive_c/probe.out" 2>/dev/null && [ $i -lt 60 ]; do sleep 0.5; i=$((i + 1)); done
out=$(tr -d '\r' < "$WINEPREFIX/drive_c/probe.out" 2>/dev/null)
printf '%s\n' "$out" | sed 's/^/      /'
printf '%s\n' "$out" | grep -q '^done=1$' || { fail "the probe did not finish"; echo "RESULT: FAIL"; exit 1; }
val() { printf '%s\n' "$out" | sed -n "s/^$1 .*$2=\([0-9-]*\).*/\1/p"; }
cap=$(val shell caption-red); bar=$(val shell menubar-red); off=$(val ncrp-disabled caption-red)
[ "${cap:-1}" = 0 ] && pass "a program's paint over its title bar is not seen" || fail "the title bar was painted over: $cap red pixels"
[ "${bar:-0}" -gt 0 ] && pass "its paint in the menu bar is seen ($bar red pixels)" || fail "its paint in the menu bar was left out"
[ "${off:-0}" -gt 0 ] && pass "with DWM's frame turned off, its paint over the title bar is seen ($off)" || fail "DWMNCRP_DISABLED: the paint was left out"
own=$(printf '%s\n' "$out" | sed -n 's/^own-titlebar top-red=\([0-9]*\).*/\1/p')
[ "${own:-0}" -gt 0 ] && pass "a window that took its title bar into its client area paints it ($own)" || fail "an own title bar in the client area was left out"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
