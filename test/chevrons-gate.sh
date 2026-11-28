#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Gate for wine-sg 9308: comdlg32's expand and collapse button icons, 577 and 578 (579/580 for a dark
# background), load at 16-64 px, draw a button, and differ from each other. Rufus 4 loads them for its
# "Show advanced drive properties" / "Show advanced format options" toggles; Wine had none, and the
# toggles were bare text with a gap where the button belongs.
#   WINE=... test/chevrons-gate.sh
# Mutant: SG_MUTANT_NO_CHEVRONS (dlls/comdlg32/comdlg32.rc) -- comdlg32 built without them.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
WINE=${WINE:-/opt/wine-sg/bin/wine}
WINESERVER=$(sg_wineserver)
MINGW=${MINGW:-x86_64-w64-mingw32-gcc}
command -v "$MINGW" >/dev/null || { echo "SKIP: no mingw"; exit 77; }
W=$(mktemp -d /var/tmp/sg-chevrons.XXXXXX)
export WINEPREFIX=$W/pfx WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$W"; }
trap cleanup EXIT INT TERM
"$MINGW" -O2 -o "$W/probe.exe" "$HERE/chevrons-probe.c" -luser32 -lgdi32 || { echo "FAIL build"; exit 1; }
sg_gate_display || exit $?
"$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
timeout -s KILL 60 "$WINE" "$W/probe.exe" 2>/dev/null | tr -d '\r' > "$W/out.txt"
cat "$W/out.txt"
grep -q '^RESULT: PASS' "$W/out.txt" && { echo "RESULT: PASS"; exit 0; }
echo "RESULT: FAIL"; exit 1
