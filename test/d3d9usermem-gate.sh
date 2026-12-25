#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# d3d9: a D3D9Ex system memory texture or surface made on the program's own memory (patches/sg/d3d/8990):
# LockRect gives its address, GetRenderTargetData and GetFrontBufferData have written it when they return,
# UpdateSurface and UpdateTexture take what the program wrote there; nothing outside it is written.
# Runs on wined3d (the builtin d3d9), on a display of its own.
# Mutant: SG_MUTANT_D3D9_USER_MEMORY_UNSYNCED (dlls/d3d9/device.c).
#   WINE=/opt/wine-sg/bin/wine test/d3d9usermem-gate.sh
#   WINESERVER=... when it is not beside $WINE (a build tree)
set -u
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-g++}"
DPY="${D3D9USERMEM_DPY:-531}"
while [ -e "/tmp/.X${DPY}-lock" ] || [ -e "/tmp/.X11-unix/X${DPY}" ]; do DPY=$((DPY + 1)); done
XP=""
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)

for need in Xvfb xdpyinfo "$MINGW"; do command -v "$need" >/dev/null || { echo "SKIP: $need missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }

T=$(mktemp -d /var/tmp/sg-d3d9usermem.XXXXXX)
cleanup() {
    [ -n "$XP" ] && kill "$XP" 2>/dev/null
    WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null
    rm -rf "$T"
}
trap cleanup EXIT INT TERM

TMPDIR=/var/tmp "$MINGW" -O2 -static -w -o "$T/d3d9usermem-probe.exe" "$HERE/d3d9usermem-probe.cpp" -ld3d9 2>/dev/null ||
    { echo "FAIL  the probe did not build"; exit 1; }

Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
mkdir -p "$T/home" "$T/prefix"
export HOME="$T/home" WINEPREFIX="$T/prefix" WINEDEBUG=${GATE_DEBUG:--all} WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;d3d9,d3d11,dxgi=b" WINESERVER
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
unset WAYLAND_DISPLAY; export DISPLAY=":$DPY"
i=0; while ! xdpyinfo >/dev/null 2>&1 && [ $i -lt 20 ]; do sleep 0.25; i=$((i + 1)); done
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w

rc=0
timeout -s KILL 300 "$WINE" "$T/d3d9usermem-probe.exe" 2>/dev/null | tr -d '\r' > "$T/out"
grep -q '^FAIL device' "$T/out" && { echo "SKIP: no Direct3D 9 device here"; exit 77; }
while read -r want name; do
    ok=$(grep -c "$name=1" "$T/out"); bad=$(grep -c "$name=0" "$T/out")
    if [ "$bad" = 0 ] && [ "$ok" = "$want" ]; then echo "PASS  $name ($ok)"
    else echo "FAIL  $name ($bad wrong, $ok right of $want): $(grep -m1 "$name=0" "$T/out")"; rc=1; fi
done <<LIST
8 lock
8 readback
8 upload
8 bounds
1 front buffer
1 no address
LIST
exit $rc
