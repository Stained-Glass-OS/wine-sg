#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A desktop's own window, made by the server for a program that is there before the shell: Wine 12 cleared only the
# first eight bytes of its values (a pointer's size), so its extended style was what lay in that memory before, often
# with WS_EX_LAYOUTRTL: windows on that desktop were mirrored, off the screen and never painted, also after the shell
# had taken the window over. Now it is all zero, the message window's too (8970).
#   WINE=/opt/wine-sg/bin/wine test/deskexstyle-gate.sh
# Mutant: SG_MUTANT_DESKTOP_WINDOW_STALE (server/window.c).
set -u
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
for t in xvfb-run "$MINGW"; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-deskexstyle.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; rm -rf "$T"' EXIT INT TERM
"$MINGW" -O2 -o "$T/p.exe" "$HERE/deskexstyle-probe.c" || { fail "probe did not build"; exit 1; }
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
timeout -s KILL 200 xvfb-run -a -s "-screen 0 1024x768x24" "$WINE" "$T/p.exe" 2>/dev/null | tr -d '\r' > "$T/out"
o=$(tail -1 "$T/out")
case "$o" in "desktops=12 "*) ;; *) fail "the probe did not finish: $o"; exit 1 ;; esac
case "$o" in *" top=0 "*) pass "twelve new desktops: each one's window has no extended style" ;; *) fail "the desktop window: $o $(grep -m1 '^desktop window' "$T/out")" ;; esac
case "$o" in *" msg=0 "*) pass "nor has the parent of message windows" ;; *) fail "the message window: $o" ;; esac
case "$o" in *" update=0."*) pass "a window on it is where it was put, and is painted" ;; *) fail "windows there: $o $(grep -m1 '^a window' "$T/out")" ;; esac
echo
[ "$RC" -eq 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
