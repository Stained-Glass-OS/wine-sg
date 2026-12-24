#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Vertical snap (GitHub #44), as Windows does it: a window's top border dragged to the top of the
# screen, or its bottom border down to the taskbar, stretches it to the whole height of the work
# area, its width and place kept (explorer's shellkeys.c, on the move/size WinEvents), with the
# outline of where it goes while held there; dragged away by its title bar it gets back its height
# (0983's mark); a side border dragged to the edge does nothing of the kind. A double-click on the
# top or bottom border does the same (win32u defwnd.c).
# Mutants: explorer -DSG_MUTANT_NO_VERTICAL_SNAP, win32u -DSG_MUTANT_NO_VERTICAL_DBLCLK,
# explorer -DSG_MUTANT_DBLCLK_SNAP_MINIMIZES (Win+Down after a double-click minimized the window).
#
#   WINE=/opt/wine-sg/bin/wine test/vsnap-gate.sh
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

T=$(mktemp -d /var/tmp/sg-vsnap.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=" WINESERVER
cleanup() {
    "$WINESERVER" -k 2>/dev/null
    sg_kill_prefix "$WINEPREFIX"
    [ -n "${ARTIFACTS:-}" ] && mkdir -p "$ARTIFACTS" && cp "$T"/*.out "$ARTIFACTS"/ 2>/dev/null
    rm -rf "$T"
}
trap cleanup EXIT INT TERM

"$MINGW" -O2 -o "$T/vdesk-probe.exe" "$HERE/vdesk-probe.c" -ldwmapi -lgdi32 -lole32 || { fail "probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/vdesk-probe.exe" "$WINEPREFIX/drive_c/"
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x700 /f >/dev/null 2>&1
"$WINESERVER" -w

cat > "$T/session.sh" <<EOF
#!/bin/sh
cd "$WINEPREFIX/drive_c"
P() { echo "\$*" >> "$T/log.out"; "$WINE" vdesk-probe.exe "\$@" 2>/dev/null | tr -d '\r' >> "$T/log.out"; }
# rect of NAME as "l t r b"
R() { "$WINE" vdesk-probe.exe rect "\$1" 2>/dev/null | tr -d '\r' | sed 's/^rect=//; s/ zoomed=.*//; s/,/ /g'; }
WINEDEBUG=err+all "$WINE" explorer /desktop=shell,1024x700 > "$T/explorer.out" 2>&1 &
i=0; while ! grep -q 'desktop message loop starting' "$T/explorer.out" 2>/dev/null && [ \$i -lt 60 ]; do sleep 0.5; i=\$((i + 1)); done
sleep 3
P workarea
# 1. the top border, dragged to the top of the screen
"$WINE" vdesk-probe.exe window Top 300 200 >/dev/null 2>&1 &
sleep 3
P rect Top
set -- \$(R Top)
x=\$(( (\$1 + \$3) / 2 ))
xdotool mousemove \$x \$(( \$2 + 2 )) mousedown 1; sleep 0.3; xdotool mousemove \$x 120; sleep 0.3; xdotool mousemove \$x 0; sleep 1
P find SgSnapPreview; xdotool mouseup 1; sleep 1.5; P rect Top
# 2. dragged away by its title bar: its height back
set -- \$(R Top)
xdotool mousemove \$(( (\$1 + \$3) / 2 )) \$(( \$2 + 12 )) mousedown 1; sleep 0.3
xdotool mousemove \$(( (\$1 + \$3) / 2 + 10 )) \$(( \$2 + 40 )); sleep 0.3; xdotool mousemove 500 300; sleep 0.8; xdotool mouseup 1; sleep 1.5
P rect Top
# (each window closed after its part: one started from here opens behind the others -- 9930's foreground lock)
"$WINE" vdesk-probe.exe closewin Top >/dev/null 2>&1; sleep 1
# 3. the bottom border, dragged down onto the taskbar
"$WINE" vdesk-probe.exe window Bottom 100 150 >/dev/null 2>&1 &
sleep 3
P rect Bottom
set -- \$(R Bottom)
x=\$(( (\$1 + \$3) / 2 ))
xdotool mousemove \$x \$(( \$4 - 2 )) mousedown 1; sleep 0.3; xdotool mousemove \$x 560; sleep 0.3; xdotool mousemove \$x 690; sleep 1
xdotool mouseup 1; sleep 1.5; P rect Bottom
"$WINE" vdesk-probe.exe closewin Bottom >/dev/null 2>&1; sleep 1
# 4. a side border dragged to the edge: no snap
"$WINE" vdesk-probe.exe window Side 400 250 >/dev/null 2>&1 &
sleep 3
P rect Side
set -- \$(R Side)
y=\$(( (\$2 + \$4) / 2 ))
xdotool mousemove \$(( \$1 + 2 )) \$y mousedown 1; sleep 0.3; xdotool mousemove 200 \$y; sleep 0.3; xdotool mousemove 0 \$y; sleep 1
xdotool mouseup 1; sleep 1.5; P rect Side
"$WINE" vdesk-probe.exe closewin Side >/dev/null 2>&1; sleep 1
# 5. a double-click on the top border, and on the bottom border
"$WINE" vdesk-probe.exe window Dbl 500 220 >/dev/null 2>&1 &
sleep 3
P rect Dbl
set -- \$(R Dbl)
xdotool mousemove \$(( (\$1 + \$3) / 2 )) \$(( \$2 + 2 )); sleep 0.3; xdotool click --repeat 2 --delay 90 1; sleep 1.5; P rect Dbl
# ... and Win+Down gives back the height and place it had
xdotool key super+Down; sleep 1.5; P rect Dbl
"$WINE" vdesk-probe.exe closewin Dbl >/dev/null 2>&1; sleep 1
"$WINE" vdesk-probe.exe window Dbl2 560 260 >/dev/null 2>&1 &
sleep 3
P rect Dbl2
set -- \$(R Dbl2)
xdotool mousemove \$(( (\$1 + \$3) / 2 )) \$(( \$4 - 2 )); sleep 0.3; xdotool click --repeat 2 --delay 90 1; sleep 1.5; P rect Dbl2
EOF
chmod +x "$T/session.sh"
timeout -s KILL 240 xvfb-run -a -s '-screen 0 1024x700x24' "$T/session.sh"
sed 's/^/      /' "$T/log.out"

after() { awk -v c="$1" -v n="${2:-1}" '$0 == c { k++; if (k == n) { getline; print; exit } }' "$T/log.out"; }
rect() { after "rect $1" "$2" | sed 's/^rect=//; s/ zoomed=.*//'; }
work=$(after workarea | sed 's/work=//'); IFS=, read -r wl wt wr wb <<W
$work
W
[ "$work" = "0,0,1024,660" ] || fail "work area $work, not 0,0,1024,660"
IFS=, read -r l t r b <<W
$(rect Top 1)
W
[ "$(after 'find SgSnapPreview')" = "found=1" ] && pass "the top border held at the top of the screen shows where the window will go" \
    || fail "no outline for the top border at the top: $(after 'find SgSnapPreview')"
[ "$(rect Top 2)" = "$l,$wt,$r,$wb" ] && pass "let go there, the window fills the height of the work area, its width and place kept (GitHub #44)" \
    || fail "the top border dragged to the top: $(rect Top 2), not $l,$wt,$r,$wb (from $l,$t,$r,$b)"
IFS=, read -r l2 t2 r2 b2 <<W
$(rect Top 3)
W
[ "$((r2 - l2))x$((b2 - t2))" = "$((r - l))x$((b - t))" ] && pass "dragged away by its title bar, it gets its height back ($(rect Top 3))" \
    || fail "dragged away: $(rect Top 3), size before $((r - l))x$((b - t))"
IFS=, read -r l t r b <<W
$(rect Bottom 1)
W
[ "$(rect Bottom 2)" = "$l,$wt,$r,$wb" ] && pass "the bottom border dragged down to the taskbar: the whole height too" \
    || fail "the bottom border dragged down: $(rect Bottom 2), not $l,$wt,$r,$wb"
IFS=, read -r l t r b <<W
$(rect Side 1)
W
IFS=, read -r l2 t2 r2 b2 <<W
$(rect Side 2)
W
[ "$t2,$b2" = "$t,$b" ] && [ "$l2" -lt "$l" ] && pass "a side border dragged to the edge only resizes it ($(rect Side 2))" \
    || fail "the side border: $(rect Side 2) (from $l,$t,$r,$b)"
IFS=, read -r l t r b <<W
$(rect Dbl 1)
W
[ "$(rect Dbl 2)" = "$l,$wt,$r,$wb" ] && pass "a double-click on the top border: the whole height, as on Windows" \
    || fail "double-click on the top border: $(rect Dbl 2), not $l,$wt,$r,$wb"
[ "$(rect Dbl 3)" = "$l,$t,$r,$b" ] && pass "Win+Down after it: the height and place from before, not minimized (GitHub #44)" \
    || fail "Win+Down after a double-click: $(rect Dbl 3), not $l,$t,$r,$b"
IFS=, read -r l t r b <<W
$(rect Dbl2 1)
W
[ "$(rect Dbl2 2)" = "$l,$wt,$r,$wb" ] && pass "and on the bottom border" \
    || fail "double-click on the bottom border: $(rect Dbl2 2), not $l,$wt,$r,$wb"
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
