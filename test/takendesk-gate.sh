#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The shell's desktop taken before the shell (patches/sg/8311; ledger i0709). A Windows program
# that opens a window before the shell -- at sign-in, or in the second sg-session's supervisor
# takes to restart a shell that died -- makes Wine start a desktop process of its own (a bare
# explorer /desktop, itself a shell for the desktop "shell"). The shell's explorer then exited 0
# at once, which the supervisor takes for a sign-out: "shell exited cleanly: ending the session"
# and the session ended by itself. Now it watches the process that took the desktop:
#   taken:    started after a program made the desktop, the shell explorer keeps running
#   owner dies (no sign-out): it ends with 1, so the supervisor starts the shell again
#   sign-out (wineboot --end-session --logoff): it ends with 0, and the session ends
#   free desktop: the shell explorer still makes it and stays (no change)
#
#   WINE=/opt/wine-sg/bin/wine test/takendesk-gate.sh
#   WINESERVER=... when it is not beside $WINE (a build tree)
# Mutant: SG_MUTANT_TAKEN_DESKTOP_EXITS (programs/explorer/desktop.c).
set -u
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v Xvfb >/dev/null || { echo "SKIP: needs Xvfb"; exit 77; }
RC=0; DPY=${SG_TAKENDESK_DPY:-133}; XP=""
T=$(mktemp -d /var/tmp/sg-takendesk.XXXXXX)
# before WINEPREFIX is set: sg_kill_prefix ends whatever carries it
Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER DISPLAY=":$DPY"
cleanup() {
    "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"
    [ -n "$XP" ] && kill "$XP" 2>/dev/null
    rm -f "/tmp/.X$DPY-lock"; rm -rf "$T"
}
trap cleanup EXIT INT TERM
pass() { echo "PASS  $*"; }
fail() { echo "FAIL  $*"; RC=1; }
w() { python3 -c "import time; time.sleep($1)"; }
w 1
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 800x600 /f >/dev/null 2>&1
"$WINESERVER" -w

explorers() {   # pids of explorer.exe processes of this prefix
    for p in /proc/[0-9]*; do
        { tr '\0' '\n' < "$p/environ"; } 2>/dev/null | grep -qx "WINEPREFIX=$WINEPREFIX" || continue
        case "$( { tr '\0' ' ' < "$p/cmdline"; } 2>/dev/null)" in *explorer.exe*) echo "${p#/proc/}" ;; esac
    done
}
alive() { kill -0 "$1" 2>/dev/null; }
wait_exit() {   # pid seconds -> the exit status in $EXIT, 0 if it ended in time
    _i=0; while alive "$1" && [ $_i -lt $(( $2 * 5 )) ]; do w 0.2; _i=$((_i + 1)); done
    alive "$1" && return 1
    wait "$1"; EXIT=$?; return 0
}
taken() {   # a program first: Wine makes the desktop; then the shell explorer
    "$WINE" winver >/dev/null 2>&1 &
    w 6
    OWNER=$(explorers | head -1)
    "$WINE" explorer /desktop=shell,800x600 >/dev/null 2>&1 & SHELL=$!
    w 6
}

# --- taken, then the owner dies without a sign-out --------------------------------------------
taken
[ -n "$OWNER" ] && pass "a program before the shell: Wine made the desktop (process $OWNER)" || fail "no desktop process for the program"
if alive "$SHELL"; then pass "the shell explorer, finding the desktop taken, keeps running (was: exit 0 at once)"
else wait "$SHELL"; fail "the shell explorer ended at once (exit $?): the supervisor would end the session"; fi
for p in $(explorers); do [ "$p" = "$SHELL" ] || kill -9 "$p" 2>/dev/null; done
if wait_exit "$SHELL" 15; then
    [ "$EXIT" != 0 ] && pass "the owner died without a sign-out: it ends with $EXIT (the supervisor starts the shell again)" \
        || fail "the owner died: it ended with 0 (taken for a sign-out)"
else fail "the owner died: the shell explorer is still waiting"; fi
"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; "$WINESERVER" -w 2>/dev/null; w 1

# --- taken, then a sign-out -------------------------------------------------------------------
taken
alive "$SHELL" || fail "second run: the shell explorer ended at once"
timeout -s KILL 60 "$WINE" wineboot --end-session --logoff >/dev/null 2>&1
if wait_exit "$SHELL" 30; then
    [ "$EXIT" = 0 ] && pass "a sign-out: it ends with 0 (the session ends)" || fail "a sign-out: it ended with $EXIT (the supervisor would restart the shell)"
else fail "a sign-out: the shell explorer did not end"; fi
"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; "$WINESERVER" -w 2>/dev/null; w 1

# --- a free desktop: the shell explorer makes it ----------------------------------------------
"$WINE" explorer /desktop=shell,800x600 >/dev/null 2>&1 & SHELL=$!
w 6
alive "$SHELL" && pass "a free desktop: the shell explorer makes it and stays" || { wait "$SHELL"; fail "a free desktop: it ended ($?)"; }
timeout -s KILL 60 "$WINE" wineboot --end-session --logoff >/dev/null 2>&1
if wait_exit "$SHELL" 30; then
    [ "$EXIT" = 0 ] && pass "...and a sign-out ends it with 0, as before" || fail "own desktop sign-out: exit $EXIT"
else fail "own desktop: a sign-out did not end it"; fi

[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
