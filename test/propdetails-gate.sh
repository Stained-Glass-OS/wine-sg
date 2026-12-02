#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# File Properties' Details and Previous Versions pages (patches/sg/8318, 8319; ledger i1315).
# A file's Properties had General and Security only. As Windows orders them, a file now has
# General, Security, Details, Previous Versions (a folder: General, Sharing, Security, Previous
# Versions -- no Details):
#   Details:            a picture's Dimensions, Width, Height, resolution and bit depth; the file's
#                       Name, Item type, Folder path, dates, Size, Attributes, Owner, Computer
#   Previous Versions:  "There are no previous versions available." (restore points keep only the
#                       system, never a person's files)
# test/propdetails-probe.c reads the pages.
#   WINE=/opt/wine-sg/bin/wine test/propdetails-gate.sh
# Mutants: SG_MUTANT_NO_DETAILS_PAGE, SG_MUTANT_DETAILS_NO_IMAGE (dlls/shell32/sgdetails.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-propdetails.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"' EXIT INT TERM
"$MINGW" -O2 -municode -o "$T/propdetails-probe.exe" "$HERE/propdetails-probe.c" -lshell32 -lole32 -lcomctl32 -luser32 || { fail "probe did not build"; exit 1; }
sg_gate_display || exit $?
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
C="$WINEPREFIX/drive_c"
cp "$T/propdetails-probe.exe" "$C/"
# a 3 x 2 PNG, 24 bits a pixel
python3 -c '
import struct, zlib, sys
def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
raw = b"".join(b"\0" + b"\xff\x00\x00" * 3 for _ in range(2))
png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 3, 2, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b"")
open(sys.argv[1], "wb").write(png)' "$C/pic.png"
mkdir -p "$C/somefolder"
o=$(timeout -s KILL 90 "$WINE" 'C:\propdetails-probe.exe' 'C:\pic.png' 2>/dev/null | tr -d '\r')
echo "$o" | sed 's/^/      /'
tabs=$(printf '%s\n' "$o" | sed -n 's/^tab=//p' | tr '\n' '|')
[ "$tabs" = "General|Security|Details|Previous Versions|" ] && pass "a file's pages: General, Security, Details, Previous Versions" || fail "tabs: $tabs"
row() { printf '%s\n' "$o" | sed -n "s/^row=$1|//p" | head -1; }
[ "$(row Dimensions)" = "3 x 2" ] && [ "$(row Width)" = "3 pixels" ] && [ "$(row Height)" = "2 pixels" ] \
    && pass "Details: a picture's Dimensions 3 x 2, Width, Height" || fail "image rows: '$(row Dimensions)' '$(row Width)' '$(row Height)'"
[ -n "$(row 'Bit depth')" ] && [ -n "$(row 'Horizontal resolution')" ] && pass "...its resolution and bit depth ($(row 'Horizontal resolution'), $(row 'Bit depth'))" || fail "no resolution/bit depth"
[ "$(row Name)" = pic.png ] && [ "$(row 'Folder path')" = 'C:\' ] && [ -n "$(row 'Date modified')" ] && [ -n "$(row Size)" ] \
    && [ -n "$(row Owner)" ] && case "$(row Computer)" in *"(this PC)") true ;; *) false ;; esac \
    && pass "Details: Name, Folder path, Date modified, Size, Owner ($(row Owner)), Computer ($(row Computer))" \
    || fail "file rows: name '$(row Name)' folder '$(row 'Folder path')' owner '$(row Owner)' computer '$(row Computer)'"
printf '%s\n' "$o" | grep -qx 'versions=none' && pass "Previous Versions: \"There are no previous versions available.\"" || fail "Previous Versions page"
o=$(timeout -s KILL 90 "$WINE" 'C:\propdetails-probe.exe' 'C:\somefolder' 2>/dev/null | tr -d '\r')
tabs=$(printf '%s\n' "$o" | sed -n 's/^tab=//p' | tr '\n' '|')
[ "$tabs" = "General|Sharing|Security|Previous Versions|" ] && pass "a folder's pages: General, Sharing, Security, Previous Versions (no Details)" || fail "folder tabs: $tabs"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
