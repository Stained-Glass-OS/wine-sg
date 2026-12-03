#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The system gesture recognizer (patches/sg/8326; ledger i1419). WPF's InkCanvas finds it under
# HKLM\Software\Microsoft\TPG\System Recognizers\{BED9A940-7D48-48E3-9A68-F4887A5A1B2E} and calls the
# Tablet PC recognizer API; with none, enabling gestures threw "No gesture recognizer is available on
# the system" and ScreenToGif's editor did not open. Now a recognizer of our own is registered: it takes
# the ink and recognizes no gesture (an empty lattice; no GetAlternateList, so WPF reads the lattice).
# test/gesture-probe.c calls it as WPF does.
#   WINE=/opt/wine-sg/bin/wine test/gesture-gate.sh
# Mutant: SG_MUTANT_GESTURE_LATTICE_NULL (dlls/mshwgst/mshwgst.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
RC=0
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: x86_64-w64-mingw32-gcc not installed"; exit 77; }
T=$(mktemp -d /var/tmp/sg-gesture.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
unset DISPLAY
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -o "$T/gesture-probe.exe" "$HERE/gesture-probe.c" -ladvapi32 \
    || { echo "FAIL  probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
out=$(timeout -s KILL 120 "$WINE" "$T/gesture-probe.exe" 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
v() { printf '%s\n' "$out" | sed -n "s/^$1: //p"; }
case "$(v registry)" in *mshwgst.dll) echo "PASS  the gesture recognizer is registered where WPF looks" ;; *) echo "FAIL  registry: '$(v registry)'"; RC=1 ;; esac
case "$(v load)" in "ok getalternatelist=0") echo "PASS  it loads (no GetAlternateList: WPF reads the lattice)" ;; *) echo "FAIL  load: '$(v load)'"; RC=1 ;; esac
case "$(v calls)" in "00000000 00000000 00000000 00000000 00000000 00000000 00000000 00000000 handles=1") echo "PASS  recognizer, context, gestures enabled, a stroke added and processed: all succeed" ;; *) echo "FAIL  calls: '$(v calls)'"; RC=1 ;; esac
[ "$(v lattice)" = "columns=0 best=0 partial=0" ] && echo "PASS  the lattice: no gesture recognized" || { echo "FAIL  lattice: '$(v lattice)'"; RC=1; }
[ "$(v destroy)" = "00000000 00000000" ] && echo "PASS  context and recognizer destroyed" || { echo "FAIL  destroy: '$(v destroy)'"; RC=1; }
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
