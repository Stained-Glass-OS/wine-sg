#!/bin/bash
. "$(dirname "$0")/scratch-home.sh"
# Gate for wine-sg 8920 (ledger i1596): the lock screen's Wine has the displays of its own
# X server, not the session's. Every Wine process shares one wineserver, and Wine recorded the
# displays machine-wide: the lock screen (its own X server, one screen over every head) read the
# session's monitors -- the session's main display, its taskbar's work area -- and its window
# came out the wrong size, part of a head black, whenever the session's Wine had written them
# last (the session changed its main display while the PC was locked). On Windows each session
# has its own displays. A process started with SG_DISPLAY_SET=<name> (sg-lock-ui, sg-consent-ui)
# now records and reads its displays apart.
# Under two Xvfb servers -- the "session" (1280x800, a shell desktop) and the "lock screen"
# (1600x900, its own window station, SG_DISPLAY_SET=lock) -- each side writes its displays last
# in turn, and a new program on the other side must still see its own X server's.
#   WINE=... test/displayset-gate.sh
# A lock screen started later, on a new X server of another size, has that X server's displays,
# not the record the last lock screen left.
# The sign-in screen (8923): no set, but SG_DISPLAY_SERVER: on a new X server, that X server's displays.
# Mutants: SG_MUTANT_DISPLAY_SET_SHARED, SG_MUTANT_DISPLAY_SET_STALE, SG_MUTANT_DISPLAY_SERVER_IGNORED
# (dlls/win32u/sysparams.c).
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
WINE=${WINE:-/opt/wine-sg/bin/wine}
WINESERVER=${WINESERVER:-$(dirname "$WINE")/wineserver}
[ -x "$WINESERVER" ] || WINESERVER=$(dirname "$WINE")/server/wineserver
MINGW=${MINGW:-x86_64-w64-mingw32-gcc}
DA=${DA:-$((300 + $$ % 200))} DB=$((${DA:-300} + 200))
W=$(mktemp -d /var/tmp/sg-displayset.XXXXXX)
fails=0 XA= XB= SP= LP=
pass() { printf 'PASS %s\n' "$*"; }
fail() { printf 'FAIL %s\n' "$*"; fails=$((fails + 1)); }
for t in Xvfb xdpyinfo "$MINGW"; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
cleanup() { set +e; [ -n "$SP" ] && kill "$SP" 2>/dev/null; [ -n "$LP" ] && kill "$LP" 2>/dev/null
            WINEPREFIX=$W/prefix "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$W/prefix"
            [ -n "$XA" ] && kill "$XA" 2>/dev/null; [ -n "$XB" ] && kill "$XB" 2>/dev/null; [ -n "${XC:-}" ] && kill "$XC" 2>/dev/null; sleep 1
            rm -rf "$W" "/tmp/.X${DA}-lock" "/tmp/.X${DB}-lock" "/tmp/.X${DC:-0}-lock"; }
trap cleanup EXIT; trap "exit 1" INT TERM
TMPDIR=/var/tmp "$MINGW" -O2 -o "$W/probe.exe" "$HERE/displayset-probe.c" -luser32 || { fail "probe did not build"; exit 1; }
Xvfb ":$DA" -screen 0 1280x800x24 -nolisten tcp >/dev/null 2>&1 & XA=$!
Xvfb ":$DB" -screen 0 1600x900x24 -nolisten tcp >/dev/null 2>&1 & XB=$!
export WINEPREFIX=$W/prefix WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
for d in "$DA" "$DB"; do i=0; while ! DISPLAY=":$d" xdpyinfo >/dev/null 2>&1 && [ $i -lt 40 ]; do sleep 0.25; i=$((i + 1)); done; done
DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
# the display containers sg-session's sg_protect_machine_registry makes at every boot (wine-sg 0011
# gives the keys beneath them a writable DACL)
for k in Video GraphicsDrivers; do
    DISPLAY= "$WINE" reg add "HKLM\\System\\CurrentControlSet\\Control\\$k" /f >/dev/null 2>&1
done
"$WINESERVER" -w
# session: the person's shell desktop on X server A; lock: X server B, a window station of its own
session() { DISPLAY=":$DA" "$WINE" "$@"; }
# (each lock screen's X server has a cookie of its own: XAUTHORITY tells them apart)
LOCKN=1
lock() { DISPLAY=":$DB" XAUTHORITY="$W/lock$LOCKN.xauth" SG_DISPLAY_SET=lock SG_WINSTATION='SgGateLock\Default' "$WINE" "$@"; }
probe() { "$1" "$W/probe.exe" 2>/dev/null | tr -d '\r' | head -1; }
# each desktop kept up by a program on it while the gate runs (as the person's programs and the
# lock screen's greeter keep theirs): a desktop's process ends a few seconds after its last program
session explorer /desktop=shell,1280x800 "$W/probe.exe" hold >/dev/null 2>&1 & SP=$!
sleep 6
s1=$(probe session)
case "$s1" in "SCREEN 1280x800 "*"MONS 1 "*) pass "the session's program: its own X server's display ($s1)" ;;
    *) fail "the session's program: '$s1' (want 1280x800)" ;; esac
