#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A folder's own path has no trailing backslash (patches/sg/8344, ledger i1441):
# SHGetSpecialFolderLocation(CSIDL_PERSONAL) + SHGetPathFromIDList gave "C:\users\name\Documents\"
# (Windows: no backslash), so a program adding "\file" made a doubled separator. test/mydocpath-probe.c.
#   WINE=/opt/wine-sg/bin/wine test/mydocpath-gate.sh
# Mutant: SG_MUTANT_FOLDER_TRAILING_SLASH (dlls/shell32/shfldr_fs.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-mydocpath.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
unset DISPLAY WAYLAND_DISPLAY
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/mydocpath-probe.exe" "$HERE/mydocpath-probe.c" -lshell32 -lole32 -lshlwapi -luuid \
    || { echo "FAIL  probe did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
out=$(timeout -s KILL 120 "$WINE" "$T/mydocpath-probe.exe" 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$out"
printf '%s\n' "$out" | grep -qx 'RESULT: PASS' && exit 0
printf '%s\n' "$out" | grep -q '^RESULT:' || echo "RESULT: FAIL"
exit 1
