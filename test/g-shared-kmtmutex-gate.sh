#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# G-SHARED: D3DKMT keyed mutexes (win32u, patch 3322): CreateKeyedMutex(2), OpenKeyedMutex(2/FromNtHandle), Acquire and Release
# (the key, timeouts, owner rules), a mutex that goes back and forth between two processes with a counter in a shared resource
# (ShareObjects of a resource with its mutex and synchronization object, as DXGI shares them), a mutex destroyed with its owner and one whose owner process exits (abandoned).
# Probe: test/g-shared-kmtmutex-probe.c, 64-bit and 32-bit, under Xvfb.
#
#   WINE=/opt/wine-sg/bin/wine test/g-shared-kmtmutex-gate.sh
#   WINE_INCLUDE=<wine source include dir> when the installed headers lack ddk/d3dkmthk.h
# Mutants (3322): SG_MUTANT_KMT_MUTEX_NO_OWNER_CHECK (win32u d3dkmt.c: another object of the mutex releases it),
# SG_MUTANT_KMT_MUTEX_NO_THREAD_ABANDON (server thread.c: a holder that exits leaves the mutex held).
set -u
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
DPY="${GSHARED_DPY:-249}"
while [ -e "/tmp/.X${DPY}-lock" ] || [ -e "/tmp/.X11-unix/X${DPY}" ]; do DPY=$((DPY + 1)); done
XP=""
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)

for need in Xvfb xdpyinfo x86_64-w64-mingw32-gcc; do command -v "$need" >/dev/null || { echo "SKIP: $need missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }

T=$(mktemp -d /var/tmp/sg-gsharedmx.XXXXXX)
cleanup() {
    [ -n "$XP" ] && kill "$XP" 2>/dev/null
    rm -f "/tmp/.X${DPY}-lock"
    WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null
    sg_kill_prefix "$T/prefix" 2>/dev/null
    rm -rf "$T"
}
trap cleanup EXIT INT TERM

inc_list="-idirafter ${WINE_INCLUDE:-/nonexistent} -idirafter $(dirname "$WINE")/include/wine/windows -idirafter /opt/wine-sg/include/wine/windows"
archs="x86_64-w64-mingw32-gcc"
command -v i686-w64-mingw32-gcc >/dev/null && archs="$archs i686-w64-mingw32-gcc"
n=0
for cc in $archs; do
    n=$((n + 1))
    TMPDIR=/var/tmp "$cc" -O2 -mwindows $inc_list -o "$T/probe$n.exe" "$HERE/g-shared-kmtmutex-probe.c" 2>"$T/cc.err" \
        || { cat "$T/cc.err"; echo "FAIL  the probe did not build ($cc)"; exit 1; }
done

Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
mkdir -p "$T/home" "$T/prefix"
export HOME="$T/home" WINEPREFIX="$T/prefix" WINEDEBUG=${GATE_DEBUG:--all} WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
unset WAYLAND_DISPLAY; export DISPLAY=":$DPY"
i=0; while ! xdpyinfo >/dev/null 2>&1 && [ $i -lt 20 ]; do sleep 0.25; i=$((i + 1)); done
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w

rc=0
i=1
while [ $i -le $n ]; do
    # a crashed probe leaves wine helpers holding a pipe: go through a file
    timeout -s KILL 90 "$WINE" "$T/probe$i.exe" >"$T/out.raw" 2>/dev/null </dev/null
    tr -d '\r' <"$T/out.raw" >"$T/out"
    echo "== probe $i ($([ $i = 1 ] && echo 64-bit || echo 32-bit))"
    cat "$T/out"
    if ! { grep -qx 'RESULT: PASS' "$T/out" && ! grep -q '^FAIL' "$T/out"; }; then
        grep -q '^RESULT:' "$T/out" || echo "RESULT: FAIL (the probe gave no result)"
        rc=1
    fi
    i=$((i + 1))
done
[ $rc = 0 ] && echo "ALL PASS"
exit $rc
