#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The file dialogs' title when a program sets an empty one (patches/sg/8343, ledger i1440): WPF's
# OpenFileDialog always calls IFileDialog::SetTitle(Title), "" when the program set none, and Windows
# then shows the dialog's own title; HandBrake's Open dialog had no title. test/fdtitle-probe.c under
# Xvfb.
#
#   WINE=/opt/wine-sg/bin/wine test/fdtitle-gate.sh
# Mutant: SG_MUTANT_EMPTY_TITLE (dlls/comdlg32/itemdlg.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
RC=0
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v Xvfb >/dev/null || { echo "SKIP: needs Xvfb"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: x86_64-w64-mingw32-gcc not installed"; exit 77; }
DPY=${SG_FDTITLE_DPY:-143}; XP=""
T=$(mktemp -d /var/tmp/sg-fdtitle.XXXXXX)
# before WINEPREFIX is set: sg_kill_prefix ends whatever carries it
Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER DISPLAY=":$DPY"
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -f "/tmp/.X$DPY-lock"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -o "$T/fdtitle-probe.exe" "$HERE/fdtitle-probe.c" -lole32 -luuid -luser32 \
    || { echo "FAIL  probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
out=$(cd "$T" && timeout -s KILL 120 "$WINE" "$T/fdtitle-probe.exe" 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
check() { if printf '%s\n' "$out" | grep -qxF "$1"; then echo "PASS  $2"; else echo "FAIL  $2"; RC=1; fi; }
check "open empty: 'Open'" "an open dialog given an empty title is titled Open"
check "save empty: 'Save As'" "a save dialog given an empty title is titled Save As"
check "open titled: 'Pick a video'" "a title set is shown"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
