#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The Windows key's shortcuts (patches/sg/0071), typed on the X keyboard.
#
# Win+Left/Right snap the active window to half the work area and back,
# Win+Up maximizes, Win+Down restores then minimizes, Win+D shows the
# desktop and puts the windows back, dragging a window to the left/right
# edge snaps it (with a preview), into a corner to a quarter (0451), and to
# the top maximizes it; Win+Up/Down turn a half into a quarter and back (the move/size
# WinEvents, 0073), the Windows key alone opens Start, Win+H voice typing,
# Win+R the Run dialog, Win+E File Explorer, Win+I Settings (0130), Win+X > Terminal (0133),
# its T reaching the menu with the pointer over another program's window (9115; mutant
# SG_MUTANT_KEYS_UNDER_POINTER).
#
#   WINE=/opt/wine-sg/bin/wine test/shellkeys-gate.sh     (ARTIFACTS=DIR keeps logs)
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }

command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
command -v xvfb-run >/dev/null && command -v xdotool >/dev/null || { echo "SKIP: needs xvfb-run and xdotool"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }

T=$(mktemp -d /var/tmp/sg-shellkeys.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=" WINESERVER
cleanup() {
    "$WINESERVER" -k 2>/dev/null
    sg_kill_prefix "$WINEPREFIX"
    [ -n "${ARTIFACTS:-}" ] && mkdir -p "$ARTIFACTS" && cp "$T"/*.out "$ARTIFACTS"/ 2>/dev/null
    rm -rf "$T"
}
trap cleanup EXIT INT TERM

"$MINGW" -O2 -o "$T/vdesk-probe.exe" "$HERE/vdesk-probe.c" -ldwmapi -lgdi32 -lole32 &&
"$MINGW" -O2 -o "$T/fglock-probe.exe" "$HERE/fglock-probe.c" -lgdi32 &&
"$MINGW" -municode -O2 -o "$T/control-probe.exe" "$HERE/control-probe.c" || { fail "probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/vdesk-probe.exe" "$T/control-probe.exe" "$T/fglock-probe.exe" "$WINEPREFIX/drive_c/"
cp "$T/control-probe.exe" "$WINEPREFIX/drive_c/wtprobe.exe"
cp "$T/control-probe.exe" "$WINEPREFIX/drive_c/emojiprobe.exe"
cp "$T/control-probe.exe" "$WINEPREFIX/drive_c/emojisemi.exe"
cp "$T/control-probe.exe" "$WINEPREFIX/drive_c/clipprobe.exe"
# clipboard history (9023): Win+V runs sg-clipboard.exe /toggle
"$WINE" reg add 'HKLM\Software\Microsoft\Windows\CurrentVersion\App Paths\sg-clipboard.exe' /ve /d 'C:\clipprobe.exe' /f >/dev/null 2>&1
# the terminal (0133): a stand-in registered as wt.exe
"$WINE" reg add 'HKLM\Software\Microsoft\Windows\CurrentVersion\App Paths\wt.exe' /ve /d 'C:\wtprobe.exe' /f >/dev/null 2>&1
# voice typing: a stand-in for sg-dictate.exe that records how it was started
"$WINE" reg add 'HKLM\Software\Microsoft\Windows\CurrentVersion\App Paths\sg-dictate.exe' /ve /d 'C:\control-probe.exe' /f >/dev/null 2>&1
# the emoji panel (9412, issue #15): Win+. runs sg-emoji.exe /toggle; Win+; too (re-registered between the two)
"$WINE" reg add 'HKLM\Software\Microsoft\Windows\CurrentVersion\App Paths\sg-emoji.exe' /ve /d 'C:\emojiprobe.exe' /f >/dev/null 2>&1
# Settings (0130): a stand-in registered for the ms-settings: protocol
"$WINE" reg add 'HKLM\Software\Classes\ms-settings' /v 'URL Protocol' /d '' /f >/dev/null 2>&1
"$WINE" reg add 'HKLM\Software\Classes\ms-settings\shell\open\command' /ve /d 'C:\control-probe.exe settings "%1"' /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x700 /f >/dev/null 2>&1
"$WINESERVER" -w

cat > "$T/session.sh" <<EOF
#!/bin/sh
cd "$WINEPREFIX/drive_c"
P() { echo "\$*" >> "$T/log.out"; "$WINE" vdesk-probe.exe "\$@" 2>/dev/null | tr -d '\r' >> "$T/log.out"; }
K() { echo "key \$*" >> "$T/log.out"; xdotool key "\$@"; sleep 1.2; }
WINEDEBUG=err+all,trace+explorer "$WINE" explorer /desktop=shell,1024x700 > "$T/explorer.out" 2>&1 &
i=0; while ! grep -q 'desktop message loop starting' "$T/explorer.out" 2>/dev/null && [ \$i -lt 60 ]; do sleep 0.5; i=\$((i + 1)); done
sleep 3
"$WINE" vdesk-probe.exe window Alpha 60 60 >/dev/null 2>&1 &
sleep 2
"$WINE" vdesk-probe.exe window Beta 400 200 >/dev/null 2>&1 &
sleep 3
P workarea; P rect Beta
K super+Left; P rect Beta
K super+Right; P rect Beta
K super+Right; P rect Beta
K super+Up; P rect Beta
K super+Down; P rect Beta
K super+Down; P rect Beta
K super+Right; P rect Beta
K super+Left; P rect Beta
K super+Up; P rect Beta
K super+Down; P rect Beta
K super+Down; P rect Beta
P foreground; xdotool key super+d; sleep 0.3; xdotool key super+d; sleep 1.5
P rect Alpha
K super+d; P rect Alpha; P rect Beta
K super+d; P rect Alpha
# drag Alpha by its title bar to the left edge, then to the top edge
xdotool mousemove 240 75 mousedown 1; sleep 0.3; xdotool mousemove 120 200; sleep 0.3; xdotool mousemove 0 300; sleep 1
P find SgSnapPreview; xdotool mouseup 1; sleep 1.2; P rect Alpha
P rect Alpha
# and from there into the bottom-left corner: a quarter
xdotool mousemove 200 "\$(( \$(sed -n 's/^rect=[0-9-]*,\([0-9-]*\),.*/\1/p' "$T/log.out" | tail -1) + 12 ))" mousedown 1; sleep 0.3
xdotool mousemove 150 400; sleep 0.3; xdotool mousemove 0 650; sleep 1; xdotool mouseup 1; sleep 1.5; P rect Alpha
xdotool mousemove 200 "\$(( \$(sed -n 's/^rect=[0-9-]*,\([0-9-]*\),.*/\1/p' "$T/log.out" | tail -1) + 12 ))" mousedown 1; sleep 0.3
xdotool mousemove 400 150; sleep 0.3; xdotool mousemove 500 0; sleep 1; xdotool mouseup 1; sleep 1.5; P rect Alpha
# maximized from the top edge, its caption was above the screen: a double-click
# restores it with the caption on the screen (0750); maximized again, a click on
# the caption leaves it, a drag down restores it under the pointer
xdotool mousemove 300 8; sleep 0.3; xdotool click --repeat 2 --delay 90 1; sleep 1.5; P rect Alpha
xdotool mousemove "\$(( (\$(sed -n 's/^rect=\([0-9-]*\),.*/\1/p' "$T/log.out" | tail -1) + \$(sed -n 's/^rect=[0-9-]*,[0-9-]*,\([0-9-]*\),.*/\1/p' "$T/log.out" | tail -1)) / 2 ))" \
    "\$(( \$(sed -n 's/^rect=[0-9-]*,\([0-9-]*\),.*/\1/p' "$T/log.out" | tail -1) + 12 ))"; sleep 0.3
xdotool click --repeat 2 --delay 90 1; sleep 1.5; P rect Alpha
xdotool mousemove 300 8; sleep 0.3; xdotool click 1; sleep 1.5; P rect Alpha
xdotool mousemove 300 8 mousedown 1; sleep 0.3; xdotool mousemove 305 60; sleep 0.3; xdotool mousemove 520 300; sleep 0.8; xdotool mouseup 1; sleep 1.5; P rect Alpha
# a snapped window dragged away by its caption gets back its size from
# before the snap, under the pointer (0983)
"$WINE" vdesk-probe.exe window Gamma 520 160 >/dev/null 2>&1 &
sleep 3
# started from outside after the person's input, it opens behind (wine-sg 9930's foreground lock): a
# person clicks its taskbar button first
set -- \$("$WINE" fglock-probe.exe button Gamma 2>/dev/null | tr -d '\r')
[ \$# = 4 ] && xdotool mousemove \$(( \$1 + \$3 / 2 )) \$(( \$2 + \$4 / 2 )) click 1; sleep 1
P rect Gamma
K super+Left; P rect Gamma
xdotool mousemove 200 12 mousedown 1; sleep 0.3; xdotool mousemove 210 30; sleep 0.3; xdotool mousemove 600 300; sleep 0.8; xdotool mouseup 1; sleep 1.5; P rect Gamma
K super+Right; P rect Gamma
K super; P find '#32768'
K Escape
K super+r; P find '#32770' Run
K Escape
K super+e
# File Explorer takes a moment to come up: up to 10 s
i=0; while [ \$i -lt 20 ] && ! "$WINE" vdesk-probe.exe find ExplorerWClass 2>/dev/null | grep -q found=1; do sleep 0.5; i=\$((i + 1)); done
P find ExplorerWClass
K super+h; sleep 1
K super+period; sleep 1
"$WINE" reg add 'HKLM\Software\Microsoft\Windows\CurrentVersion\App Paths\sg-emoji.exe' /ve /d 'C:\emojisemi.exe' /f >/dev/null 2>&1
K super+semicolon; sleep 1
K super+v; sleep 1
K super+i; sleep 1
# the person's pointer rests over File Explorer: the menu's key still goes to the menu, the
# foreground's, not to the window under the pointer (wine-sg 9115)
xdotool mousemove 600 300; sleep 0.5
K super+x; K t; sleep 1
EOF
chmod +x "$T/session.sh"
timeout -s KILL 240 xvfb-run -a -s '-screen 0 1024x700x24' "$T/session.sh"
sed 's/^/      /' "$T/log.out"

after() { awk -v c="$1" -v n="${2:-1}" '$0 == c { k++; if (k == n) { getline; print; exit } }' "$T/log.out"; }
work=$(after workarea | sed 's/work=//'); IFS=, read -r wl wt wr wb <<W
$work
W
mid=$(( (wl + wr) / 2 ))
[ "$work" = "0,0,1024,660" ] && pass "the work area stops at the 40 px taskbar (SPI_SETWORKAREA reaches every program)" || fail "work area $work, not 0,0,1024,660"
orig=$(after 'rect Beta' 1)
[ "$(after 'rect Beta' 2)" = "rect=$wl,$wt,$mid,$wb zoomed=0 iconic=0" ] && pass "Win+Left snaps the window to the left half" || fail "Win+Left: $(after 'rect Beta' 2) (work $work)"
[ "$(after 'rect Beta' 3)" = "$orig" ] && pass "Win+Right from the left brings it back where it was" || fail "Win+Right back: $(after 'rect Beta' 3), was $orig"
[ "$(after 'rect Beta' 4)" = "rect=$mid,$wt,$wr,$wb zoomed=0 iconic=0" ] && pass "Win+Right snaps it to the right half" || fail "Win+Right: $(after 'rect Beta' 4)"
midy=$(( (wt + wb) / 2 ))
[ "$(after 'rect Beta' 5)" = "rect=$mid,$wt,$wr,$midy zoomed=0 iconic=0" ] && pass "Win+Up on a half: its top quarter" || fail "Win+Up from the right half: $(after 'rect Beta' 5)"
[ "$(after 'rect Beta' 6)" = "rect=$mid,$wt,$wr,$wb zoomed=0 iconic=0" ] && pass "Win+Down on a top quarter: back to the half" || fail "Win+Down from the top quarter: $(after 'rect Beta' 6)"
[ "$(after 'rect Beta' 7)" = "rect=$mid,$midy,$wr,$wb zoomed=0 iconic=0" ] && pass "Win+Down on a half: its bottom quarter" || fail "Win+Down from the right half: $(after 'rect Beta' 7)"
[ "$(after 'rect Beta' 9)" = "$orig" ] && pass "Win+Left from the right side brings it back where it was" || fail "Win+Left back: $(after 'rect Beta' 9), was $orig"
case "$(after 'rect Beta' 10)" in *",$(( wb + 4 )) zoomed=1 iconic=0") pass "Win+Up maximizes, above the taskbar" ;; *) fail "Win+Up: $(after 'rect Beta' 10)" ;; esac
case "$(after 'rect Beta' 11)" in *"zoomed=0 iconic=0") pass "Win+Down restores a maximized window" ;; *) fail "Win+Down from maximized: $(after 'rect Beta' 11)" ;; esac
case "$(after 'rect Beta' 12)" in *"iconic=1") pass "Win+Down again minimizes it" ;; *) fail "Win+Down minimize: $(after 'rect Beta' 12)" ;; esac
case "$(after 'rect Alpha' 2)" in *"iconic=1") pass "Win+D minimizes the windows to show the desktop" ;; *) fail "Win+D: $(after 'rect Alpha' 2)" ;; esac
case "$(after 'rect Alpha' 3)" in *"iconic=0") pass "and Win+D again puts them back" ;; *) fail "Win+D back: $(after 'rect Alpha' 3)" ;; esac
[ "$(after 'find SgSnapPreview')" = "found=1" ] && pass "dragging a window to the screen's edge shows where it will snap" || fail "no snap preview: $(after 'find SgSnapPreview')"
[ "$(after 'rect Alpha' 4)" = "rect=$wl,$wt,$mid,$wb zoomed=0 iconic=0" ] && pass "and letting go snaps it to that half" || fail "drag snap: $(after 'rect Alpha' 4)"
[ "$(after 'rect Alpha' 6)" = "rect=$wl,$midy,$mid,$wb zoomed=0 iconic=0" ] && pass "dragging it into the bottom-left corner snaps it to that quarter" || fail "drag to a corner: $(after 'rect Alpha' 6)"
case "$(after 'rect Alpha' 7)" in *"zoomed=1 iconic=0") pass "dragging it to the top edge maximizes it" ;; *) fail "drag to top: $(after 'rect Alpha' 7)" ;; esac
IFS=', ' read -r al at ar ab _ <<R
$(after 'rect Alpha' 8 | sed 's/^rect=//; s/ zoomed=.*//')
R
case "$(after 'rect Alpha' 8)" in *"zoomed=0 iconic=0") [ "${at:--1}" -ge "$wt" ] && pass "double-clicked, it comes back with its caption on the screen" || fail "restored above the screen: $(after 'rect Alpha' 8)" ;; *) fail "double-click restore: $(after 'rect Alpha' 8)" ;; esac
case "$(after 'rect Alpha' 10)" in *"zoomed=1 iconic=0") pass "a click on a maximized window's caption leaves it maximized" ;; *) fail "click on the caption: $(after 'rect Alpha' 10) (double-clicked again: $(after 'rect Alpha' 9))" ;; esac
IFS=', ' read -r al at ar ab _ <<R
$(after 'rect Alpha' 11 | sed 's/^rect=//; s/ zoomed=.*//')
R
case "$(after 'rect Alpha' 11)" in
*"zoomed=0 iconic=0") [ "${al:-9999}" -lt 520 ] && [ "${ar:-0}" -gt 520 ] && [ "${at:-9999}" -lt 300 ] && [ "$((at + 40))" -gt 300 ] &&
    pass "dragging a maximized window down restores it, under the pointer by its caption" || fail "restored, but not under the pointer: $(after 'rect Alpha' 11)" ;;
