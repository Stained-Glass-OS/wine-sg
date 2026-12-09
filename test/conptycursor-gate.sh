#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A pseudo console made with PSEUDOCONSOLE_INHERIT_CURSOR starts where the terminal's cursor is and leaves
# what the terminal shows (patches/sg/8351, ledger i1451), as Windows' conhost does: it asks (CSI 6n) and
# reads the answer. MSYS2/Cygwin -- Git Bash -- run every native program (git.exe) in such a console; Wine
# cleared the screen and started at the top left, so git's output covered the prompt and the lines above.
# The probe plays the terminal (test/conptycursor-probe.c).
#   WINE=/opt/wine-sg/bin/wine test/conptycursor-gate.sh
# Mutant: SG_MUTANT_CONPTY_IGNORE_INHERIT_CURSOR (programs/conhost/conhost.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-conptycursor.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
unset DISPLAY WAYLAND_DISPLAY
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/conptycursor-probe.exe" "$HERE/conptycursor-probe.c" \
    || { echo "FAIL  probe did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/conptycursor-probe.exe" "$WINEPREFIX/drive_c/"
out=$(cd "$WINEPREFIX/drive_c" && timeout -s KILL 120 "$WINE" 'C:\conptycursor-probe.exe' 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$out"
printf '%s\n' "$out" | grep -qx 'RESULT: PASS' && exit 0
printf '%s\n' "$out" | grep -q '^RESULT:' || echo "RESULT: FAIL"
exit 1
