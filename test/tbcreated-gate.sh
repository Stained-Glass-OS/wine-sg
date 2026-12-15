#!/bin/bash
. "$(dirname "$0")/scratch-home.sh"
# Gate for wine-sg 8883 (GitHub #38): when the shell came up again -- it ended,
# or was ended -- every running program's notification-area icon was gone for
# good, until each program restarted. Windows' taskbar tells every top-level
# window "TaskbarCreated" when it comes up, and programs add their icons again.
# Under Xvfb: the shell's taskbar, a probe with an icon that re-adds it on
# TaskbarCreated; the shell is killed and started again; the probe must hear
# TaskbarCreated, and its icon must be back in the notification area.
#   WINE=... test/tbcreated-gate.sh
# Mutant: SG_MUTANT_NO_TASKBARCREATED (programs/explorer/systray.c).
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
WINE=${WINE:-/opt/wine-sg/bin/wine}
WINESERVER=${WINESERVER:-$(dirname "$WINE")/wineserver}
[ -x "$WINESERVER" ] || WINESERVER=$(dirname "$WINE")/server/wineserver
MINGW=${MINGW:-x86_64-w64-mingw32-gcc}
DPY=${DPY:-$((700 + $$ % 200))}
W=$(mktemp -d /var/tmp/sg-tbcreated.XXXXXX)
fails=0 XP= EP= PP=
pass() { printf 'PASS %s\n' "$*"; }
fail() { printf 'FAIL %s\n' "$*"; fails=$((fails + 1)); }
for t in Xvfb xdpyinfo "$MINGW"; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
cleanup() { set +e; [ -n "$PP" ] && kill "$PP" 2>/dev/null; [ -n "$EP" ] && kill "$EP" 2>/dev/null; WINEPREFIX=$W/prefix "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$W/prefix"; [ -n "$XP" ] && kill "$XP"; sleep 1; rm -rf "$W" "/tmp/.X${DPY}-lock"; }
trap cleanup EXIT
TMPDIR=/var/tmp "$MINGW" -O2 -o "$W/probe.exe" "$HERE/tbcreated-probe.c" -luser32 -lshell32 || { fail "probe did not build"; exit 1; }
Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
export DISPLAY=":$DPY" WINEPREFIX=$W/prefix WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
i=0; while ! xdpyinfo >/dev/null 2>&1 && [ $i -lt 20 ]; do sleep 0.25; i=$((i + 1)); done
DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINESERVER" -w
"$WINE" explorer /desktop=shell,1024x768 >/dev/null 2>&1 & EP=$!
sleep 8
"$WINE" "$W/probe.exe" > "$W/out" 2>/dev/null & PP=$!
sleep 4
grep -q '^ADDED 1' "$W/out" && tail -1 "$W/out" | grep -q '^RECT 1' && pass "the probe's icon is in the notification area" \
    || { fail "the probe's icon did not come up: $(tr '\n' ' ' < "$W/out" | cut -c1-200)"; exit 1; }
# the shell ends (as when it crashes or is ended from Task Manager) and starts again
# only this gate's shell: the machine's (and the person's) explorer.exe look the same to pgrep
pid=
for p in $(pgrep -u "$(id -u)" -f '^C:.windows.system32.explorer.exe /desktop'); do
    tr '\0' '\n' < "/proc/$p/environ" 2>/dev/null | grep -qx "WINEPREFIX=$W/prefix" && { pid=$p; break; }
done
[ -n "$pid" ] || { fail "the gate's shell process was not found"; exit 1; }
kill -9 "$pid"
wait "$EP" 2>/dev/null
sleep 2
"$WINE" explorer /desktop=shell,1024x768 >/dev/null 2>&1 & EP=$!
sleep 10
grep -q '^READDED 1' "$W/out" && pass "the program heard TaskbarCreated and added its icon again" \
    || fail "no TaskbarCreated reached the program: $(grep -c READDED "$W/out") READDED lines"
tail -1 "$W/out" | grep -q '^RECT 1' && pass "its icon is back in the notification area" \
    || fail "its icon is not back: $(tail -1 "$W/out")"
echo "tbcreated-gate: $fails failure(s)"
[ "$fails" = 0 ]
