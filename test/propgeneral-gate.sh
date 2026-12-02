#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A file's Properties, General page (patches/sg/8315, 8317; ledger i1315): as Windows writes them,
#   Size:          "4.00 KB (4,100 bytes)"  (was "4.00 KB")
#   Size on disk:  the space the file takes on its volume, "8.00 KB (8,192 bytes)" (was missing)
#   Open with:     the program's name from its version resource -- "Notepad" for a .txt file
#                  (notepad.exe had no version resource: it said "notepad.exe")
#   a folder:      Size, Size on disk and "Contains: 4 Files, 1 Folders", counted (was "(unknown)")
#   Advanced...:   Advanced Attributes -- indexing (kept with the file, as attrib +i) applied with the
#                  page; archiving shown (our file systems keep no archive flag)
# test/propgeneral-probe.c reads the page's fields.
#   WINE=/opt/wine-sg/bin/wine test/propgeneral-gate.sh
# Mutants: SG_MUTANT_PROPS_NO_DISK_SIZE, SG_MUTANT_PROPS_NO_FOLDER_COUNT (dlls/shell32/shlview_cmenu.c),
# SG_MUTANT_NO_INDEX_ATTRIB (dlls/ntdll/unix/file.c).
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
T=$(mktemp -d /var/tmp/sg-propgeneral.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"' EXIT INT TERM
"$MINGW" -O2 -municode -o "$T/propgeneral-probe.exe" "$HERE/propgeneral-probe.c" -lshell32 -lole32 -lcomctl32 -luser32 || { fail "probe did not build"; exit 1; }
sg_gate_display || exit $?
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
C="$WINEPREFIX/drive_c"
cp "$T/propgeneral-probe.exe" "$C/"
head -c 4100 /dev/zero | tr '\0' 'a' > "$C/gate.txt"
sync
alloc=$(( $(stat -c %b "$C/gate.txt") * 512 ))
o=$(timeout -s KILL 90 "$WINE" 'C:\propgeneral-probe.exe' 'C:\gate.txt' 2>/dev/null | tr -d '\r')
echo "$o" | sed 's/^/      /'
v() { printf '%s\n' "$o" | sed -n "s/^$1=//p"; }
[ "$(v size)" = "4.00 KB (4,100 bytes)" ] && pass "Size: \"4.00 KB (4,100 bytes)\"" || fail "Size: '$(v size)'"
want=$(printf '%d' "$alloc" | sed ':a;s/\B[0-9]\{3\}\>/,&/;ta')
case "$(v disksize)" in *"($want bytes)") pass "Size on disk: the space it takes on its volume ($(v disksize))" ;;
    *) fail "Size on disk: '$(v disksize)' (want ... ($want bytes))" ;; esac
[ "$(v openwith)" = Notepad ] && pass "Open with: Notepad, the program's name" || fail "Open with: '$(v openwith)'"
# a folder: counted in the background (4 files, one of them in a subfolder)
mkdir -p "$C/gfolder/sub"; head -c 10 /dev/zero > "$C/gfolder/a.bin"; head -c 5000 /dev/zero > "$C/gfolder/b.bin"
: > "$C/gfolder/c.bin"; head -c 100 /dev/zero > "$C/gfolder/sub/d.bin"
o=$(timeout -s KILL 90 "$WINE" 'C:\propgeneral-probe.exe' 'C:\gfolder' 2>/dev/null | tr -d '\r')
echo "$o" | sed 's/^/      /'
[ "$(v contains)" = "4 Files, 1 Folders" ] && [ "$(v size)" = "4.99 KB (5,110 bytes)" ] \
    && pass "a folder: Contains 4 Files, 1 Folders; Size 4.99 KB (5,110 bytes), counted below it" || fail "folder: contains '$(v contains)' size '$(v size)'"
case "$(v disksize)" in *" bytes)") pass "...and its Size on disk ($(v disksize))" ;; *) fail "folder size on disk: '$(v disksize)'" ;; esac
# Advanced...: archiving and indexing, applied with the page
echo x > "$C/adv.txt"
o=$(timeout -s KILL 90 "$WINE" 'C:\propgeneral-probe.exe' 'C:\adv.txt' advanced 2>/dev/null | tr -d '\r')
echo "$o" | sed 's/^/      /'
a=$(printf '%s\n' "$o" | sed -n 's/^attrs=//p')
if [ -n "$a" ] && [ $(( a & 0x2000 )) != 0 ]; then
    pass "Advanced Attributes: indexing unticked, applied and kept (attributes $a: FILE_ATTRIBUTE_NOT_CONTENT_INDEXED)"
else fail "Advanced: $(printf '%s' "$o" | tr '\n' '|')"; fi
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
