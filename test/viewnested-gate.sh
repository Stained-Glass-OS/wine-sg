#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A folder copied into the folder File Explorer shows (David 2026-12-01: several folders
# copied in, and their files appeared flat in the folder pasted into until F5). The view
# listens to its whole tree, and every file created in the new subfolders was added to it as
# a row of its own. Only the folder's own items are rows, as on Windows.
#
#   WINE=/opt/wine-sg/bin/wine test/viewnested-gate.sh
#   SG_MUTANT_VIEW_ADDS_NESTED (dlls/shell32/shlview.c): the check fails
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
T=$(mktemp -d /var/tmp/sg-viewnested.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;winedbg.exe=d" WINESERVER
XP=
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -rf "$T"' EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O2 -municode -o "$T/probe.exe" "$HERE/viewnested-probe.c" -lshell32 -lole32 -luuid -luser32 -lcomctl32 \
    || { fail "probe did not build"; exit 1; }
Xvfb -displayfd 3 -screen 0 1024x768x24 -nolisten tcp 3>"$T/display" >/dev/null 2>&1 & XP=$!
i=0; while [ ! -s "$T/display" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
export DISPLAY=":$(cat "$T/display")"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
P="$WINEPREFIX/drive_c/users/Public"
mkdir -p "$P/dest" "$P/src/Photos/2026" "$P/src/Music"
echo a > "$P/dest/already.txt"
for f in Photos/one.jpg Photos/two.jpg Photos/2026/three.jpg Music/song.mp3 top.txt; do echo x > "$P/src/$f"; done
cp "$T/probe.exe" "$WINEPREFIX/drive_c/"
out=$(timeout -s KILL 120 "$WINE" 'C:\probe.exe' 'C:\users\Public\dest' 'C:\users\Public\src' 2>/dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
[ -f "$P/dest/src/Photos/2026/three.jpg" ] || fail "the copy itself did not happen"
rows=$(printf '%s\n' "$out" | sed -n 's/^rows //p')
if printf '%s\n' "$out" | grep -qx 'row src' && printf '%s\n' "$out" | grep -qx 'row already.txt' && [ "$rows" = 2 ]; then
    pass "the copied folder is one row; its subfolders' files are not shown in the folder pasted into"
else fail "the view shows $(printf '%s\n' "$out" | sed -n 's/^row //p' | tr '\n' ',') (expected already.txt,src)"; fi
# 2: a long copy: the folder itself no longer changes (it is not read again) while the
# subfolders' files arrive -- their notices alone
mkdir -p "$P/dest2/big/Photos/2026"
for f in already.txt big/a.jpg big/Photos/b.jpg big/Photos/2026/c.jpg; do echo x > "$P/dest2/$f"; done
out=$(timeout -s KILL 120 "$WINE" 'C:\probe.exe' 'C:\users\Public\dest2' /notify 'C:\users\Public\dest2\big\Photos\' \
      'C:\users\Public\dest2\big\a.jpg' 'C:\users\Public\dest2\big\Photos\b.jpg' 'C:\users\Public\dest2\big\Photos\2026\c.jpg' 2>/dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
rows=$(printf '%s\n' "$out" | sed -n 's/^rows //p')
if [ "$rows" = 2 ] && printf '%s\n' "$out" | grep -qx 'row big' && ! printf '%s\n' "$out" | grep -qE '^row (a|b|c)\.jpg$|^row Photos$'; then
    pass "files arriving in its subfolders during a long copy are not shown flat in the folder"
else fail "the view shows $(printf '%s\n' "$out" | sed -n 's/^row //p' | tr '\n' ',') (expected already.txt,big)"; fi
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
