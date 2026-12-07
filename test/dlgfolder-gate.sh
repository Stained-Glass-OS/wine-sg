#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Where a file dialog opens when the program names no folder (patches/sg/8345, ledger i1447): Windows
# opens GetSaveFileName with no lpstrInitialDir in the current directory if it holds files of the
# filter's types, else in Documents, and IFileDialog's default is Documents; ours opened the Desktop
# (WordPad's Save As). test/dlgfolder-probe.c under Xvfb.
#
#   WINE=/opt/wine-sg/bin/wine test/dlgfolder-gate.sh
# Mutant: SG_MUTANT_DIALOG_DESKTOP (itemdlg.c), SG_MUTANT_OFN_NO_CWD_RULE (filedlg.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
RC=0
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v Xvfb >/dev/null || { echo "SKIP: needs Xvfb"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: x86_64-w64-mingw32-gcc not installed"; exit 77; }
DPY=${SG_DLGFOLDER_DPY:-145}; XP=""
T=$(mktemp -d /var/tmp/sg-dlgfolder.XXXXXX)
# before WINEPREFIX is set: sg_kill_prefix ends whatever carries it
Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER DISPLAY=":$DPY"
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -f "/tmp/.X$DPY-lock"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -o "$T/dlgfolder-probe.exe" "$HERE/dlgfolder-probe.c" -lole32 -luuid -luser32 -lcomdlg32 -lshell32 \
    || { echo "FAIL  probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
out=$(cd "$T" && timeout -s KILL 120 "$WINE" "$T/dlgfolder-probe.exe" 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
val() { printf '%s\n' "$out" | sed -n "s/^$1: //p" | head -1; }
docs=$(val documents); cwd=$(val cwd)
check() { if [ "$1" = "$2" ] && [ -n "$2" ]; then echo "PASS  $3"; else echo "FAIL  $3 ('$1', wanted '$2')"; RC=1; fi; }
check "$(val 'default folder')" "$docs" "a save dialog's own default folder is Documents"
check "$(val 'no rtf here')" "$docs" "GetSaveFileName with no folder, none of its types here: Documents"
check "$(val 'an rtf here')" "$cwd" "with a file of its types in the current directory: that directory"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
