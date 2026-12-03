#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A drive's type name is its kind (patches/sg/8325; ledger i1418). This PC's Type column and
# SHGetFileInfo(SHGFI_TYPENAME) of "C:\" said "File folder" for a drive; Windows says "Local Disk"
# (Removable Disk, CD Drive, Network Drive). Programs that list drives (TreeSize's drive list, found in
# the app walk) show it. A folder stays "File folder". test/drivetype-probe.c.
#   WINE=/opt/wine-sg/bin/wine test/drivetype-gate.sh
# Mutant: SG_MUTANT_DRIVE_TYPE_FOLDER (dlls/shell32/pidl.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
RC=0
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: x86_64-w64-mingw32-gcc not installed"; exit 77; }
T=$(mktemp -d /var/tmp/sg-drivetype.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
unset DISPLAY
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -o "$T/drivetype-probe.exe" "$HERE/drivetype-probe.c" -lshell32 -lshlwapi -lole32 -luuid \
    || { echo "FAIL  probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
out=$(timeout -s KILL 120 "$WINE" "$T/drivetype-probe.exe" 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
v() { printf '%s\n' "$out" | sed -n "s/^$1: //p"; }
[ "$(v typename)" = "Local Disk" ] && echo "PASS  SHGetFileInfo(C:\\, SHGFI_TYPENAME): Local Disk" || { echo "FAIL  SHGetFileInfo(C:\\) type: '$(v typename)'"; RC=1; }
[ "$(v thispc)" = "Local Disk" ] && echo "PASS  This PC's Type column for C:: Local Disk" || { echo "FAIL  This PC's Type for C:: '$(v thispc)'"; RC=1; }
[ "$(v folder)" = "File folder" ] && echo "PASS  a folder (C:\\windows) is still File folder" || { echo "FAIL  C:\\windows type: '$(v folder)'"; RC=1; }
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
