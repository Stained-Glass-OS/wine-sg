#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The names of clipboard formats (GetClipboardFormatName, 8992): only a registered format has one, and it comes whole
# where it fits the buffer, as on Windows and Wine 10. Wine 12 named the system's own ("#2") and cut at half the buffer.
#   WINE=/opt/wine-sg/bin/wine test/fmtname-gate.sh      Mutant: SG_MUTANT_FORMAT_NAME_BYTES (win32u/clipboard.c)
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: no mingw"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-fmtname.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER DISPLAY=
trap '"$WINESERVER" -k 2>/dev/null; rm -rf "$T"' EXIT INT TERM
RC=0
mkdir -p "$WINEPREFIX"; timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
for a in x86_64 i686; do
    command -v $a-w64-mingw32-gcc >/dev/null || continue
    [ $a = x86_64 ] || [ -e "$WINEPREFIX/drive_c/windows/syswow64/kernel32.dll" ] || continue
    $a-w64-mingw32-gcc -O2 -w -o "$T/$a.exe" "$HERE/fmtname-probe.c" || { echo "FAIL  probe did not build"; exit 1; }
    timeout -s KILL 60 "$WINE" "$T/$a.exe" 2>/dev/null | tr -d '\r' > "$T/out"
    grep "^PASS\|^FAIL" "$T/out" | sed "s/^\(....\)  /\1  $a: /"
    grep -q "^RESULT: PASS" "$T/out" || { grep -q "^RESULT" "$T/out" || echo "FAIL  $a: the probe did not finish"; RC=1; }
done
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
