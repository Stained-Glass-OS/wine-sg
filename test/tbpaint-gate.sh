#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A trackbar is drawn before BeginPaint (patches/sg/8329; ledger i1422). MPC-BE's dark volume slider
# invalidates itself from its NM_CUSTOMDRAW handler at every item. The trackbar sent its custom-draw
# notifications after BeginPaint, so each invalidation asked for the next paint: the slider repainted
# for ever and the player's timers -- WM_TIMER comes after WM_PAINT -- never ran (its position stayed
# 00:00). Drawn first and copied in the paint, the invalidation is validated by that paint.
# test/tbpaint-probe.c under Xvfb: a 50 ms timer runs while such a parent is up.
#   WINE=/opt/wine-sg/bin/wine test/tbpaint-gate.sh
# Mutant: SG_MUTANT_TRACKBAR_DRAW_AFTER_BEGINPAINT (dlls/comctl32/trackbar.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
RC=0
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v Xvfb >/dev/null || { echo "SKIP: needs Xvfb"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: x86_64-w64-mingw32-gcc not installed"; exit 77; }
DPY=${SG_TBPAINT_DPY:-153}; XP=""
T=$(mktemp -d /var/tmp/sg-tbpaint.XXXXXX)
# before WINEPREFIX is set: sg_kill_prefix ends whatever carries it
Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER DISPLAY=":$DPY"
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -f "/tmp/.X$DPY-lock"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -o "$T/tbpaint-probe.exe" "$HERE/tbpaint-probe.c" -lcomctl32 -luser32 \
    || { echo "FAIL  probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
out=$(timeout -s KILL 60 "$WINE" "$T/tbpaint-probe.exe" 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
timers=$(printf '%s' "$out" | sed -n 's/^timers \([0-9]*\) .*/\1/p')
paints=$(printf '%s' "$out" | sed -n 's/.* paints \([0-9]*\) .*/\1/p')
notifies=$(printf '%s' "$out" | sed -n 's/.* notifies \([0-9]*\)$/\1/p')
[ "${notifies:-0}" -gt 0 ] && echo "PASS  the parent got the trackbar's custom-draw notifications" || { echo "FAIL  no custom-draw notifications"; RC=1; }
[ "${timers:-0}" -ge 10 ] && echo "PASS  the 50 ms timer ran ($timers times in 1.5 s)" || { echo "FAIL  the timer ran ${timers:-0} times in 1.5 s (the trackbar repainted ${paints:-?} times)"; RC=1; }
[ "${paints:-0}" -lt 100 ] && echo "PASS  the trackbar painted ${paints:-0} times, not for ever" || { echo "FAIL  the trackbar painted $paints times"; RC=1; }
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