# the lock screen comes up after the session: its desktop records the displays last
lock "$W/probe.exe" hold >/dev/null 2>&1 & LP=$!
sleep 6
l1=$(probe lock)
case "$l1" in "SCREEN 1600x900 VIRT 0,0 1600x900 MONS 1 "*) pass "the lock screen's program: its own X server's display ($l1)" ;;
    *) fail "the lock screen's program: '$l1' (want 1600x900)" ;; esac
s2=$(probe session)
[ "$s2" = "$s1" ] && pass "a new program in the session, after the lock screen wrote its displays: still the session's" \
    || fail "a new program in the session after the lock screen came up: '$s2' (was '$s1')"
# the session's shell starts again (as after a display change in the session): it writes last
pid=
for p in $(pgrep -u "$(id -u)" -f '^C:.windows.system32.explorer.exe /desktop'); do
    { tr '\0' '\n' < "/proc/$p/environ"; } 2>/dev/null | grep -qx "WINEPREFIX=$W/prefix" && { pid=$p; break; }
done
[ -n "$pid" ] || fail "the gate's session shell was not found"
[ -n "$pid" ] && kill -9 "$pid"
kill "$SP" 2>/dev/null; wait "$SP" 2>/dev/null
sleep 2
session explorer /desktop=shell,1280x800 "$W/probe.exe" hold >/dev/null 2>&1 & SP=$!
sleep 8
l2=$(probe lock)
[ "$l2" = "$l1" ] && pass "a new program on the lock screen, after the session wrote its displays: still the lock screen's" \
    || fail "a new program on the lock screen after the session wrote its displays: '$l2' (was '$l1')"
s3=$(probe session)
[ "$s3" = "$s1" ] && pass "the session's displays are as they were ($s3)" || fail "the session's displays: '$s3' (were '$s1')"
# the PC unlocked, the displays changed, locked again: a new lock screen, a new X server of
# another size, where nothing tells the lock screen's desktop the displays changed
kill "$LP" 2>/dev/null; wait "$LP" 2>/dev/null
for p in $(pgrep -u "$(id -u)" -f 'explorer.exe /desktop$'); do
    { tr '\0' '\n' < "/proc/$p/environ"; } 2>/dev/null | grep -qx "WINEPREFIX=$W/prefix" && kill -9 "$p"
done
kill "$XB"; wait "$XB" 2>/dev/null
Xvfb ":$DB" -screen 0 1440x900x24 -nolisten tcp >/dev/null 2>&1 & XB=$!
i=0; while ! DISPLAY=":$DB" xdpyinfo >/dev/null 2>&1 && [ $i -lt 40 ]; do sleep 0.25; i=$((i + 1)); done
LOCKN=2
lock "$W/probe.exe" hold >/dev/null 2>&1 & LP=$!
sleep 6
l3=$(probe lock)
case "$l3" in "SCREEN 1440x900 VIRT 0,0 1440x900 MONS 1 "*) pass "the next lock screen, on a new X server: its displays ($l3)" ;;
    *) fail "the next lock screen, on a new 1440x900 X server: '$l3' (the last one's record?)" ;; esac
# The sign-in screen (wine-sg 8923, GitHub #52): no display set of its own -- the machine's
# record, which the last session's Wine wrote -- but an id for each X server it gets
# (SG_DISPLAY_SERVER, from sg-login-ui). On a new X server of another size its Wine has that X
# server's displays, not the session's record; a second program of it reads the same.
DC=$((DB + 100)) XC=
Xvfb ":$DC" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XC=$!
i=0; while ! DISPLAY=":$DC" xdpyinfo >/dev/null 2>&1 && [ $i -lt 40 ]; do sleep 0.25; i=$((i + 1)); done
signin() { DISPLAY=":$DC" SG_DISPLAY_SERVER="signin-$SIGNN" SG_WINSTATION='SgGateSignin\Default' "$WINE" "$@"; }
SIGNN=1
s4=$(probe session)
case "$s4" in "SCREEN 1280x800 "*) ;; *) fail "the session's program before the sign-in screen: '$s4'" ;; esac
signin "$W/probe.exe" hold >/dev/null 2>&1 & GP=$!
sleep 6
g1=$(probe signin)
case "$g1" in "SCREEN 1024x768 VIRT 0,0 1024x768 MONS 1 "*) pass "the sign-in screen, on an X server of its own: its displays ($g1)" ;;
    *) fail "the sign-in screen on a new 1024x768 X server: '$g1' (the session's record?)" ;; esac
kill "$GP" 2>/dev/null; wait "$GP" 2>/dev/null
for p in $(pgrep -u "$(id -u)" -f 'explorer.exe /desktop$'); do
    { tr '\0' '\n' < "/proc/$p/environ"; } 2>/dev/null | grep -qx "SG_DISPLAY_SERVER=signin-1" && kill -9 "$p"
done
kill "$XC"; wait "$XC" 2>/dev/null; rm -f "/tmp/.X${DC}-lock"
echo "displayset-gate: $fails failure(s)"
[ "$fails" = 0 ]
