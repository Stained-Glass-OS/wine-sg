#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Direct2D's shape shaders are compiled once in a process (patches/sg/6274): test/d2dshadercache-probe.cpp makes
# nine render targets (WIC, HWND, DC), and d3dcompiler's trace shows how often each shader was compiled.
#   WINE=/opt/wine-sg/bin/wine test/d2dshadercache-gate.sh
# Mutant (dlls/d2d1/device.c): SG_MUTANT_D2D_NO_SHADER_CACHE.
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
for t in Xvfb xdpyinfo x86_64-w64-mingw32-g++; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-d2dshadercache.XXXXXX)
XP=""
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
cleanup() {
    "$WINESERVER" -k 2>/dev/null
    sg_kill_prefix "$WINEPREFIX"
    if [ -n "$XP" ]; then kill "$XP" 2>/dev/null; rm -f "/tmp/.X${DPY}-lock"; fi   # only our own Xvfb's
    rm -rf "$T"
}
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-g++ -O1 -static -o "$T/p.exe" "$HERE/d2dshadercache-probe.cpp" -ld2d1 -lole32 -lwindowscodecs -luuid -lgdi32 ||
    { echo "FAIL  the probe did not build"; exit 1; }
unset WAYLAND_DISPLAY
DPY="${D2D_DPY:-257}"
while [ -e "/tmp/.X${DPY}-lock" ] || [ -e "/tmp/.X11-unix/X${DPY}" ]; do DPY=$((DPY + 1)); done
Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
export DISPLAY=":$DPY"
i=0; while ! xdpyinfo >/dev/null 2>&1 && [ $i -lt 20 ]; do sleep 0.25; i=$((i + 1)); done
mkdir -p "$WINEPREFIX"
DISPLAY='' timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
WINEDEBUG=-all,trace+d3dcompiler timeout -s KILL 120 "$WINE" "$T/p.exe" >"$T/out" 2>"$T/err" </dev/null
tr -d '\r' <"$T/out"
RC=0
grep -aqx 'TARGETS 9' "$T/out" || tr -d '\r' <"$T/out" | grep -qx 'TARGETS 9' || { echo "FAIL  nine render targets draw"; RC=1; }
# how often each shader source (by its size and profile) was compiled
grep -a 'trace:d3dcompiler:D3DCompile2* ' "$T/err" | sed -n 's/.*data_size \([0-9]*\),.*filename \([^,]*\),.*profile \([^,]*\),.*/\1 \2 \3/p' | sort | uniq -c >"$T/compiles"
cat "$T/compiles"
N=$(wc -l <"$T/compiles")
MOST=$(awk '$1 > m { m = $1 } END { print m + 0 }' "$T/compiles")
if [ "$N" -ge 6 ]; then echo "PASS  the shape shaders are compiled ($N different ones)"; else echo "FAIL  the trace shows $N shaders"; RC=1; fi
if [ "$MOST" = 1 ]; then echo "PASS  each is compiled once in the process"; else echo "FAIL  a shader is compiled $MOST times"; RC=1; fi
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
