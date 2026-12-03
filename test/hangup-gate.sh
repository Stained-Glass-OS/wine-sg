#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A process killed from outside does not end with 0 (patches/sg/8324; ledger i1417). When a Wine
# process is killed with SIGKILL (kill -9, the out-of-memory killer), the server sees its threads'
# sockets and its own pipe hang up, in no set order: with the pipe first the process ends with 1 (a
# violent death), with the threads first with the last thread's 0 -- success. The session's shell
# explorer ended with 0 every time: sg-session's supervisor runs "wine explorer /desktop=shell,WxH",
# took the shell killed so for a sign-out, and ended the session instead of restarting the shell.
# Now it ends with 1 either way, the code Windows gives a process ended from outside (Task Manager's
# End task); a process that exits keeps its code, as does a thread that ends itself.
#   the shell (Xvfb): "wine explorer /desktop=shell,800x600", its explorer.exe killed -9 (3 times):
#     the command ends with nonzero
#   a 41-thread probe killed -9 (5 times): exit code 1
#   WINE=/opt/wine-sg/bin/wine test/hangup-gate.sh
# Mutant: SG_MUTANT_HANGUP_EXIT_ZERO (server/thread.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
RC=0
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: x86_64-w64-mingw32-gcc not installed"; exit 77; }
command -v Xvfb >/dev/null || { echo "SKIP: needs Xvfb"; exit 77; }
DPY=${SG_HANGUP_DPY:-152}; XP=""
T=$(mktemp -d /var/tmp/sg-hangup.XXXXXX)
# before WINEPREFIX is set: sg_kill_prefix ends whatever carries it
Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER DISPLAY=":$DPY"
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -f "/tmp/.X$DPY-lock"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -municode -o "$T/hangup-probe.exe" "$HERE/hangup-probe.c" \
    || { echo "FAIL  probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 800x600 /f >/dev/null 2>&1
"$WINESERVER" -w
sg_prefix_safe "$WINEPREFIX" || exit 1
run() { timeout -s KILL 90 "$WINE" "$T/hangup-probe.exe" "$@" 2>/dev/null </dev/null | tr -d '\r'; }
find_child() {   # the sleeping child's unix pid
    for p in /proc/[0-9]*; do
        { tr '\0' '\n' < "$p/environ"; } 2>/dev/null | grep -qx "WINEPREFIX=$WINEPREFIX" || continue
        c=$( { tr '\0' ' ' < "$p/cmdline"; } 2>/dev/null)
        case "$c" in *watch*) ;; *hangup-probe.exe*sleep*) echo "${p#/proc/}" ;; esac
    done
}
# the shell killed from outside, as sg-session runs it
shell_codes=""
for n in 1 2 3; do
    "$WINE" explorer /desktop=shell,800x600 >/dev/null 2>&1 &
    SP=$!
    sleep 6
    E=""
    for p in /proc/[0-9]*; do
        { tr '\0' '\n' < "$p/environ"; } 2>/dev/null | grep -qx "WINEPREFIX=$WINEPREFIX" || continue
        case "$( { tr '\0' ' ' < "$p/cmdline"; } 2>/dev/null)" in *explorer.exe*/desktop=shell*) E=${p#/proc/} ;; esac
    done
    if [ -z "$E" ]; then shell_codes="$shell_codes none"; kill "$SP" 2>/dev/null; continue; fi
    kill -9 "$E"
    wait "$SP"; shell_codes="$shell_codes $?"
    "$WINESERVER" -k 2>/dev/null; "$WINESERVER" -w 2>/dev/null
done
case " $shell_codes " in
    *" 0 "*|*none*) echo "FAIL  the shell's explorer killed with SIGKILL: \"wine explorer /desktop=shell\" ended with$shell_codes (0: the session ends)"; RC=1 ;;
    *) echo "PASS  the shell's explorer killed with SIGKILL (3 times): \"wine explorer /desktop=shell\" ended with$shell_codes, not 0 (the shell is restarted)" ;;
esac

# killed from outside, five times (which hang-up the server sees first is chance)
zero=0; one=0; other=""
for n in 1 2 3 4 5; do
    timeout -s KILL 90 "$WINE" "$T/hangup-probe.exe" watch sleep 40 > "$T/watch.out" 2>/dev/null </dev/null &
    WP=$!
    i=0; while ! grep -q started "$T/watch.out" 2>/dev/null && [ $i -lt 100 ]; do sleep 0.2; i=$((i + 1)); done
    sleep 1.5
    child=$(find_child | head -1)
    [ -n "$child" ] || { echo "FAIL  run $n: the child process was not found"; RC=1; kill "$WP" 2>/dev/null; continue; }
    kill -9 "$child"
    wait "$WP"
    code=$(tr -d '\r' < "$T/watch.out" | sed -n 's/^exit: //p')
    case "$code" in 0) zero=$((zero + 1)) ;; 1) one=$((one + 1)) ;; *) other="$other $code" ;; esac
done
if [ "$zero" = 0 ] && [ -z "$other" ]; then echo "PASS  killed with SIGKILL (a 41-thread process, 5 times): exit code 1 every time"
else echo "FAIL  killed with SIGKILL: exit code 0 $zero times, 1 $one times${other:+, other:$other}"; RC=1; fi
# exiting keeps its own code
for n in 0 7; do
    got=$(run watch exit $n | sed -n 's/^exit: //p')
    [ "$got" = "$n" ] && echo "PASS  ExitProcess($n): exit code $n" || { echo "FAIL  ExitProcess($n): exit code '$got'"; RC=1; }
done
got=$(run thread 5 | sed -n 's/^thread: //p')
[ "$got" = 5 ] && echo "PASS  a thread that ends itself with 5: exit code 5" || { echo "FAIL  a thread's ExitThread(5): '$got'"; RC=1; }
got=$(run watch thread 5 | sed -n 's/^exit: //p')
[ "$got" = 0 ] && echo "PASS  ...and its process then exits with 0" || { echo "FAIL  the thread probe's process: exit code '$got'"; RC=1; }
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
