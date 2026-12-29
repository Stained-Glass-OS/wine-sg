#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# DeleteFile on a file in use (8975, ledger i1849): one a program has mapped is not deleted (ERROR_ACCESS_DENIED), so
# an installer moves it away and puts the new one there; Firefox lost omni.ja when its installer ran over it. One that
# is only open, and shared for deletion, loses its name at once, and a new file may take it. 64 and 32-bit. What was
# refused or deleted before still is: sharing, read-only, images, folders, an AF_UNIX socket's file (8565).
#   WINE=/opt/wine-sg/bin/wine test/delopen-gate.sh
# 8977: with a byte-range lock in it too; a name whose deletion is pending (the disposition, delete-on-close) does not open.
# Mutants: SG_MUTANT_POSIX_DELETE_WAITS_FOR_LOCKS, SG_MUTANT_DELETE_PENDING_OPENS, SG_MUTANT_DELETE_PENDING_ANY_LINK (server/fd.c; 8977),
#          SG_MUTANT_DELETE_ON_CLOSE, SG_MUTANT_DELETE_NOT_POSIX (kernelbase/file.c), SG_MUTANT_DISPOSITION_NO_SOCKET (server/fd.c)
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: no mingw"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-delopen.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER DISPLAY=
trap '"$WINESERVER" -k 2>/dev/null; rm -rf "$T"' EXIT INT TERM
mkdir -p "$WINEPREFIX"; timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
RC=0; ran=0
for a in x86_64 i686; do
    command -v $a-w64-mingw32-gcc >/dev/null || { echo "SKIP  $a"; continue; }
    [ $a = x86_64 ] || [ -e "$WINEPREFIX/drive_c/windows/syswow64/kernel32.dll" ] || { echo "SKIP  $a (a 64-bit Wine only)"; continue; }
    $a-w64-mingw32-gcc -O2 -o "$T/$a.exe" "$HERE/delopen-probe.c" || { echo "FAIL  probe did not build"; exit 1; }
    timeout -s KILL 120 "$WINE" "$T/$a.exe" "C:\\delopen-$a" 2>/dev/null | tr -d '\r' > "$T/out"
    sed "s/^\(PASS\|FAIL\)  /&$a: /" "$T/out"; grep -q '^done 0$' "$T/out" || RC=1
    python3 -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$WINEPREFIX/drive_c/delopen-$a/sock"
    timeout -s KILL 60 "$WINE" "$T/$a.exe" "C:\\delopen-$a" socket 2>/dev/null | tr -d '\r' | sed "s/^\(PASS\|FAIL\)  /&$a: /"
    if [ -e "$WINEPREFIX/drive_c/delopen-$a/sock" ]; then echo "FAIL  $a: the socket's file is still there"; RC=1; fi
    left=$(ls -A "$WINEPREFIX/drive_c/delopen-$a"); [ -z "$left" ] && echo "PASS  $a: nothing is left" || { echo "FAIL  $a: left: $left"; RC=1; }
    ran=$((ran + 1))
done
[ "$ran" -gt 0 ] || RC=1
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
