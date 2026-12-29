#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A paragraph's line spacing in a rich edit control (8956, ledger i1868): read from RTF as \sl and \slmult mean it, kept,
# written back, and drawn. Any \slmult1 was one line: WordPad's documents lost their line spacing when saved, and 1.5
# and double lines looked like single ones.
#   WINE=/opt/wine-sg/bin/wine test/linespacing-gate.sh
# Mutants: SG_MUTANT_LINE_SPACING_LOST (riched20/editor.c), SG_MUTANT_LINE_SPACING_NOT_DRAWN (riched20/wrap.c)
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
command -v Xvfb >/dev/null || { echo "SKIP: no Xvfb"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: no mingw"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-linespacing.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;winedbg.exe=d" WINESERVER
XP=
trap '"$WINESERVER" -k 2>/dev/null; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -rf "$T"' EXIT INT TERM
RC=0
mkdir -p "$WINEPREFIX"; timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
Xvfb -displayfd 3 -screen 0 1024x768x24 -nolisten tcp 3>"$T/display" >/dev/null 2>&1 & XP=$!
i=0; while [ ! -s "$T/display" ] && [ $i -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
export DISPLAY=":$(cat "$T/display")"
for a in x86_64 i686; do
    command -v $a-w64-mingw32-gcc >/dev/null || continue
    [ $a = x86_64 ] || [ -e "$WINEPREFIX/drive_c/windows/syswow64/kernel32.dll" ] || continue
    $a-w64-mingw32-gcc -O2 -w -o "$T/$a.exe" "$HERE/linespacing-probe.c" -lgdi32 || { echo "FAIL  probe did not build"; exit 1; }
    timeout -s KILL 90 "$WINE" "$T/$a.exe" 2>/dev/null | tr -d '\r' > "$T/out"
    grep "^PASS\|^FAIL" "$T/out" | sed "s/^\(....\)  /\1  $a: /"
    grep -q "^RESULT: PASS" "$T/out" || { grep -q "^RESULT" "$T/out" || echo "FAIL  $a: the probe did not finish"; RC=1; }
done
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
