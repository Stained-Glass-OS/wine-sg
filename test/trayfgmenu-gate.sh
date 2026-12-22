#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A right-click on a program's notification-area icon lets that program take
# the foreground for its menu, and the menu is not covered by the taskbar
# (patches/sg/explorer/8980), as on Windows.
#
# Discord's icon (Electron) showed no menu on a right-click (GitHub #27),
# while ShareX's (.NET NotifyIcon) did. Electron's tray answers the icon's
# WM_RBUTTONDOWN by calling SetForegroundWindow on its hidden host window and
# shows nothing when that fails; .NET ignores the failure. The click went to
# explorer, so the foreground lock (9930) refused the program: Windows'
# taskbar lets the icon's program take the foreground when it passes it the
# person's click (AllowSetForegroundWindow). Then the menu (Chromium's own,
# a topmost popup) came up under the bar where they overlap: the bar went
# back on top for the foreground change.
#
# trayfgmenu-probe is that tray, started from outside the shell (as Start's
# programs are), Notepad in front; xdotool clicks as the person:
#   - the program's own SetForegroundWindow, with no click on its icon, fails
#     (the lock stays)
#   - version 0 (WM_RBUTTONDOWN) and version 4 (WM_CONTEXTMENU): a right-click
#     on the icon -- its SetForegroundWindow succeeds and its menu opens; a
#     click elsewhere closes it; the next right-click opens it again and a
#     click on Quit chooses Quit
#   - "views" (a topmost popup of its own for the menu, as Chromium's): it is
#     on the screen over the bar where they overlap
# Mutants: SG_MUTANT_TRAY_NO_FG_GRANT, SG_MUTANT_TRAY_MENU_UNDER_BAR (explorer).
#
#   WINE=/opt/wine-sg/bin/wine test/trayfgmenu-gate.sh   (WINESERVER=... for a build tree)
set -u
unset DISPLAY XAUTHORITY
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
for t in xdotool import python3 "$MINGW"; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done

T=$(mktemp -d /var/tmp/sg-trayfgmenu.XXXXXX)
export WINEPREFIX="$T/pfx" WINEDEBUG=-all WINEDLLOVERRIDES="winemenubuilder.exe=d;mscoree,mshtml=" WINESERVER
PIDS=
cleanup() {
    "$WINESERVER" -k 2>/dev/null
    for p in $PIDS; do kill "$p" 2>/dev/null; done
    sg_kill_prefix "$WINEPREFIX"
    [ -n "${KEEP:-}" ] || rm -rf "$T"
}
trap cleanup EXIT INT TERM
"$MINGW" -O2 -o "$T/trayfgmenu-probe.exe" "$HERE/trayfgmenu-probe.c" -lshell32 -luser32 -lgdi32 \
    || { fail "probe did not build"; exit 1; }
sg_gate_display || exit $?
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; timeout -s KILL 120 "$WINESERVER" -w
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1280x1024 /f >/dev/null 2>&1
timeout -s KILL 120 "$WINESERVER" -w
C="$WINEPREFIX/drive_c"
cp "$T/trayfgmenu-probe.exe" "$C/"
cd "$C" || exit 1
"$WINE" explorer /desktop=shell,1280x1024 > "$T/explorer.out" 2>&1 & PIDS="$PIDS $!"
i=0; while ! grep -q 'desktop message loop starting' "$T/explorer.out" 2>/dev/null && [ $i -lt 60 ]; do sleep 0.5; i=$((i + 1)); done
sleep 3
Q() { timeout -s KILL 60 "$WINE" trayfgmenu-probe.exe query 2>/dev/null | tr -d '\r'; }
L() { tr -d '\r' < "$C/trayfg.log" 2>/dev/null | tr '\n' ' '; }

# the person works in Notepad: it is the foreground window
"$WINE" notepad >/dev/null 2>&1 & PIDS="$PIDS $!"
i=0; while ! Q | grep -q 'fg=Notepad' && [ $i -lt 30 ]; do sleep 1; i=$((i + 1)); done
np() { xdotool mousemove 300 200 click 1; sleep 1; }
np; q=$(Q)
case "$q" in *"fg=Notepad"*) ;; *) fail "Notepad is not in front: $q" ;; esac

