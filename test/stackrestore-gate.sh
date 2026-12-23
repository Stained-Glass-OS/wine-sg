#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A window the window manager gives back from minimized is restored, every time (GitHub #41).
# Wine raised the window it restored with a ConfigureWindow that only restacks and waited for a
# ConfigureNotify; wlroots' xwm -- the elevated display's window manager -- drops such requests,
# so the wait never ended and every later state change from the window manager was ignored: the
# elevated Registry Editor, restored from the taskbar a second time, stayed minimized for Wine,
# painted only its minimized caption and answered nothing. A stand-in window manager
# (stackrestore-wm.c) behaves as wlroots does; the probe is minimized and restored three times.
#
#   WINE=/opt/wine-sg/bin/wine test/stackrestore-gate.sh
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
command -v "$MINGW" >/dev/null && command -v cc >/dev/null || { echo "SKIP: needs $MINGW and cc"; exit 77; }
command -v Xvfb >/dev/null || { echo "SKIP: needs Xvfb"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }

T=$(mktemp -d /var/tmp/sg-stackrestore.XXXXXX)
XP=""; WP=""
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
cleanup() {
    "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"
    [ -n "$WP" ] && kill "$WP" 2>/dev/null; [ -n "$XP" ] && kill "$XP" 2>/dev/null
    [ -n "${KEEP:-}" ] || rm -rf "$T"
}
trap cleanup EXIT INT TERM
cc -O2 -o "$T/wm" "$HERE/stackrestore-wm.c" -lX11 || { fail "the stand-in window manager did not build"; exit 1; }
"$MINGW" -municode -O2 -o "$T/probe.exe" "$HERE/stackrestore-probe.c" -luser32 || { fail "probe did not build"; exit 1; }
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/probe.exe" "$WINEPREFIX/drive_c/"

Xvfb -displayfd 3 -screen 0 1024x768x24 -nolisten tcp 3>"$T/display" >/dev/null 2>&1 & XP=$!
i=0; while [ ! -s "$T/display" ] && [ $i -lt 40 ]; do sleep 0.25; i=$((i + 1)); done
DPY=$(cat "$T/display" 2>/dev/null); [ -n "$DPY" ] || { fail "Xvfb did not start"; exit 1; }
export DISPLAY=":$DPY"
"$T/wm" > "$T/wm.out" 2>&1 & WP=$!
i=0; while ! grep -q ready "$T/wm.out" 2>/dev/null && [ $i -lt 40 ]; do sleep 0.25; i=$((i + 1)); done
OUT="$WINEPREFIX/drive_c/probe.out"
(cd "$WINEPREFIX/drive_c" && timeout -s KILL 120 "$WINE" probe.exe 'C:\probe.out' > "$T/probe.log" 2>&1) &
n=1
while [ $n -le 3 ]; do
    i=0; while ! grep -q "^minimized $n" "$OUT" 2>/dev/null && [ $i -lt 120 ]; do sleep 0.25; i=$((i + 1)); done
    grep -q "^minimized $n" "$OUT" 2>/dev/null || break
    kill -USR1 "$WP"
    i=0; while ! grep -q -e "^restored $n" -e "^stuck $n" "$OUT" 2>/dev/null && [ $i -lt 60 ]; do sleep 0.25; i=$((i + 1)); done
    n=$((n + 1))
done
i=0; while ! grep -q '^done' "$OUT" 2>/dev/null && [ $i -lt 40 ]; do sleep 0.25; i=$((i + 1)); done
echo "      probe: $(tr -d '\r' < "$OUT" 2>/dev/null | tr '\n' ' ')"
echo "      wm: $(tr '\n' ' ' < "$T/wm.out")"
for n in 1 2 3; do
    grep -q "^restored $n" "$OUT" 2>/dev/null && pass "restore $n from the window manager: the window is no longer minimized" \
        || fail "restore $n: $(grep -e "^stuck $n" -e "^minimized $n" "$OUT" 2>/dev/null | tr -d '\r' | tail -1)"
done
grep -q '^dropped' "$T/wm.out" && pass "(the stand-in dropped raise-only requests, as wlroots does)" \
    || echo "NOTE  no raise-only request was made (Wine 12 restacks with its state change): the restores above are the check"

echo
[ "$RC" -eq 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
