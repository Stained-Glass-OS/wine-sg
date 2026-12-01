#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# One copy, one progress window (David 2026-12-01: copying a few selected folders opened "a
# bunch of copy dialogs"). The operation runs on a worker thread (so the window that asked keeps
# drawing); a folder's contents are copied by a nested call from that worker, which -- once
# the worker had become a GUI thread -- started a worker of its own, found no operation there
# and showed a progress window of its own: one per folder. As on Windows, the whole copy has
# one window.
#
#   WINE=/opt/wine-sg/bin/wine test/copywin-gate.sh
#   SG_MUTANT_FILEOP_NESTED_THREAD (dlls/shell32/shlfileop.c): the check fails
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
command -v Xvfb >/dev/null || { echo "SKIP: Xvfb not installed"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-copywin.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;winedbg.exe=d" WINESERVER
XP=
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -rf "$T"' EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O2 -municode -o "$T/probe.exe" "$HERE/copywin-probe.c" -lshell32 -luser32 || { fail "probe did not build"; exit 1; }
Xvfb -displayfd 3 -screen 0 1024x768x24 -nolisten tcp 3>"$T/display" >/dev/null 2>&1 & XP=$!
i=0; while [ ! -s "$T/display" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
export DISPLAY=":$(cat "$T/display")"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
P="$WINEPREFIX/drive_c/users/Public"
# three folders, each long enough to copy that a window of its own would show (500 ms)
for d in Alpha Beta Gamma; do
    mkdir -p "$P/src/$d/sub"
    i=0; while [ $i -lt 600 ]; do : > "$P/src/$d/f$i.txt"; : > "$P/src/$d/sub/g$i.txt"; i=$((i + 1)); done
done
mkdir -p "$P/dest"
cp "$T/probe.exe" "$WINEPREFIX/drive_c/"
out=$(timeout -s KILL 300 "$WINE" 'C:\probe.exe' 'C:\users\Public\src\*' 'C:\users\Public\dest' 2>/dev/null | tr -d '\r')
echo "      $out"
[ -f "$P/dest/Gamma/sub/g599.txt" ] || fail "the copy itself did not finish"
case "$out" in
*"windows 1 most 1"*) pass "copying several folders shows one progress window for the whole copy" ;;
*"windows 0 "*) echo "SKIP: the copy was too quick for any window ($out)"; exit 77 ;;
*) fail "progress windows: $out (expected one)" ;;
esac
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
