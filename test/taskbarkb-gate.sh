#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The taskbar from the keyboard (patches/sg/9025, ledger i0759), typed on the X keyboard, as Windows 10:
#   Win+T: the keyboard on the first program's button; again, the next; Left goes back; Enter is a
#     click (that window comes forward); Esc gives the keyboard back to the window that had it;
#   Win+Shift+T: from the last button;
#   Win+B: the keyboard on the notification area's first icon; Enter tells the icon it was chosen
#     from the keyboard (NIN_KEYSELECT, a version 4 icon);
#   Win+,: a peek at the desktop while the Windows key is held, gone when it is let go;
#   Snap Assist: a window snapped to a half (Win+Left), the other half shows the other windows; Enter
#     snaps the first into it; Esc closes it; with SnapAssist = 0 it does not come;
#   a file's menu says "Create shortcut", as Windows' (Wine said "Create Link"); a folder's and a drive's
#     menu has "Open in new window" under Open (9027).
#
#   WINE=/opt/wine-sg/bin/wine test/taskbarkb-gate.sh
# Mutants: explorer built with -DSG_MUTANT_TASKBAR_NO_KEYBOARD, -DSG_MUTANT_NO_PEEK, -DSG_MUTANT_NO_SNAP_ASSIST; shell32 with -DSG_MUTANT_NO_NEW_WINDOW.
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
command -v "$MINGW" >/dev/null && command -v xdotool >/dev/null || { echo "SKIP: needs mingw-w64 and xdotool"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-taskbarkb.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;winedbg.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT INT TERM
"$MINGW" -O2 -o "$T/vdesk-probe.exe" "$HERE/vdesk-probe.c" -ldwmapi -lgdi32 -lole32 &&
"$MINGW" -O2 -o "$T/taskbarkb-probe.exe" "$HERE/taskbarkb-probe.c" -lshell32 -lole32 -luuid || { fail "probe did not build"; exit 1; }
sg_gate_display || exit $?
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
sg_prefix_safe "$WINEPREFIX" || exit 1
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x700 /f >/dev/null 2>&1
"$WINESERVER" -w
C="$WINEPREFIX/drive_c"
cp "$T/vdesk-probe.exe" "$T/taskbarkb-probe.exe" "$C/"
cd "$C" || exit 1
Q() { timeout -s KILL 30 "$WINE" taskbarkb-probe.exe "$@" 2>/dev/null | tr -d '\r'; }
FG() { timeout -s KILL 30 "$WINE" vdesk-probe.exe foreground 2>/dev/null | tr -d '\r'; }
K() { xdotool key "$@"; sleep 1.2; }
WINEDEBUG=-all "$WINE" explorer /desktop=shell,1024x700 >/dev/null 2>&1 &
sleep 8
"$WINE" taskbarkb-probe.exe icon 'C:\icon.log' >/dev/null 2>&1 &
"$WINE" vdesk-probe.exe window One 60 60 >/dev/null 2>&1 &
sleep 3
"$WINE" vdesk-probe.exe window Two 400 200 >/dev/null 2>&1 &
sleep 4
K super+1; K super+1; K super+1   # One in front (a click on its button; started from outside it may be behind)
f0=$(FG)
K super+t; f1=$(Q focus)
K super+t; f2=$(Q focus)
K Left; f3=$(Q focus)
K Right; K Return; sleep 1; f4=$(Q focus); g4=$(FG)
K super+t; K Escape; f5=$(Q focus); g5=$(FG)
K super+shift+t; f6=$(Q focus); K Escape
K super+b; f7=$(Q focus)
K Return; sleep 1
xdotool keydown super; sleep 0.3; xdotool key comma; sleep 1.5; p1=$(Q peek)
[ -n "${SHOT:-}" ] && xwd -root -silent | convert xwd:- "$SHOT"
xdotool keyup super; sleep 1.5; p2=$(Q peek)
# Snap Assist: One to the left half; the other half offers Two; Enter snaps it there
K super+1; K super+1; K super+1; g6=$(FG)
K super+Left; a1=$(Q assist)
K Return; sleep 1; a2=$(Q assist); r1=$(timeout -s KILL 30 "$WINE" vdesk-probe.exe rect One 2>/dev/null | tr -d '\r'); r2=$(timeout -s KILL 30 "$WINE" vdesk-probe.exe rect Two 2>/dev/null | tr -d '\r')
K super+1; K super+Right; K super+Right; a3=$(Q assist); K Escape; a4=$(Q assist)
"$WINE" reg add 'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' /v SnapAssist /t REG_DWORD /d 0 /f >/dev/null 2>&1
K super+Left; a5=$(Q assist); K Escape
m1=$(Q menu)
mkdir -p "$C/Photos"; m2=$(Q foldermenu 'C:\Photos'); m3=$(Q foldermenu 'C:\')
printf '      %s\n' "start $f0" "Win+T $f1" "Win+T $f2" "Left $f3" "Enter $f4 $g4" "Esc $f5 $g5" "Win+Shift+T $f6" "Win+B $f7" "peek $p1 / $p2" \
    "folder $m2" "drive $m3" "assist ($g6) $a1 | after Enter $a2 | One $r1 | Two $r2 | again $a3 | Esc $a4 | off $a5" "$m1"
[ "$f1" = "focus=button title=One" ] && pass "Win+T: the keyboard on the first program's button" || fail "Win+T: $f1 (front: $f0)"
[ "$f2" = "focus=button title=Two" ] && pass "Win+T again: the next button" || fail "Win+T again: $f2"
[ "$f3" = "focus=button title=One" ] && pass "Left: back to the one before" || fail "Left: $f3"
[ "$f4" = "focus=none" ] && [ "$g4" = "foreground=Two" ] && pass "Enter: a click -- Two comes forward, the keyboard is its" || fail "Enter: $f4 $g4"
[ "$f5" = "focus=none" ] && [ "$g5" = "foreground=Two" ] && pass "Esc: the keyboard goes back to the window that had it" || fail "Esc: $f5 $g5"
[ "$f6" = "focus=button title=Two" ] && pass "Win+Shift+T: from the last button" || fail "Win+Shift+T: $f6"
[ "$f7" = "focus=icon" ] && pass "Win+B: the keyboard on the notification area" || fail "Win+B: $f7"
grep -q '^msg=0x401' "$C/icon.log" 2>/dev/null && pass "Enter on the icon: NIN_KEYSELECT, as Windows tells a version 4 icon" \
    || fail "icon callbacks: $(tr -d '\r' < "$C/icon.log" 2>/dev/null | tr '\n' ' ')"
[ "$p1" = "peek=1" ] && [ "$p2" = "peek=0" ] && pass "Win+,: a peek at the desktop while the key is held, gone when it is let go" \
    || fail "peek: held $p1, let go $p2"
W=$(xwininfo -root | awk '/Width:/ {print $2}'); H=$((W / 2))
case "$a1" in "assist=1 rect=$H,"*",$W,"*) pass "Snap Assist: One snapped left, the right half offers the other window ($a1)" ;; *) fail "Snap Assist: $a1 (front $g6)" ;; esac
l1=$(echo "$r1" | sed 's/^rect=\([-0-9]*\),.*/\1/'); l2=$(echo "$r2" | sed 's/^rect=\([-0-9]*\),.*/\1/')
[ "$a2" = "assist=0" ] && [ "$l1" = 0 ] && [ "$l2" = "$H" ] && pass "...Enter snaps it into the right half, beside One" || fail "Snap Assist Enter: $a2; One $r1; Two $r2"
case "$a3" in "assist=1 "*) [ "$a4" = "assist=0" ] && pass "...Esc closes it, nothing moves" || fail "Snap Assist Esc: $a4" ;; *) fail "Snap Assist again: $a3" ;; esac
[ "$a5" = "assist=0" ] && pass "...not with SnapAssist = 0 (Settings: \"show what I can snap next to it\" off)" || fail "SnapAssist 0: $a5"
case "$m2" in "items=&Open|Open in new &window|"*) pass "a folder's menu: Open, then \"Open in new window\" (9027)" ;; *) fail "folder menu: $m2" ;; esac
case "$m3" in "items="*"|Open in new &window|"*|"items="*"Open in new &window"*) pass "...a drive's too" ;; *) fail "drive menu: $m3" ;; esac
[ "$m1" = "menu=Create &shortcut" ] && pass "a file's menu: \"Create shortcut\", as Windows'" || fail "item menu: $m1"
"$WINESERVER" -k 2>/dev/null; "$WINESERVER" -w 2>/dev/null
sg_kill_prefix "$WINEPREFIX"
[ $RC = 0 ] && echo "taskbarkb-gate: all PASS" || echo "taskbarkb-gate: FAIL"
exit $RC