*) fail "dragging the maximized window down: $(after 'rect Alpha' 11)" ;;
esac
gorig=$(after 'rect Gamma' 1 | sed 's/^rect=//; s/ zoomed=.*//')
IFS=, read -r gl gt gr gb <<R
$gorig
R
gsnap=$(after 'rect Gamma' 2)
IFS=', ' read -r dl dt dr db _ <<R
$(after 'rect Gamma' 3 | sed 's/^rect=//; s/ zoomed=.*//')
R
if [ "$gsnap" != "rect=$wl,$wt,$mid,$wb zoomed=0 iconic=0" ]; then fail "Win+Left on Gamma: $gsnap"
elif [ "$((dr - dl))x$((db - dt))" = "$((gr - gl))x$((gb - gt))" ] && [ "${dl:-9999}" -lt 600 ] && [ "${dr:-0}" -gt 600 ] && [ "${dt:-9999}" -lt 300 ] && [ "$((dt + 40))" -gt 300 ]; then
    pass "a snapped window dragged away by its caption gets back its size from before the snap, under the pointer ($(after 'rect Gamma' 3))"
else fail "dragged off its half: $(after 'rect Gamma' 3), size before the snap $((gr - gl))x$((gb - gt)) (mutant SG_MUTANT_SNAP_DRAG_KEEPS_SIZE keeps the half)"; fi
[ "$(after 'rect Gamma' 4)" = "rect=$mid,$wt,$wr,$wb zoomed=0 iconic=0" ] && pass "...and is no longer snapped: Win+Right snaps it to the right half" \
    || fail "Win+Right after the drag: $(after 'rect Gamma' 4)"
