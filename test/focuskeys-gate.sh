#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A key let go while no window of ours had the keyboard is up when one has it again, and a Windows key let go
# elsewhere is no tap that opens Start (patches/sg/8985, i1747). After Win+L and signing back in, the first move of
# the mouse opened Start by itself, and the person's click on Start closed it: "the first click does nothing".
# Under Xvfb, with real key and button events: the Windows key pressed on the desktop, the focus elsewhere, the key
# let go there, the focus back -- to a program's window, and to the desktop itself:
#   - the key is up, and no Start menu opens;
#   - one click on Start opens it;
#   - a key still held as the focus comes back is down until it is let go;
#   - a tap of the Windows key still opens Start.
# test/focuskeys-probe.c stands in for the Start menu.
#
#   WINE=/opt/wine-sg/bin/wine test/focuskeys-gate.sh
#   WINESERVER=... when it is not beside $WINE (a build tree)
# Mutants (dlls/winex11.drv): SG_MUTANT_DESKTOP_NO_KEYMAP (desktop.c) fails the desktop's rows only;
# SG_MUTANT_LATE_WIN_IS_A_TAP (keyboard.c and desktop.c: both must have it) is as it was, and Start opens by itself.
# (With the desktop told of the keys as well, whichever process is first settles them, so keyboard.c's part alone
# would fail only now and then.)
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER=$(sg_wineserver)
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
DPY="${DPY:-$((900 + $$ % 90))}"
RC=0 XP=
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
[ "$DPY" = 0 ] && { echo "refusing display :0"; exit 2; }
for need in Xvfb xdpyinfo xdotool xwininfo "$MINGW"; do command -v "$need" >/dev/null || { echo "SKIP: $need missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-focuskeys.XXXXXX)
cleanup() {
    WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null
    sg_kill_prefix "$T/prefix" 2>/dev/null
    [ -n "$XP" ] && kill "$XP" 2>/dev/null
    rm -f "/tmp/.X${DPY}-lock"; rm -rf "$T"
}
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -municode -O2 -o "$T/probe.exe" "$HERE/focuskeys-probe.c" -luser32 || { fail "probe did not build"; exit 1; }
Xvfb ":$DPY" -screen 0 1300x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
mkdir -p "$T/prefix"
export DISPLAY=":$DPY" WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
i=0; while ! xdpyinfo >/dev/null 2>&1 && [ $i -lt 20 ]; do sleep 0.25; i=$((i + 1)); done
DISPLAY='' timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x768 /f >/dev/null 2>&1
"$WINESERVER" -w
"$WINE" explorer /desktop=shell,1024x768 >/dev/null 2>&1 &
i=0; D=; while [ -z "$D" ] && [ $i -lt 120 ]; do D=$(xwininfo -root -tree 2>/dev/null | sed -n 's/^ *\(0x[0-9a-f]*\) "shell - Wine Desktop".*/\1/p' | head -1); sleep 0.5; i=$((i + 1)); done
[ -n "$D" ] || { fail "no desktop"; exit 1; }
"$WINE" "$T/probe.exe" > "$T/out" 2>/dev/null &
i=0; while ! grep -q READY "$T/out" 2>/dev/null && [ $i -lt 60 ]; do sleep 0.5; i=$((i + 1)); done
sleep 3
ROOT=$(xwininfo -root | sed -n 's/.*Window id: \(0x[0-9a-f]*\).*/\1/p')
win() { tr -d '\r' < "$T/out" | grep '^WIN' | tail -1; }
# the focus on the root window, the pointer on the part of the screen the desktop does not cover: X gives keys to
# the window under the pointer while the focus is one that holds it
away() { xdotool mousemove 1200 300; xdotool windowfocus --sync "$ROOT"; sleep 0.3; }
starts() { grep -c '^START' "$T/out"; }
until_win() { i=0; while [ "$(win)" != "WIN $1" ] && [ $i -lt 30 ]; do sleep 0.1; i=$((i + 1)); done; [ "$(win)" = "WIN $1" ]; }

G=$(xwininfo -root -tree | sed -n 's/^ *\(0x[0-9a-f]*\) "Focus Keys Gate".*/\1/p' | head -1)
[ -n "$G" ] || { fail "no program window"; exit 1; }
for to in "$G a program's window" "$D the desktop"; do
    name=${to#* }; to=${to%% *}
    xdotool mousemove 500 300; xdotool windowfocus --sync "$G"; sleep 0.5
    xdotool keydown Super_L; until_win down || fail "the Windows key is not seen: the round proves nothing"
    away; xdotool keyup Super_L; sleep 0.5
    n=$(starts)
    xdotool windowfocus --sync "$to"
    until_win up && pass "the Windows key, let go elsewhere, is up when $name has the focus again" || fail "$name: the Windows key is still down"
    sleep 0.7; [ "$(starts)" = "$n" ] && pass "...and Start does not open by itself" || fail "$name: Start opened by itself"
    n=$(starts); xdotool mousemove 20 755; sleep 0.3; xdotool click 1
    i=0; while [ "$(starts)" = "$n" ] && [ $i -lt 30 ]; do sleep 0.1; i=$((i + 1)); done
    sleep 0.5; [ "$(starts)" = $((n + 1)) ] && pass "...and one click on Start opens it" || fail "$name: a click on Start: $(($(starts) - n)) times"
done
n=$(starts); xdotool windowfocus --sync "$G"; sleep 0.3; xdotool key Super_L
i=0; while [ "$(starts)" = "$n" ] && [ $i -lt 30 ]; do sleep 0.1; i=$((i + 1)); done
[ "$(starts)" = $((n + 1)) ] && pass "a tap of the Windows key still opens Start" || fail "a tap of the Windows key: $(($(starts) - n)) times"

away
xdotool keydown Super_L; sleep 0.3; xdotool windowfocus --sync "$D"
until_win down && xdotool keyup Super_L && until_win up && pass "a key held as the focus comes back is down until it is let go" \
    || fail "a key held as the focus comes back: $(win)"
xdotool keyup Super_L
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
