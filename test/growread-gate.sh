#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A file read in binary mode to its end is read on once another writer made it longer, as on
# Windows (wine-sg 8465, ledger i1523): Wine's C runtime kept the end of file it had met, so
# Wireshark's and tshark's live view of dumpcap's growing capture file stayed empty ("0 packets
# captured"). msvcrt.dll and ucrtbase.dll, 64-bit.
#   WINE=/opt/wine-sg/bin/wine test/growread-gate.sh
# Mutant: SG_MUTANT_BINARY_EOF_STICKS (dlls/msvcrt/file.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: mingw not installed"; exit 77; }
RC=0
T=$(mktemp -d /var/tmp/sg-growread.XXXXXX)
export WINEPREFIX="$T/pfx" WINEDEBUG=-all WINESERVER
export WINEDLLOVERRIDES="mscoree,mshtml=;$WINEDLLOVERRIDES"
unset DISPLAY XAUTHORITY WAYLAND_DISPLAY
# shellcheck disable=SC2317  # invoked via trap
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -o "$T/probe.exe" "$HERE/growread-probe.c" || { echo "FAIL  probe did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
for crt in msvcrt.dll ucrtbase.dll; do
    out=$(timeout 60 "$WINE" "$T/probe.exe" "$crt" 'C:\grow.bin' 2>/dev/null | tr -d '\r')
    if [ "$out" = "first=7 again=7" ]; then echo "PASS  $crt: read to the end, then the 7 bytes added after"
    else echo "FAIL  $crt: $out (wanted first=7 again=7)"; RC=1; fi
done
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
