#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# File Explorer's command bar from the keyboard and for screen readers
# (patches/sg/9363), in a shell session under Xvfb. test/accprobe.c
# reads it through MSAA from another process, as UI Automation's bridge does.
#
#  - the command bar is a tool bar named "Command bar"; its commands are push
#    buttons ("Cut", "Delete"...) and menu buttons ("New", "View", "Sort"),
#    the disabled ones unavailable
#  - Tab from the folder reaches it: "New, menu button" (EVENT_OBJECT_FOCUS on
#    the command); Right moves to the next command the keyboard can use;
#    Enter on View opens its menu; Tab goes on to the search box, named
#    "Search", then the navigation pane
#  - the address box is named "Address" (Ctrl+L)
#
#   WINE=/opt/wine-sg/bin/wine test/cmdbaracc-gate.sh
#   WINESERVER=... when not beside $WINE (a build tree: obj/server/wineserver)
# Mutants: SG_MUTANT_CMDBAR_NO_ACC, SG_MUTANT_CMDBAR_NO_FOCUS_EVENT, SG_MUTANT_CMDBAR_NOT_IN_TAB
# (programs/explorer/fileexplorer.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
DPY="${CMDBARACC_DPY:-163}"
RC=0; XP=""
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }

for need in Xvfb xdotool "$MINGW"; do command -v "$need" >/dev/null || { echo "SKIP: $need missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }

T=$(mktemp -d /var/tmp/sg-cmdbaracc.XXXXXX); chmod 755 "$T"
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
cleanup() {
    "$WINESERVER" -k 2>/dev/null
    sg_kill_prefix "$WINEPREFIX" 2>/dev/null
    [ -n "$XP" ] && kill "$XP" 2>/dev/null
    rm -f "/tmp/.X${DPY}-lock"; rm -rf "$T"
}
trap cleanup EXIT INT TERM
w() { python3 -c "import time; time.sleep($1)"; }

"$MINGW" -O2 -municode -o "$T/probe.exe" "$HERE/accprobe.c" -lole32 -loleaut32 -luuid -loleacc -luser32 \
    || { fail "probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
DISPLAY= timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
C="$WINEPREFIX/drive_c"
cp "$T/probe.exe" "$C/"
mkdir -p "$C/folder"; echo a > "$C/folder/one.txt"; echo b > "$C/folder/two.txt"
reg() { "$WINE" reg add "$@" /f >/dev/null 2>&1; }
reg 'HKCU\Software\Wine\Explorer' /v Desktop /d shell
reg 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1280x800
"$WINESERVER" -w

Xvfb ":$DPY" -screen 0 1280x800x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
export DISPLAY=":$DPY"
P() { "$WINE" 'C:\probe.exe' "$@" 2>/dev/null | tr -d '\r'; }
"$WINE" explorer /desktop=shell,1280x800 > "$T/desktop.out" 2>&1 &
w 5
"$WINE" explorer 'C:\folder' > "$T/fe.out" 2>&1 &
i=0; while [ "$(P rect SGExplorerCommandBar)" = none ] && [ $i -lt 120 ]; do w 0.5; i=$((i + 1)); done
w 2

P tree SGExplorerCommandBar > "$T/tree.txt"
grep -q '^0|Command bar|tool bar|' "$T/tree.txt" && pass "the command bar is a tool bar named \"Command bar\"" || fail "bar: $(head -1 "$T/tree.txt")"
grep -q '|New|menu button|' "$T/tree.txt" && pass "... New is a menu button" || fail "New: $(grep New "$T/tree.txt")"
grep -q '|Cut|push button|' "$T/tree.txt" && pass "... Cut a push button" || fail "Cut: $(grep Cut "$T/tree.txt")"
cut=$(grep '|Cut|push button|' "$T/tree.txt" | cut -d'|' -f4)
[ -n "$cut" ] && [ $(( 0x$cut & 1 )) -ne 0 ] && pass "... unavailable with nothing selected" || fail "Cut state: $cut"
grep -q '|View|menu button|' "$T/tree.txt" && pass "... View a menu button" || fail "View: $(grep View "$T/tree.txt")"

"$WINE" 'C:\probe.exe' focus 40 'C:\focus.txt' >/dev/null 2>&1 &
FOC="$C/focus.txt"
i=0; while ! grep -q ready "$FOC" 2>/dev/null && [ $i -lt 20 ]; do w 0.5; i=$((i + 1)); done
# into the folder's list, then Tab: the command bar (after the folder, round to the start)
set -- $(P rect SysListView32)
xdotool mousemove $(( $3 - 40 )) $(( $4 - 40 )) click 1; w 1
xdotool key Tab; w 1.5
grep -q '^New|menu button' "$FOC" && pass "Tab from the folder reaches the command bar: \"New, menu button\"" \
    || fail "no focus on the command bar: $(tr '\n' ';' < "$FOC")"
xdotool key Right; w 1
tail -n 1 "$FOC" | grep -q '|push button\|menu button' && ! tail -n 1 "$FOC" | grep -q '^New|' \
    && pass "Right: the next command ($(tail -n 1 "$FOC"))" || fail "Right: $(tail -n 2 "$FOC" | tr '\n' ';')"
i=0; while ! tail -n 1 "$FOC" | grep -q '^View|' && [ $i -lt 12 ]; do xdotool key Right; w 0.6; i=$((i + 1)); done
xdotool key Return; w 1.5
if [ -n "$(xdotool search --class '#32768' 2>/dev/null)" ] || P rect '#32768' | grep -qv none; then pass "Enter on View opens its menu"
else fail "no menu after Enter on View"; fi
xdotool key Escape; w 1
xdotool key Tab; w 1
tail -n 1 "$FOC" | grep -q '^Search|' && pass "Tab: the search box, named \"Search\"" || fail "after the bar: $(tail -n 2 "$FOC" | tr '\n' ';')"
xdotool key ctrl+l; w 1
grep -q '^Address|' "$FOC" && pass "Ctrl+L: the address box, named \"Address\"" || fail "address: $(tail -n 2 "$FOC" | tr '\n' ';')"

[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
