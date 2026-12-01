#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Gate for wine-sg 9310: the desktop window keeps WM_CHANGEUISTATE / WM_UPDATEUISTATE to itself. wine-sg
# 6541's DefWindowProc handled them on the desktop window as on a top-level window and sent
# WM_UPDATEUISTATE synchronously to every top-level window of every program: one program not answering
# hung explorer -- taskbar clock stopped, Start would not open, the desktop kept icons of uninstalled
# programs (apps13 app walk, 2026-11-30). The probe hangs a top-level window of its own and sends the
# desktop both messages, then checks explorer still answers.
#   WINE=... test/deskuistate-gate.sh
# Mutant: SG_MUTANT_DESKTOP_UISTATE (dlls/win32u/defwnd.c) -- the desktop handles them again.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
WINE=${WINE:-/opt/wine-sg/bin/wine}
WINESERVER=$(sg_wineserver)
MINGW=${MINGW:-x86_64-w64-mingw32-gcc}
command -v "$MINGW" >/dev/null || { echo "SKIP: no mingw"; exit 77; }
W=$(mktemp -d /var/tmp/sg-deskuistate.XXXXXX)
export WINEPREFIX=$W/pfx WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$W"; }
trap cleanup EXIT INT TERM
"$MINGW" -O2 -o "$W/probe.exe" "$HERE/deskuistate-probe.c" -luser32 || { echo "FAIL build"; exit 1; }
sg_gate_display || exit $?
"$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
timeout -s KILL 90 "$WINE" "$W/probe.exe" 2>/dev/null | tr -d '\r' > "$W/out.txt"
cat "$W/out.txt"
grep -q '^RESULT: PASS' "$W/out.txt" && { echo "RESULT: PASS"; exit 0; }
echo "RESULT: FAIL"; exit 1
