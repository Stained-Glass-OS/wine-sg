#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# An activated window comes to the top of the Z order, as on Windows (patches/sg/8564). In the
# shell's virtual desktop nothing raised it in Wine's own order: the X window was put in front but
# clicks and WindowFromPoint still went to the window that had been in front, and at the next
# restack that one came back over the active window -- Postman stayed over HeidiSQL after
# HeidiSQL's taskbar button was clicked (i1141; HeidiSQL is a Delphi program: its taskbar button is
# a 0x0 application window that hands the activation to its form). Wine's order followed X only
# through exposures (update_window_zorder), and a composited desktop (sg-deskcomp) has none when a
# window is raised; here the desktop's windows are redirected as the compositor has them
# (test/zowned-xhelper.c). A window of another program
# is in front; a plain window and a Delphi-like pair are each brought forward with
# SetForegroundWindow (test/actraise-probe.c). Foreground lock off for the probe (it has no input).
#   WINE=/opt/wine-sg/bin/wine test/actraise-gate.sh
# Mutant: SG_MUTANT_ACTIVATE_NO_RAISE (win32u).
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW=x86_64-w64-mingw32-gcc
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
CC="${CC:-gcc}"
for t in Xvfb xdotool $CC $MINGW; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
T=$(mktemp -d /var/tmp/sg-actraise.XXXXXX)
export WINEPREFIX="$T/pfx" WINEDEBUG=-all WINEDLLOVERRIDES="winemenubuilder.exe=d;mscoree,mshtml=" WINESERVER
XP=
HP=
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$T/pfx"; [ -n "$HP" ] && kill "$HP" 2>/dev/null; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -rf "$T"' EXIT INT TERM
"$MINGW" -O2 -o "$T/probe.exe" "$HERE/actraise-probe.c" -mwindows || { echo "FAIL  probe did not build"; exit 1; }
"$CC" -O2 -o "$T/xhelper" "$HERE/zowned-xhelper.c" -lX11 -lXcomposite || { echo "FAIL  X helper did not build"; exit 1; }
Xvfb -displayfd 3 -screen 0 1024x700x24 -nolisten tcp 3>"$T/display" >/dev/null 2>&1 & XP=$!
i=0; while [ ! -s "$T/display" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
export DISPLAY=":$(cat "$T/display")"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x700 /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Control Panel\Desktop' /v ForegroundLockTimeout /t REG_DWORD /d 0 /f >/dev/null 2>&1
"$WINESERVER" -w
"$WINE" explorer /desktop=shell,1024x700 >/dev/null 2>&1 &
i=0; while ! xdotool search --name 'shell - Wine Desktop' >/dev/null 2>&1 && [ $i -lt 60 ]; do sleep 0.5; i=$((i + 1)); done
DESK=$(xdotool search --name 'shell - Wine Desktop' 2>/dev/null | head -1)
[ -n "$DESK" ] || { echo "FAIL  the virtual desktop did not open"; exit 1; }
"$T/xhelper" redirect "$DESK" > "$T/helper.out" 2>&1 &
HP=$!
i=0; while ! grep -q redirected "$T/helper.out" 2>/dev/null && [ $i -lt 20 ]; do sleep 0.25; i=$((i + 1)); done
grep -q redirected "$T/helper.out" || { echo "FAIL  could not redirect the desktop's X windows (Composite)"; exit 1; }
sleep 2
cp "$T/probe.exe" "$WINEPREFIX/drive_c/"
cd "$WINEPREFIX/drive_c"
"$WINE" probe.exe back > "$T/back.out" 2>/dev/null &
P=$!
i=0; while ! grep -q ready "$T/back.out" 2>/dev/null && [ $i -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
"$WINE" probe.exe front >/dev/null 2>&1 &
wait $P
out=$(tr -d '\r' < "$T/back.out")
printf '%s\n' "$out" | sed 's/^/      /'
rc=0
chk() { printf '%s\n' "$out" | grep -q "$1" && echo "PASS  $2" || { echo "FAIL  $2"; rc=1; }; }
chk 'under=1'      "another program's window is in front of both"
chk 'plain_fg=1'   "SetForegroundWindow brings the plain window to the foreground"
chk 'plain_top=1'  "and to the top of the Z order"
chk 'plain_hit=1'  "and WindowFromPoint finds it there"
chk 'form_fg=1'    "the application window's activation goes to its form"
chk 'form_top=1'   "the form is on top of the Z order"
chk 'form_hit=1'   "and WindowFromPoint finds it there"
chk 'again_under=1' "another program's window comes in front of the form again"
chk 'again_fg=1'   "the application window brought forward again: the form (still its thread's active window) is in the foreground"
chk 'again_top=1'  "and on top of the Z order"
chk 'again_hit=1'  "and WindowFromPoint finds it there"
chk 'front_alive=1' "the other program's window was there throughout"
chk 'done=1'       "the probe ran to the end"
[ $rc = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $rc
