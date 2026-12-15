#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# fread in binary mode sets the stream's end-of-file indicator when it meets the end of the file,
# as on Windows (wine-sg 8806): since 8465 (the descriptor no longer keeps a binary file's end)
# fread returned 0 without it, and "while (!feof(f)) fread(...)" went on for ever -- GnuCash
# never opened its window (gdk-pixbuf reading its splash picture, 100% CPU). clearerr clears it,
# and what another writer added is read on (8465's case). msvcrt.dll and ucrtbase.dll, 64-bit.
#   WINE=/opt/wine-sg/bin/wine test/freadeof-gate.sh
# Mutant: SG_MUTANT_FREAD_EOF_UNSET (dlls/msvcrt/file.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: mingw not installed"; exit 77; }
RC=0
T=$(mktemp -d /var/tmp/sg-freadeof.XXXXXX)
export WINEPREFIX="$T/pfx" WINEDEBUG=-all WINESERVER
export WINEDLLOVERRIDES="mscoree,mshtml=;$WINEDLLOVERRIDES"
unset DISPLAY XAUTHORITY WAYLAND_DISPLAY
# shellcheck disable=SC2317  # invoked via trap
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -o "$T/probe.exe" "$HERE/freadeof-probe.c" || { echo "FAIL  probe did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
for crt in msvcrt.dll ucrtbase.dll; do
    out=$(timeout 60 "$WINE" "$T/probe.exe" "$crt" 'C:\eof.bin' 2>/dev/null | tr -d '\r')
    echo "$crt: $out"
    case "$out" in
    "total=7 loops="[12]" eof=1 again=7") echo "PASS  $crt: the read loop ends at the end of the file, then reads what was added" ;;
    *"eof=0"*) echo "FAIL  $crt: feof never says the end was met ($out)"; RC=1 ;;
    *) echo "FAIL  $crt: $out (wanted total=7 loops=1|2 eof=1 again=7)"; RC=1 ;;
    esac
done
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
