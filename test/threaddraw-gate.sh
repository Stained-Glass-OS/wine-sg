#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# win32u: what a thread draws in a window of another thread, which already waits for messages, is on the
# screen when it has released the DC (patches/sg/win32u/8989): with FillRect and BitBlt, in a window with a
# pixel format (WPF's: drawn without a window surface), and with GdiFlush when the DC is kept.
# GdiFlush sends all of 40 windows, though the thread has 40 of its own, too.
# Mutants: SG_MUTANT_OTHER_THREAD_NOT_FLUSHED, SG_MUTANT_OTHER_THREAD_32_SURFACES (dlls/win32u/dce.c).
#   WINE=/opt/wine-sg/bin/wine test/threaddraw-gate.sh
#   WINESERVER=... when it is not beside $WINE (a build tree)
set -u
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
DPY="${THREADDRAW_DPY:-531}"
while [ -e "/tmp/.X${DPY}-lock" ] || [ -e "/tmp/.X11-unix/X${DPY}" ]; do DPY=$((DPY + 1)); done
XP=""
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)

for need in Xvfb xdpyinfo import convert "$MINGW"; do command -v "$need" >/dev/null || { echo "SKIP: $need missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }

T=$(mktemp -d /var/tmp/sg-threaddraw.XXXXXX)
cleanup() {
    [ -n "$XP" ] && kill "$XP" 2>/dev/null
    WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null
    rm -rf "$T"
}
trap cleanup EXIT INT TERM

TMPDIR=/var/tmp "$MINGW" -O2 -o "$T/threaddraw-probe.exe" "$HERE/threaddraw-probe.c" -lgdi32 2>/dev/null ||
    { echo "FAIL  the probe did not build"; exit 1; }

Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
mkdir -p "$T/home" "$T/prefix"
export HOME="$T/home" WINEPREFIX="$T/prefix" WINEDEBUG=${GATE_DEBUG:--all} WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
unset WAYLAND_DISPLAY; export DISPLAY=":$DPY"
i=0; while ! xdpyinfo >/dev/null 2>&1 && [ $i -lt 20 ]; do sleep 0.25; i=$((i + 1)); done
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w

rc=0
pixel() { import -window root png:- 2>/dev/null | convert png:- -format '%[pixel:p{200,200}]' info: 2>/dev/null; }
for m in "ui" "fill" "blt" "fill pf" "blt pf" "blt keepdc flush"; do
    "$WINE" "$T/threaddraw-probe.exe" "$m" > "$T/out" 2>/dev/null & P=$!
    i=0; while ! grep -q drawn "$T/out" && [ $i -lt 80 ]; do sleep 0.25; i=$((i + 1)); done
    grep -q drawn "$T/out" || { echo "FAIL  $m: the probe did not draw"; rc=1; kill $P 2>/dev/null; continue; }
    sleep 1; c=$(pixel)
    case "$c" in "srgb(255,0,0)"|red) echo "PASS  $m: the drawing is on the screen" ;; *) echo "FAIL  $m: the screen shows $c a second later"; rc=1 ;; esac
    "$WINESERVER" -k 2>/dev/null; "$WINESERVER" -w
done
"$WINE" "$T/threaddraw-probe.exe" many > "$T/out" 2>/dev/null & P=$!
i=0; while ! grep -q drawn "$T/out" && [ $i -lt 80 ]; do sleep 0.25; i=$((i + 1)); done
if grep -q drawn "$T/out"; then
    sleep 1; import -window root "$T/many.png" 2>/dev/null
    # the grid's 40 windows, 30 pixels apart: one pixel of each
    n=$(convert "$T/many.png" -crop 240x150+100+100 +repage -sample 8x5 txt:- | grep -ciE '#FF0000(FF)? ')
    if [ "$n" = 40 ]; then echo "PASS  many: GdiFlush showed all 40 windows"; else echo "FAIL  many: GdiFlush showed $n of 40 windows"; rc=1; fi
else echo "FAIL  many: the probe did not draw"; rc=1; kill $P 2>/dev/null; fi
exit $rc
