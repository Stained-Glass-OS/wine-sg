#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Hardware input stays in the order it came, also behind a low-level hook (wine-sg, server queue.c):
# Windows' input thread runs the WH_KEYBOARD_LL / WH_MOUSE_LL hooks on each event before it takes
# the next, so a click after a key press sees the key down. A key a hook held went on only when the
# hook answered while the click after it was queued at once, before it: Ctrl+click and Shift+click
# were plain clicks now and then (desktop icons, File Explorer, every program: the shell's keyboard
# hook is always there). A hook that takes 300 ms over each key (another process); real X key and
# button events (xdotool) into a window that prints MK_CONTROL / MK_SHIFT and GetKeyState for each
# press (test/hookorder-probe.c).
#   WINE=/opt/wine-sg/bin/wine test/hookorder-gate.sh
# Mutant: SG_MUTANT_LL_INPUT_UNORDERED (server/queue.c). Patch 8981 (10.0; on Wine 12 a fixup of 5935).
set -u
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
RC=0; XP=; HP=; TP=
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
for t in Xvfb xdotool "$MINGW"; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-hookorder.XXXXXX)
cleanup() {
    WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null
    sg_kill_prefix "$T/prefix" 2>/dev/null
    for p in $XP $HP $TP; do kill "$p" 2>/dev/null; done
    rm -rf "$T"
}
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/probe.exe" "$HERE/hookorder-probe.c" -luser32 -lgdi32 || { fail "probe did not build"; exit 1; }
Xvfb -displayfd 3 -screen 0 1024x768x24 -nolisten tcp 3>"$T/display" >/dev/null 2>&1 & XP=$!
i=0; while [ ! -s "$T/display" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
export DISPLAY=":$(cat "$T/display")" WINEPREFIX="$T/prefix" WINEDEBUG=-all WINESERVER
export WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
C="$WINEPREFIX/drive_c"
cp "$T/probe.exe" "$C/"
"$WINESERVER" -p 60
wait_line() { i=0; while ! tr -d '\r' < "$1" | grep -q "$2" && [ $i -lt 200 ]; do sleep 0.1; i=$((i + 1)); done; tr -d '\r' < "$1" | grep -q "$2"; }

timeout -s KILL 200 "$WINE" 'C:\probe.exe' hook 300 > "$T/hook" 2>/dev/null & HP=$!
wait_line "$T/hook" "^hook_ready=1" || { fail "the hook did not start: $(cat "$T/hook")"; exit 1; }
timeout -s KILL 200 "$WINE" 'C:\probe.exe' target > "$T/target" 2>/dev/null & TP=$!
wait_line "$T/target" "^target_ready=1" || { fail "the target window did not start"; exit 1; }
xdotool search --sync --name '^sghookorder-target$' >/dev/null
sleep 1
# (the keys go to the window under the pointer: no window manager, X's focus follows the pointer)
xdotool mousemove 250 200; sleep 0.5
xdotool click 1; sleep 1
for k in 1 2 3; do xdotool keydown ctrl click 1 keyup ctrl; sleep 1.2; done
for k in 1 2 3; do xdotool keydown shift click 1 keyup shift; sleep 1.2; done
sleep 1
tr -d '\r' < "$T/target" | sed 's/^/      target: /'
D=$(tr -d '\r' < "$T/target" | grep '^down ')
[ "$(printf '%s\n' "$D" | sed -n 1p)" = "down ctrl=0 shift=0 keyctrl=0 keyshift=0" ] \
    && pass "a plain click is a plain click" || fail "the plain click: $(printf '%s\n' "$D" | sed -n 1p)"
[ "$(tr -d '\r' < "$T/hook" | grep -c '^hook vk=')" -ge 12 ] && pass "the hook saw every key (and took 300 ms over each)" \
    || fail "the hook saw $(tr -d '\r' < "$T/hook" | grep -c '^hook vk=') keys"
[ "$(printf '%s\n' "$D" | sed -n 2,4p | grep -c '^down ctrl=1 shift=0 keyctrl=1 keyshift=0$')" = 3 ] \
    && pass "Ctrl+click: the press has MK_CONTROL and Ctrl is down, each time, behind the hook" \
    || fail "Ctrl+click: $(printf '%s\n' "$D" | sed -n 2,4p | tr '\n' '|')"
[ "$(printf '%s\n' "$D" | sed -n 5,7p | grep -c '^down ctrl=0 shift=1 keyctrl=0 keyshift=1$')" = 3 ] \
    && pass "Shift+click: the press has MK_SHIFT and Shift is down, each time" \
    || fail "Shift+click: $(printf '%s\n' "$D" | sed -n 5,7p | tr '\n' '|')"
touch "$C/stop"
wait "$HP" "$TP" 2>/dev/null; HP=; TP=
tr -d '\r' < "$T/hook" | grep -q '^done=1' && pass "the hook ran to the end" || fail "the hook did not finish"
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
