#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A click into a window another program put into its own window (SetParent without WS_CHILD:
# mRemoteNG's embedded PuTTY) activates it and gives it the keyboard, as on Windows -- the first
# non-child window up the chain is the one a click activates, not the root (wine-sg 8466, ledger
# i1513: typing reached mRemoteNG's PuTTY only until the first click into it). A click back into the
# host's own edit activates the host again.
#   WINE=/opt/wine-sg/bin/wine test/embedclick-gate.sh   (SG_XDISPLAY=N to use Xvfb :N)
# Mutant: SG_MUTANT_CLICK_ACTIVATES_ROOT (dlls/win32u/message.c).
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
T=$(mktemp -d /var/tmp/sg-embedclick.XXXXXX)
export WINEPREFIX="$T/pfx" WINEDEBUG=-all WINESERVER
export WINEDLLOVERRIDES="mscoree,mshtml=;$WINEDLLOVERRIDES"
unset DISPLAY XAUTHORITY
XP=
# shellcheck disable=SC2317  # invoked via trap
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -mwindows -o "$T/probe.exe" "$HERE/embedclick-probe.c"  2>"$T/cc.log" ||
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
printf '%s\n' "$out" | grep -qx 'before-focus=host-edit' || fail "the host's edit did not have the focus first (the probe proves nothing)"
printf '%s\n' "$out" | grep -qx 'after-embedded-click foreground=embedded focus=embedded' \
    && pass "a click into the embedded window activates it and gives it the keyboard" || fail "after the click into the embedded window: $(grep after-embedded "$WINEPREFIX/drive_c/probe.out" | tr -d '\r')"
printf '%s\n' "$out" | grep -qx 'after-host-click foreground=host' && pass "a click into the host's edit activates the host again" || fail "after the click into the host"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
