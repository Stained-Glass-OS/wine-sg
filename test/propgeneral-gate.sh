#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A file's Properties, General page (patches/sg/8315; ledger i1315): as Windows writes them,
#   Size:          "4.00 KB (4,100 bytes)"  (was "4.00 KB")
#   Size on disk:  the space the file takes on its volume, "8.00 KB (8,192 bytes)" (was missing)
#   Open with:     the program's name from its version resource -- "Notepad" for a .txt file
#                  (notepad.exe had no version resource: it said "notepad.exe")
# test/propgeneral-probe.c reads the page's fields.
#   WINE=/opt/wine-sg/bin/wine test/propgeneral-gate.sh
# Mutant: SG_MUTANT_PROPS_NO_DISK_SIZE (dlls/shell32/shlview_cmenu.c).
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
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