[ "$(after "find #32768")" = "found=1" ] && pass "the Windows key alone opens Start" || fail "Start did not open: $(after "find #32768")"
[ "$(after "find #32770 Run")" = "found=1" ] && pass "Win+R opens Run" || fail "Run: $(after "find #32770 Run")"
[ "$(after 'find ExplorerWClass')" = "found=1" ] && pass "Win+E opens File Explorer" || fail "File Explorer: $(after 'find ExplorerWClass')"

grep -q '/toggle' "$WINEPREFIX/drive_c/standin.log" 2>/dev/null && pass "Win+H starts voice typing (sg-dictate.exe /toggle)" || fail "Win+H: $(cat "$WINEPREFIX/drive_c/standin.log" 2>/dev/null)"

grep -qi 'emojiprobe.* /toggle' "$WINEPREFIX/drive_c/standin.log" 2>/dev/null && pass "Win+. opens the emoji panel (sg-emoji.exe /toggle)" \
    || fail "Win+.: $(grep -i emoji "$WINEPREFIX/drive_c/standin.log" 2>/dev/null)"
grep -qi 'emojisemi.* /toggle' "$WINEPREFIX/drive_c/standin.log" 2>/dev/null && pass "Win+; opens it too" \
    || fail "Win+;: $(grep -i emoji "$WINEPREFIX/drive_c/standin.log" 2>/dev/null)"
grep -qi 'clipprobe.* /toggle' "$WINEPREFIX/drive_c/standin.log" 2>/dev/null && pass "Win+V opens clipboard history (sg-clipboard.exe /toggle)" \
    || fail "Win+V: $(grep -i clip "$WINEPREFIX/drive_c/standin.log" 2>/dev/null)"

grep -q 'settings "\{0,1\}ms-settings:' "$WINEPREFIX/drive_c/standin.log" 2>/dev/null && pass "Win+I opens Settings (ms-settings:)" \
    || fail "Win+I: $(cat "$WINEPREFIX/drive_c/standin.log" 2>/dev/null)"

grep -qi 'wtprobe' "$WINEPREFIX/drive_c/standin.log" 2>/dev/null && pass "Win+X, T opens Terminal (wt.exe)" \
    || fail "Win+X Terminal: $(cat "$WINEPREFIX/drive_c/standin.log" 2>/dev/null)"

[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
