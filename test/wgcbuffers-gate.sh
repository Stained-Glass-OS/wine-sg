#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Windows.Graphics.Capture's frame pool uses its buffers again, as Windows' does (GitHub #38).
# Every picture got a new texture the size of the screen, alive as long as the program kept a
# reference to it -- a .NET program until its garbage collector ran: ShareX's GIF recording grew by
# 90 MB a second and was killed for want of memory. The probe (compcapture-probe.c wgcbuffers)
# captures the monitor for three seconds while its window changes, closes every frame at once but
# keeps its texture: a pool of 2 buffers must hand out no more than 2 textures, many frames.
#
#   WINE=/opt/wine-sg/bin/wine test/wgcbuffers-gate.sh
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: needs x86_64-w64-mingw32-gcc"; exit 77; }
command -v xvfb-run >/dev/null || { echo "SKIP: needs xvfb-run"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-wgcbuffers.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "${KEEP:-}" ] || rm -rf "$T"' EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O2 -o "$T/probe.exe" "$HERE/compcapture-probe.c" \
    -ld3d11 -ldxgi -lruntimeobject -luuid -luser32 -lgdi32 || { fail "the probe did not build"; exit 1; }
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
out=$(timeout -s KILL 120 xvfb-run -a -s '-screen 0 1280x800x24' "$WINE" "$T/probe.exe" wgcbuffers 2>/dev/null | tr -d '\r' | grep '^wgcbuffers')
echo "      $out"
frames=$(echo "$out" | sed -n 's/.*frames=\([0-9]*\).*/\1/p'); tex=$(echo "$out" | sed -n 's/.*textures=\([0-9]*\).*/\1/p')
[ "${frames:-0}" -ge 5 ] && pass "frames keep coming while the window changes ($frames in 3 s)" || fail "frames: ${frames:-none} ($out)"
[ -n "$tex" ] && [ "$tex" -le 2 ] && pass "a pool of 2 buffers handed out $tex textures, used again" \
    || fail "a pool of 2 buffers handed out ${tex:-?} textures (a new one per frame)"
echo
[ "$RC" -eq 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
