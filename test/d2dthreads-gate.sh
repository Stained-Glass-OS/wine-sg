#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A multi-threaded Direct2D factory: its objects may be used from any thread, and all of them end in the Direct3D
# device's one immediate context, which is not thread-safe. d2d1 swapped its state in and out of that context under the
# factory's own lock only; bitmaps, constant buffers and the program's own Direct3D came in between, and Paint.NET
# crashed in the context while several threads painted its tool windows. Now such a factory's device has its context
# protected (ID3D11Multithread) and d2d1 holds that lock from the swap in to the swap back. A single-threaded
# factory leaves the device as it was. test/d2dthreads-probe.cpp under Xvfb.
#   WINE=/opt/wine-sg/bin/wine test/d2dthreads-gate.sh
#   DXVK=/opt/sg-d3d/dxvk/x64 ...: the same on DXVK's d3d11 and dxgi too (as installed systems have)
# Mutants: SG_MUTANT_D2D_UNPROTECTED, SG_MUTANT_D2D_NO_ENTER (device.c).
set -u
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGWXX:-x86_64-w64-mingw32-g++}"
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
for need in xvfb-run "$MINGW"; do command -v "$need" >/dev/null || { echo "SKIP: $need missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-d2dthreads.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; rm -rf "$T"' EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O2 -static -o "$T/probe.exe" "$HERE/d2dthreads-probe.cpp" -ld2d1 -ld3d11 -lole32 -luuid -ldxguid || { fail "probe did not build"; exit 1; }
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
run() { # NAME OVERRIDES
    timeout -s KILL 90 env WINEDLLOVERRIDES="$WINEDLLOVERRIDES;$2" xvfb-run -a -s "-screen 0 800x600x24" "$WINE" "$3" 12 2>/dev/null | tr -d '\r' > "$T/$1.out"
    if grep -q '^SKIP' "$T/$1.out"; then echo "SKIP: $1: $(cat "$T/$1.out")"; return; fi
    o=$(tr '\n' ' ' < "$T/$1.out")
    grep -q '^protected mt=1 st=0' "$T/$1.out" && pass "$1: a multi-threaded factory's device is protected, a single-threaded one's as it was" || fail "$1: $o"
    grep -q '^done .* errors=0' "$T/$1.out" && pass "$1: three threads painted ($(grep ^done "$T/$1.out"))" || fail "$1: painting: $o"
    grep -q '^done looks=[1-9][0-9]* foreign=0 ' "$T/$1.out" && pass "$1: the program always found its own render target" || fail "$1: d2d1's state seen from outside: $o"
}
run wined3d "d3d11,dxgi=b" "$T/probe.exe"
if [ -n "${DXVK:-}" ]; then
    mkdir "$T/dxvk"; cp "$T/probe.exe" "$DXVK/d3d11.dll" "$DXVK/dxgi.dll" "$T/dxvk/"
    run dxvk "d3d11,dxgi=n" "$T/dxvk/probe.exe"
fi
echo
[ "$RC" -eq 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
