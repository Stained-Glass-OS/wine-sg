#!/bin/bash
. "$(dirname "$0")/scratch-home.sh"
# Gate for wine-sg 8922: the shell's desktop stays open when the shell ends while a program is on it.
# wineserver starts the desktop's close timeout when "the one remaining user has to be the manager
# of the desktop window": users == the desktop window owner's running threads. When the shell is
# killed (or crashes), its threads leave the desktop one by one, and a dying thread still counts in
# its process's running threads: with exactly one program thread on the desktop (a one-thread
# program) the counts matched at the shell's first departing thread, and one second later the
# desktop was unlinked (its name gone) under the program. The shell started again then made a new
# desktop: the program's windows never came back (8884's takeover had nothing to take over).
# On Windows only the shell ends. Under Xvfb: the shell (explorer /desktop=shell, started by a
# launcher that does not wait for it -- with `wine explorer` start.exe waits on the desktop, one more
# thread that hid the race), a one-thread probe with a (hidden) window; the shell is killed; the
# desktop must still open by its name 3 s later, and after the shell is started again.
# Mutant: SG_MUTANT_DESKTOP_CLOSED_BY_SHELL_EXIT (server/winstation.c).
# A build tree's wine starts the build tree's server/wineserver (not $WINESERVER).
#   WINE=... test/deskkeep-gate.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
WINE=${WINE:-/opt/wine-sg/bin/wine}
WINESERVER=$(sg_wineserver)
export WINESERVER
MINGW=${MINGW:-x86_64-w64-mingw32-gcc}
DPY=${DPY:-$((700 + $$ % 200))}
W=$(mktemp -d /var/tmp/sg-deskkeep.XXXXXX)
fails=0 XP= EP= PP=
pass() { printf 'PASS %s\n' "$*"; }
fail() { printf 'FAIL %s\n' "$*"; fails=$((fails + 1)); }
for t in Xvfb xdpyinfo python3 "$MINGW"; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
[ -x "$WINESERVER" ] || { echo "SKIP: no wineserver at $WINESERVER"; exit 77; }
cleanup() { set +e; [ -n "$PP" ] && kill "$PP" 2>/dev/null; [ -n "$EP" ] && kill "$EP" 2>/dev/null; WINEPREFIX=$W/prefix "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$W/prefix"; [ -n "$XP" ] && kill "$XP"; sleep 1; rm -rf "$W" "/tmp/.X${DPY}-lock"; }
trap cleanup EXIT
TMPDIR=/var/tmp "$MINGW" -O2 -o "$W/probe.exe" "$HERE/deskkeep-probe.c" -luser32 || { fail "probe did not build"; exit 1; }
TMPDIR=/var/tmp "$MINGW" -O2 -DLAUNCHER -o "$W/launch.exe" "$HERE/deskkeep-probe.c" || { fail "launcher did not build"; exit 1; }
Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
export DISPLAY=":$DPY" WINEPREFIX=$W/prefix WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
i=0; while ! xdpyinfo >/dev/null 2>&1 && [ $i -lt 20 ]; do sleep 0.25; i=$((i + 1)); done
DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINESERVER" -w
# this gate's shell only: the machine's and the person's explorer.exe look the same to pgrep
shell_pid() { local p; for p in $(pgrep -u "$(id -u)" -f '^C:.windows.system32.explorer.exe /desktop'); do
    tr '\0' '\n' < "/proc/$p/environ" 2>/dev/null | grep -qx "WINEPREFIX=$W/prefix" && { echo "$p"; return; }; done; }
round() {  # round N: shell up, probe up, shell killed, desktop checked
    "$WINE" "$W/launch.exe" >/dev/null 2>&1
    sleep 6
    "$WINE" "$W/probe.exe" 20 "$2" > "$W/out$1" 2>/dev/null & PP=$!
    i=0; while ! grep -q '^DESK 1' "$W/out$1" && [ $i -lt 40 ]; do sleep 0.25; i=$((i + 1)); done
    grep -q '^DESK 1' "$W/out$1" || { fail "round $1: the probe did not come up on the shell's desktop: $(tr '\n' ' ' < "$W/out$1")"; return; }
    local pid; pid=$(shell_pid)
    [ -n "$pid" ] || { fail "round $1: the gate's shell process was not found"; return; }
    echo "      round $1: shell $pid has $(ls /proc/$pid/task | wc -l) threads; probe: $(sed -n 's/^UP //p' "$W/out$1")"
    kill -9 "$pid"
    sleep 3
    kill -0 "$PP" 2>/dev/null || { fail "round $1: the program ended with the shell: $(tr '\n' ' ' < "$W/out$1")"; return; }
    grep -q '^DESK 0' "$W/out$1" && fail "round $1: the desktop was closed under the program when the shell ended" \
        || pass "round $1: the desktop stays open while the program is on it after the shell ended"
    "$WINE" "$W/launch.exe" >/dev/null 2>&1
    sleep 5
    grep -q '^DESK 0' "$W/out$1" && fail "round $1: ... and the restarted shell made a new desktop (no takeover)" \
        || pass "round $1: ... and is the one the restarted shell runs"
}
round_end() { local pid; [ -n "$PP" ] && kill "$PP" 2>/dev/null; wait "$PP" 2>/dev/null; PP=
              pid=$(shell_pid); [ -n "$pid" ] && kill -9 "$pid"; "$WINESERVER" -w; }
# the shell's threads leave in the order the server reads their sockets (its desktop-owning thread
# first would hide the race): three rounds
for r in 1 2 3; do round $r 0; round_end; done
echo "deskkeep-gate: $fails failure(s)"
[ "$fails" = 0 ]
