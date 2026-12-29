#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# An administrator's program starts a Linux one: its window is on that program's own display, the person works in it, and
# nothing of the session comes before it without the person's own action (8957, ledger i1874; one foreground for the
# session, 8972). Wine heard only that its own window had lost the keyboard, took the display for left, and a session
# window that opened by itself came to the front.
#   WINE=/opt/wine-sg/bin/wine test/adminlinux-gate.sh   (WINESERVER=..., GATE_INC=<Wine source>/include for a build tree)
# Uses fgelev-probe.c and fgelev-wm.c (the compositor's stand-in). Mutant: SG_MUTANT_ELEVATED_LINUX_IS_NOBODY (server/queue.c)
set -u
unset DISPLAY XAUTHORITY SG_WINSTATION
rc=0
pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; rc=1; }
HERE=$(cd "$(dirname "$0")" && pwd)
WINE=${WINE:-/opt/wine-sg/bin/wine}
WINESERVER=${WINESERVER:-$(dirname "$WINE")/wineserver}
MINGW=${MINGW:-x86_64-w64-mingw32-gcc}
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
for t in Xvfb xdotool xprop cc "$MINGW"; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
T=$(mktemp -d /var/tmp/sg-adminlinux.XXXXXX)
export WINEPREFIX="$T/pfx" WINEDEBUG=-all WINEDLLOVERRIDES="winemenubuilder.exe=d;mscoree,mshtml=" WINESERVER
XA="" XB="" XC="" WM="" WM2="" AP=""
cleanup() {
    "$WINESERVER" -k 2>/dev/null
    for p in $AP $WM $WM2 $XA $XB $XC; do kill "$p" 2>/dev/null; done
    rm -rf "$T"
}
trap cleanup EXIT
trap 'exit 1' INT TERM
"$MINGW" -O2 -o "$T/fgelev-probe.exe" "$HERE/fgelev-probe.c" -lgdi32 || { fail "probe did not build"; exit 1; }
cc -O2 -o "$T/app" "$HERE/adminlinux-app.c" -lX11 && cc -O2 -o "$T/wm" "$HERE/fgelev-wm.c" -lX11 || { echo "SKIP: no libX11 headers"; exit 77; }
Xvfb -displayfd 3 -screen 0 1280x800x24 -nolisten tcp 3>"$T/a" >/dev/null 2>&1 & XA=$!
Xvfb -displayfd 3 -screen 0 1280x800x24 -nolisten tcp 3>"$T/b" >/dev/null 2>&1 & XB=$!
Xvfb -displayfd 3 -screen 0 1280x800x24 -nolisten tcp 3>"$T/c" >/dev/null 2>&1 & XC=$!
i=0; while { [ ! -s "$T/a" ] || [ ! -s "$T/b" ] || [ ! -s "$T/c" ]; } && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
A=":$(cat "$T/a")" B=":$(cat "$T/b")" B2=":$(cat "$T/c")"   # the session's, and one of each elevated program
export DISPLAY="$A"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
C="$WINEPREFIX/drive_c"; cp "$T/fgelev-probe.exe" "$C/"; cd "$C" || exit 1
# made by a program before the shell comes, in other letters: the shell's desktop all the same, and the only one
# (before the setting that starts every program on "shell")
"$WINE" fgelev-probe.exe hold > "$T/hold.out" 2>/dev/null &
i=0; while [ ! -s "$T/hold.out" ] && [ $i -lt 100 ]; do sleep 0.2; i=$((i + 1)); done
o=$(tr -d '\r' < "$T/hold.out"); [ "$o" = shells=1 ] && pass "one desktop for the shell, however a program writes its name" || fail "desktops named shell: [$o]"
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1280x800 /f >/dev/null 2>&1
"$WINE" explorer /desktop=shell,1280x800 > "$T/explorer.out" 2>&1 &
i=0; while ! grep -q 'desktop message loop starting' "$T/explorer.out" 2>/dev/null && [ $i -lt 60 ]; do sleep 0.5; i=$((i + 1)); done
sleep 3
DISPLAY="$B" "$T/wm" > "$T/wm.log" & WM=$!
DISPLAY="$B2" "$T/wm" > "$T/wm2.log" & WM2=$!
i=0; while ! grep -q READY "$T/wm.log" && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done

# set_foreground_window's number in the server's protocol, for requests made by hand
FGELEV_REQ=""
for d in ${GATE_INC:-} "$HERE"/../build/wine-*/include; do
    [ -f "$d/wine/server_protocol.h" ] || continue
    FGELEV_REQ=$(awk '/^enum request$/ { on = 1; n = -1; next } on && /REQ_/ { n++; if ($1 == "REQ_set_foreground_window,") { print n; exit } }' "$d/wine/server_protocol.h")
    break
