#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A window with the DWM frame extended into its client area, painted from one thread while its owner moves
# it, must not freeze (patches/sg/8349, ledger i1449). The frame drawing (6085) ran under the surface lock and
# asked the user lock for the window's style; a move holds the user lock and waits for the surface: Discord
# (Chromium paints from a pool thread) froze for good when moved between monitors with Win+Shift+Arrow.
#   WINE=/opt/wine-sg/bin/wine test/dwmlock-gate.sh
# Mutant: SG_MUTANT_DWM_FRAME_USER_LOCK (dlls/winex11.drv/bitblt.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
command -v Xvfb >/dev/null || { echo "SKIP: Xvfb not installed"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-dwmlock.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
unset DISPLAY WAYLAND_DISPLAY XAUTHORITY
XP=
# shellcheck disable=SC2317  # invoked via trap
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/dwmlock-probe.exe" "$HERE/dwmlock-probe.c" -ldwmapi -lgdi32 -luser32 \
    || { echo "FAIL  probe did not build"; exit 1; }
Xvfb -displayfd 3 -screen 0 1024x700x24 -nolisten tcp 3>"$T/display" >/dev/null 2>&1 & XP=$!
i=0; while [ ! -s "$T/display" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
export DISPLAY=":$(cat "$T/display")"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
RC=1
for run in 1 2 3; do
    out=$(timeout -s KILL 90 "$WINE" "$T/dwmlock-probe.exe" 3000 2>/dev/null </dev/null | tr -d '\r')
    printf '%s\n' "$out" | sed "s/^/      run $run: /"
    if printf '%s\n' "$out" | grep -qx 'RESULT: PASS'; then RC=0; else RC=1; break; fi
done
[ $RC = 0 ] && echo "PASS  moved 3000 times while painted from another thread, three runs, no freeze" \
            || echo "FAIL  the probe froze or failed (moving and painting threads waiting for each other)"
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
