#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A property sheet whose pages all ask for the shell font (DS_SHELLFONT in a
# DIALOGEX) shows its frame in "MS Shell Dlg 2", as Windows' property sheet
# manager does (8386); the frame is sized from the pages' dialog units in its
# own font. Stained Glass maps MS Shell Dlg to Liberation Sans and MS Shell
# Dlg 2 to Inter (wider), so WinRAR's "Archive name and parameters" pages
# overflowed a frame in MS Shell Dlg and their right-hand controls were cut.
# The gate sets those two substitutes in its prefix, on an Xvfb of its own.
#
#   WINE=/opt/wine-sg/bin/wine test/propfont-gate.sh
#   WINESERVER=... when it is not beside $WINE (a build tree)
# Mutant: -DSG_MUTANT_PROPSHEET_CLASSIC_FRAME (dlls/comctl32/propsheet.c).
set -u
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
RC=0; XP=
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }

for need in Xvfb fc-list "$MINGW"; do command -v "$need" >/dev/null || { echo "SKIP: $need missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
fc-list | grep -q 'Liberation Sans' && fc-list | grep -q ': Inter' || { echo "SKIP: Liberation Sans or Inter not installed"; exit 77; }

T=$(mktemp -d /var/tmp/sg-propfont.XXXXXX)
cleanup() {
    WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null
    sg_kill_prefix "$T/prefix" 2>/dev/null
    [ -n "$XP" ] && kill "$XP" 2>/dev/null
    rm -rf "$T"
}
trap cleanup EXIT INT TERM

TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/propfont-probe.exe" "$HERE/propfont-probe.c" -lcomctl32 -lgdi32 -luser32 ||
    { fail "probe did not build"; exit 1; }
Xvfb -displayfd 3 -screen 0 1024x768x24 -nolisten tcp 3>"$T/display" >/dev/null 2>&1 & XP=$!
i=0; while [ ! -s "$T/display" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
mkdir -p "$T/home" "$T/prefix"
export DISPLAY=":$(cat "$T/display")" HOME="$T/home" WINEPREFIX="$T/prefix" WINEDEBUG=-all WINESERVER \
       WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;winedbg.exe=d"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
K='HKLM\Software\Microsoft\Windows NT\CurrentVersion\FontSubstitutes'
"$WINE" reg add "$K" /v "MS Shell Dlg" /d "Liberation Sans" /f >/dev/null 2>&1
"$WINE" reg add "$K" /v "MS Shell Dlg 2" /d "Inter" /f >/dev/null 2>&1
"$WINESERVER" -k; "$WINESERVER" -w

out=$(timeout -s KILL 120 "$WINE" "$T/propfont-probe.exe" 2>/dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
check() {
    if printf '%s\n' "$out" | grep -Eq "^$1( |$)"; then pass "$2"
    else fail "$2 ($(printf '%s\n' "$out" | grep "^${1%%=*}=" || echo none))"; fi
}
check 'shell_frame_font=MS Shell Dlg 2' "pages that all ask for the shell font: the frame is in MS Shell Dlg 2"
check shell_fits=1                     "and the page and its right-hand button fit in the sheet (WinRAR's Add dialog)"
check 'classic_frame_font=MS Shell Dlg' "a page without DS_SHELLFONT: the frame keeps MS Shell Dlg"
check done=1                           "the probe ran to the end"
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
