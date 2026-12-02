#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A file's shell menu, its default (bold) item (patches/sg/8320; ledger i1412): the first verb (Open
# for a text file), and for a type no program opens "Open with..." -- what a double-click does --
# not a verb every file has (HKCR\*\shell: "Compress to ZIP file" was the bold one on a .7z file);
# a folder's stays Open. test/menudefault-probe.c reads the menu.
#   WINE=/opt/wine-sg/bin/wine test/menudefault-gate.sh
# Mutant: SG_MUTANT_DEFAULT_FIRST_ITEM (dlls/shell32/shlview_cmenu.c).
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
unset DISPLAY WAYLAND_DISPLAY
T=$(mktemp -d /var/tmp/sg-menudefault.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"' EXIT INT TERM
"$MINGW" -O2 -municode -o "$T/menudefault-probe.exe" "$HERE/menudefault-probe.c" -lole32 -lshell32 -luuid -luser32 || { fail "probe did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
C="$WINEPREFIX/drive_c"
cp "$T/menudefault-probe.exe" "$C/"
# a verb every file has (HKCR\*\shell), as SG's own "Compress to ZIP file"
reg() { "$WINE" reg add "$@" /f >/dev/null 2>&1; }
reg 'HKCR\*\shell\sgzipgate' /ve /d 'Compress to ZIP file'
reg 'HKCR\*\shell\sgzipgate\command' /ve /d 'cmd.exe /c rem "%1"'
"$WINESERVER" -w
echo x > "$C/a.txt"; echo x > "$C/b.sgnoprog"; mkdir -p "$C/somefolder"
d() { timeout -s KILL 60 "$WINE" 'C:\menudefault-probe.exe' "$1" 2>/dev/null | tr -d '\r' | sed -n 's/^default=//p'; }
v=$(d 'C:\a.txt'); case "$v" in "&Open"|Open|"Open") pass "a text file: Open is the default" ;; *) fail "a.txt default: '$v'" ;; esac
v=$(d 'C:\b.sgnoprog'); case "$v" in "Open wit&h..."|"Open with...") pass "a type no program opens: Open with... is the default" ;; *) fail "unknown type default: '$v'" ;; esac
v=$(d 'C:\somefolder'); case "$v" in "&Open"|Open) pass "a folder: Open is the default" ;; *) fail "folder default: '$v'" ;; esac
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
