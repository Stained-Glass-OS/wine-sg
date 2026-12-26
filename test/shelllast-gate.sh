#!/bin/bash
. "$(dirname "$0")/scratch-home.sh"
# Gate for the shell's desktop staying open when its last program leaves (wine-sg 0526, rebase onto
# Wine 12). wineserver closes a desktop when the one remaining user is the owner of its window (users ==
# the owner's running threads) and posts it WM_CLOSE: the desktop process quits. On 10.0 the session's
# shell desktop stayed open only because start.exe (`wine explorer /desktop=shell,...`, the session's
# own way) waited on the shell and counted as a user; Wine 12's start.exe never attaches to the desktop,
# so a second after the last program closed -- a sign-in helper (Active Setup, the packages' Start
# entries) was enough -- the shell quit and the session ended with it. On Windows the shell runs
# until the person signs out. Under Xvfb, both ways of starting the shell (through start.exe, and
# a launcher that does not wait): a program comes and goes; 4 s later the shell must still run and
# its desktop must still open by its name.
# Mutant: SG_MUTANT_SHELL_DESKTOP_CLOSES_WITH_LAST_PROGRAM (server/winstation.c).
# A build tree's wine starts the build tree's server/wineserver (not $WINESERVER).
#   WINE=... test/shelllast-gate.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
WINE=${WINE:-/opt/wine-sg/bin/wine}
WINESERVER=$(sg_wineserver)
export WINESERVER
MINGW=${MINGW:-x86_64-w64-mingw32-gcc}
DPY=${DPY:-$((700 + $$ % 200))}
W=$(mktemp -d /var/tmp/sg-shelllast.XXXXXX)
fails=0 XP= EP=
pass() { printf 'PASS %s\n' "$*"; }
fail() { printf 'FAIL %s\n' "$*"; fails=$((fails + 1)); }
for t in Xvfb xdpyinfo "$MINGW"; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
[ -x "$WINESERVER" ] || { echo "SKIP: no wineserver at $WINESERVER"; exit 77; }
cleanup() { set +e; [ -n "$EP" ] && kill "$EP" 2>/dev/null; WINEPREFIX=$W/prefix "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$W/prefix"; [ -n "$XP" ] && kill "$XP"; sleep 1; rm -rf "$W" "/tmp/.X${DPY}-lock"; }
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
round() {  # round NAME: the shell started that way; a program comes and goes; shell and desktop checked
    local pid
    case $1 in
    start.exe) "$WINE" explorer /desktop=shell,1024x768 >/dev/null 2>&1 & EP=$! ;;
    launcher) "$WINE" "$W/launch.exe" >/dev/null 2>&1 ;;
    esac
    sleep 10   # the shell's own sign-in helpers come and go first
    pid=$(shell_pid)
    [ -n "$pid" ] || { fail "$1: the shell did not start (or quit when its sign-in helpers ended)"; return; }
    "$WINE" "$W/probe.exe" 2 > "$W/out-$1" 2>/dev/null
    grep -q '^DESK 1' "$W/out-$1" || { fail "$1: the program did not come up on the shell's desktop: $(tr '\n' ' ' < "$W/out-$1")"; return; }
    sleep 4
    kill -0 "$pid" 2>/dev/null && pass "$1: the shell still runs after its last program left" \
        || fail "$1: the shell quit after its last program left (the session would end)"
    "$WINE" "$W/probe.exe" 1 > "$W/out2-$1" 2>/dev/null
    grep -q '^DESK 1' "$W/out2-$1" && pass "$1: ... and its desktop is still open (a new program joins it)" \
        || fail "$1: ... and its desktop was closed: $(tr '\n' ' ' < "$W/out2-$1")"
    pid=$(shell_pid); [ -n "$pid" ] && kill -9 "$pid"
    [ -n "$EP" ] && { kill "$EP" 2>/dev/null; wait "$EP" 2>/dev/null; EP=; }
    "$WINESERVER" -k 2>/dev/null; "$WINESERVER" -w
}
round start.exe
round launcher
echo "shelllast-gate: $fails failure(s)"
[ "$fails" = 0 ]
