#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Programs that do not answer while the session ends (patches/sg/8803), as Windows treats them:
#   - one with no window on screen (a hidden window never pumped, as the Linux notifications host
#     was) is ended without asking: wineboot --end-session finishes on its own, no "Waiting for
#     Program" dialog (it waited for someone to press Terminate Process; signing out stopped there);
#   - one with a window on screen is named in the dialog ("Hung Gate Window isn't responding ...");
#     Terminate Process ends it and the session ends.
# test/signoutwait-probe.c.
#
#   WINE=/opt/wine-sg/bin/wine test/signoutwait-gate.sh
#   WINESERVER=... when it is not beside $WINE (a build tree)
# Mutants: SG_MUTANT_SIGNOUT_ASK_HIDDEN, SG_MUTANT_SIGNOUT_UNNAMED (programs/wineboot/shutdown.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER=$(sg_wineserver)
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
DPY="${DPY:-$((500 + $$ % 200))}"
RC=0 XP=
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
[ "$DPY" = 0 ] && { echo "refusing display :0"; exit 2; }
for need in Xvfb xdpyinfo "$MINGW"; do command -v "$need" >/dev/null || { echo "SKIP: $need missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-signoutwait.XXXXXX)
cleanup() {
    WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null
    sg_kill_prefix "$T/prefix" 2>/dev/null
    [ -n "$XP" ] && kill "$XP" 2>/dev/null
    rm -f "/tmp/.X${DPY}-lock"; rm -rf "$T"
}
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -municode -O2 -o "$T/probe.exe" "$HERE/signoutwait-probe.c" -luser32 || { fail "probe did not build"; exit 1; }
Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
mkdir -p "$T/prefix"
export DISPLAY=":$DPY" WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
i=0; while ! xdpyinfo >/dev/null 2>&1 && [ $i -lt 20 ]; do sleep 0.25; i=$((i + 1)); done
DISPLAY= timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
# (by pid only: never pkill -f on a shared machine)
alive() { eval "_p=\${PID_$1:-}"; [ -n "$_p" ] && kill -0 "$_p" 2>/dev/null && ! grep -q '^State:.*Z' "/proc/$_p/status" 2>/dev/null; }
start_probe() {   # MODE: until it says READY
    "$WINE" "$T/probe.exe" "$1" > "$T/$1.out" 2>/dev/null &
    eval "PID_$1=$!"
    i=0; while ! grep -q READY "$T/$1.out" 2>/dev/null && [ $i -lt 60 ]; do sleep 0.5; i=$((i + 1)); done
}

# 1. a hidden window that never answers
start_probe hidden
s=$(date +%s)
timeout -s KILL 60 "$WINE" wineboot --end-session >/dev/null 2>&1; rc=$?
took=$(( $(date +%s) - s ))
if [ "$rc" != 137 ] && [ "$took" -lt 40 ] && ! alive hidden; then
    pass "a program with no window on screen that does not answer is ended: the session ends by itself (${took}s)"
else fail "hidden: wineboot rc $rc after ${took}s, probe $(alive hidden && echo still running || echo gone)"; fi
alive hidden && kill "$PID_hidden" 2>/dev/null

# 2. a visible window that never answers: the dialog names it
start_probe visible
"$WINE" wineboot --end-session >/dev/null 2>&1 &
WB=$!
"$WINE" "$T/probe.exe" dialog 2>/dev/null | tr -d '\r' > "$T/dialog.out"
case "$(cat "$T/dialog.out")" in
    "dialog=Hung Gate Window isn't responding"*) pass "the dialog names the program: $(cut -c8-60 "$T/dialog.out")..." ;;
    *) fail "dialog: $(cat "$T/dialog.out")" ;;
esac
i=0; while kill -0 "$WB" 2>/dev/null && [ $i -lt 40 ]; do sleep 0.5; i=$((i + 1)); done
if ! kill -0 "$WB" 2>/dev/null && ! alive visible; then pass "Terminate Process ends it, and the session ends"
else fail "after Terminate: wineboot $(kill -0 "$WB" 2>/dev/null && echo still waiting || echo done), probe $(alive visible && echo running || echo gone)"; fi
kill "$WB" 2>/dev/null; alive visible && kill "$PID_visible" 2>/dev/null
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