done
export FGELEV_REQ

S() { "$WINE" fgelev-probe.exe win "$@" >/dev/null 2>&1 & sleep 3; }
E() { n=$1; d=$B; [ "$n" = 7 ] || d=$B2; shift; DISPLAY="$d" SG_WINSTATION="WinSta0\\sg-elevated-$n" "$WINE" fgelev-probe.exe win "$@" >/dev/null 2>&1 & sleep 5; }
ask() { : > "$C/$1.out"; echo "$2" > "$C/$1.new"; mv "$C/$1.new" "$C/$1.cmd"
    i=0; while [ ! -s "$C/$1.out" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done; sleep 0.8; tr -d '\r' < "$C/$1.out" | tail -1; }
row() { "$WINE" fgelev-probe.exe list 2>/dev/null | tr -d '\r' | grep " $1\$"; }
hwnd() { row "$1" | cut -d' ' -f2; }
xwin() { row "$1" | cut -d' ' -f3; }
flash() { row "$1" | cut -d' ' -f4; }
typeA() { DISPLAY="$A" xdotool type --delay 40 "$1"; sleep 0.8; }
typeB() { DISPLAY="$B" xdotool type --delay 40 "$1"; sleep 0.8; }
wmlog() { grep -c "^$1" "$T/wm.log"; }

S SesA 100 80; S SesB 500 400
DISPLAY="$A" xdotool mousemove 300 200 click 1; sleep 1; typeA abc
[ "$(ask SesA text)" = abc ] && pass "the person types in a session window" || fail "SesA has [$(ask SesA text)]"
E 7 AdmA 200 150; H=$(hwnd AdmA); ask SesA "setfg $H" >/dev/null; sleep 1; typeB ghi
[ "$(ask AdmA text)" = ghi ] && pass "and then in the administrator's program" || fail "AdmA has [$(ask AdmA text)]"
o="$(ask SesB setfg)$(ask SesA setfg)"; [ "$o $(wmlog YIELD)" = "00 0" ] && pass "no session program comes before it" || fail "before the Linux window: $o, yields $(wmlog YIELD)"

DISPLAY="$B" "$T/app" > "$T/app.log" 2>&1 & AP=$!
i=0; while ! grep -q FOCUS "$T/app.log" && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done; sleep 1
typeB xyz; case "$(grep -c ^KEY "$T/app.log")" in 3) pass "it starts a Linux program, and the person types in that" ;; *) fail "the Linux window: $(tr '\n' ' ' < "$T/app.log")" ;; esac
held() {    # what is said while the person works in the Linux window
    o="$(ask SesB setfg)$(ask SesA setfg)"
    [ "$o $(wmlog YIELD)" = "00 0" ] && pass "$1: no session program comes before it, nor the one that was in front there" || fail "$1: SesB, SesA: $o, yields $(wmlog YIELD)"
}
held "the person in the Linux window"
S SesC 300 300; o="$(ask SesC setfg)"
[ "$o $(wmlog YIELD)" = "0 0" ] && pass "nor a session program that starts now" || fail "SesC: $o, yields $(wmlog YIELD)"
if [ -n "$FGELEV_REQ" ]; then
    o=$(ask SesB "raw $(hwnd SesB) 0 1"); case "$o" in refused=1*) pass "nor one that waits out the lock's time-out ($o)" ;; *) fail "with the lock timed out: $o" ;; esac
else echo "SKIP  the lock's time-out (GATE_INC=<Wine source>/include)"; fi
typeB q; case "$(grep -c ^KEY "$T/app.log")" in 4) pass "the keys still go to the Linux window" ;; *) fail "keys: $(grep -c ^KEY "$T/app.log")" ;; esac
a=$(wmlog ACTIVE); o=$(ask AdmA setfg); [ "$o" = 1 ] && [ "$(wmlog ACTIVE)" -gt "$a" ] && pass "its own program comes before it" || fail "AdmA: $o, asked $(( $(wmlog ACTIVE) - a ))"
held "in its program again"
# back to the Linux window, then the person clicks a session window: the compositor takes the keyboard from the display
DISPLAY="$B" xdotool windowactivate "$(sed -n 's/^WINDOW //p' "$T/app.log")" 2>/dev/null; sleep 1; held "in the Linux window again"
DISPLAY="$B" "$T/wm" lost; DISPLAY="$A" xdotool mousemove 300 200 click 1; sleep 1; typeA def
[ "$(ask SesA text)" = abcdef ] && pass "the person clicks a session window and types there" || fail "SesA has [$(ask SesA text)]"
o="$(ask SesA setfg)$(ask SesB setfg)"; [ "$o" = 10 ] && pass "which has the right then, and no other" || fail "SesA, SesB: $o"
kill "$AP" 2>/dev/null; AP=""
[ $rc = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $rc