# the tray program runs from outside the shell (not explorer's child), as Start's programs do;
# sets x y, the middle of its icon
icon() {
    rm -f "$C/trayfg.log" "$C/trayfg.rect"
    timeout -s KILL 150 "$WINE" trayfgmenu-probe.exe icon $1 'C:\' >/dev/null 2>&1 & PP=$!; PIDS="$PIDS $PP"
    i=0; while [ ! -s "$C/trayfg.rect" ] && [ $i -lt 60 ]; do sleep 0.5; i=$((i + 1)); done
    set -- $(tr -d '\r' < "$C/trayfg.rect" 2>/dev/null)
    if [ $# != 4 ] || [ "$3" -le "$1" ]; then x=; return 1; fi
    x=$(( ($1 + $3) / 2 )); y=$(( ($2 + $4) / 2 ))
}
rclick() { np; : > "$C/trayfg.log"; xdotool mousemove $x $y; sleep 0.5; xdotool click 3; sleep 2; }

for v in v0 v4; do
    icon $v || { fail "$v: the icon has no place in the tray: log $(L)"; continue; }
    # the lock holds: the program's own SetForegroundWindow without the person's click on its icon fails
    np; : > "$C/trayfg.log"; "$WINE" trayfgmenu-probe.exe poke >/dev/null 2>&1; sleep 1.5
    case "$(L)" in *"setfg 1"*|"") fail "$v: the program's own callback, Notepad in front: $(L) (want setfg 0: the lock)" ;;
        *"setfg 0"*) pass "$v: without a click on its icon the program cannot take the foreground ($(L))" ;;
        *) fail "$v: the poke: $(L)" ;; esac
    rclick; q=$(Q)
    case "$(L)" in *"setfg 1"*"menu open"*) pass "$v: a right-click on the icon lets its program take the foreground and its menu opens ($(L)| $q)" ;;
        *) fail "$v: right-click on the icon at $x,$y, Notepad in front: $(L)| $q (want setfg 1, menu open)" ;; esac
    case "$q" in "menu=shown"*) ;; *) fail "$v: no menu on the screen after the right-click: $q" ;; esac
    xdotool mousemove 600 400 click 1; sleep 1.5
    case "$(L)" in *"menu done 0"*) pass "$v: a click elsewhere closes the menu" ;; *) fail "$v: a click away from the menu: $(L)" ;; esac
    # again: the grant is for each click
    rclick; q=$(Q)
    case "$(L)" in *"setfg 1"*"menu open"*) pass "$v: a second right-click opens it again" ;; *) fail "$v: second right-click: $(L)" ;; esac
    # Quit: the last item, 8 pixels above the menu's bottom
    r=$(echo "$q" | sed -n 's/.*rect=\([-0-9,]*\).*/\1/p' | tr ',' ' ')
    set -- $r
    if [ $# = 4 ] && [ "$4" -gt "$2" ]; then
        xdotool mousemove $(( ($1 + $3) / 2 )) $(( $4 - 8 )) click 1; sleep 1.5
        case "$(L)" in *"menu done 2"*) pass "$v: a click on Quit chooses it" ;; *) fail "$v: a click on Quit: $(L)" ;; esac
    else fail "$v: no menu rect: $q"
    fi
    kill $PP 2>/dev/null; wait $PP 2>/dev/null
done

# a menu of the program's own (Chromium's, Discord's): a topmost popup at the pointer, reaching over the bar
if icon views; then
    rclick; sleep 1; q=$(Q)
    # three points of the bar under the menu, beside the icon
    import -window root "$T/shot.png" 2>/dev/null
    c=$(python3 -c "
from PIL import Image; import sys
im = Image.open(sys.argv[1]).convert('RGB'); x, y = int(sys.argv[2]), int(sys.argv[3])
print(' '.join('%d,%d,%d' % im.getpixel(p) for p in ((x - 50, y + 12), (x + 50, y + 12), (x - 50, y + 6))))" "$T/shot.png" $x $y)
    green=1; for p in $c; do case "$p" in 0,255,0) ;; *) green=0 ;; esac; done
    case "$(L)" in *"setfg 1"*"popup shown 1"*)
        if [ $green = 1 ]; then pass "views: the program's own menu is over the bar where they overlap ($c; $q)"
        else fail "views: where the menu and the bar overlap the screen shows $c (want the menu's green 0,255,0): the bar covers it ($q)"; fi ;;
        *) fail "views: right-click: $(L) (want setfg 1, popup shown 1)" ;; esac
    [ -n "${SHOTS:-}" ] && cp "$T/shot.png" "$SHOTS/views.png"
    kill $PP 2>/dev/null; wait $PP 2>/dev/null
else fail "views: the icon has no place in the tray: log $(L)"
fi

[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
