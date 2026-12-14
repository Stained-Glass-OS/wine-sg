#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The auto-suggest list under an edit (shell32's IAutoComplete) closes on Enter and stays closed,
# and a WS_EX_NOACTIVATE window has no taskbar button unless it asks with WS_EX_APPWINDOW, as on
# Windows ("does not appear on the taskbar by default") -- wine-sg 8461 and 8462, ledger i1512: mRemoteNG's
# Quick Connect left its suggestion list open over the window after connecting, with an untitled
# taskbar button of its own.
#   WINE=/opt/wine-sg/bin/wine test/acnoreopen-gate.sh   (SG_XDISPLAY=N to use Xvfb :N)
# Mutants: SG_MUTANT_AC_RETURN_REOPENS (shell32 autocomplete.c), SG_MUTANT_NOACTIVATE_BUTTON
# (explorer systray.c).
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
for t in Xvfb $MINGW; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
T=$(mktemp -d /var/tmp/sg-acnoreopen.XXXXXX)
export WINEPREFIX="$T/pfx" WINEDEBUG=-all WINESERVER
export WINEDLLOVERRIDES="mscoree,mshtml=;$WINEDLLOVERRIDES"
unset DISPLAY XAUTHORITY
XP=
# shellcheck disable=SC2317  # invoked via trap
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/probe.exe" "$HERE/acnoreopen-probe.c" -lole32 -luuid 2>"$T/cc.log" ||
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
printf '%s\n' "$out" | grep -q '^typed-shown=1$' || fail "typing did not show the suggestions (the probe proves nothing)"
printf '%s\n' "$out" | grep -q '^after-enter-shown=0$' && pass "Enter closes the suggestions, and they stay closed" \
    || fail "the suggestions are open again after Enter"
printf '%s\n' "$out" | grep -q '^retyped-shown=1$' || fail "typing again did not show them"
printf '%s\n' "$out" | grep -q '^button=suggest$' && fail "the suggestion list has a taskbar button" \
    || pass "the suggestion list has no taskbar button"
printf '%s\n' "$out" | grep -q '^button=noact$' && fail "a WS_EX_NOACTIVATE window has a button" \
    || pass "a WS_EX_NOACTIVATE window has none"
printf '%s\n' "$out" | grep -q '^button=noact-app$' && pass "...unless it asks with WS_EX_APPWINDOW" \
    || fail "the WS_EX_NOACTIVATE | WS_EX_APPWINDOW window has no button"
printf '%s\n' "$out" | grep -q '^button=top$' && pass "an ordinary window has its button" || fail "the ordinary window's button is missing"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
