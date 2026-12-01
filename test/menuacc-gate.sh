#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Menus for screen readers (patches/sg/9364), under Xvfb: test/menuacc-target.c
# has a menu bar; test/accprobe.c listens from another process, as Narrator.
#
#  - F10 and Down open File: "popup start" (EVENT_SYSTEM_MENUPOPUPSTART) and
#    the first item focused (EVENT_OBJECT_FOCUS on the popup's item):
#    "Open..., menu item", its accelerator "Ctrl+O" as the keyboard shortcut
#  - Down: "Save", unavailable (grayed); Down: "Word wrap", checked; Down: the
#    submenu "Recent" with a popup (the separator skipped)
#  - Escape twice: "popup end"
#
#   WINE=/opt/wine-sg/bin/wine test/menuacc-gate.sh
#   WINESERVER=... when not beside $WINE (a build tree: obj/server/wineserver)
# Mutants: SG_MUTANT_MENU_NO_EVENTS (win32u/menu.c), SG_MUTANT_NO_MENU_PROXY
# (oleacc/client.c, user32/menu.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
DPY="${MENUACC_DPY:-164}"
RC=0; XP=""
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }

for need in Xvfb xdotool "$MINGW"; do command -v "$need" >/dev/null || { echo "SKIP: $need missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }

T=$(mktemp -d /var/tmp/sg-menuacc.XXXXXX); chmod 755 "$T"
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
"$MINGW" -O2 -municode -mwindows -o "$T/target.exe" "$HERE/menuacc-target.c" -luser32 -lgdi32 || { fail "target did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
DISPLAY= timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
C="$WINEPREFIX/drive_c"
cp "$T/probe.exe" "$T/target.exe" "$C/"

Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
export DISPLAY=":$DPY"
P() { "$WINE" 'C:\probe.exe' "$@" 2>/dev/null | tr -d '\r'; }
"$WINE" 'C:\target.exe' >/dev/null 2>&1 &
i=0; while [ -z "$(xdotool search --name 'Menu Target' 2>/dev/null)" ] && [ $i -lt 60 ]; do w 0.5; i=$((i + 1)); done
w 1
"$WINE" 'C:\probe.exe' focus 40 'C:\focus.txt' >/dev/null 2>&1 &
FOC="$C/focus.txt"
i=0; while ! grep -q ready "$FOC" 2>/dev/null && [ $i -lt 20 ]; do w 0.5; i=$((i + 1)); done
WIN=$(xdotool search --name 'Menu Target' | head -1)
xdotool windowactivate "$WIN" 2>/dev/null; xdotool mousemove 300 250 click 1; w 1
xdotool key F10; w 1; xdotool key Down; w 1.5
grep -q '^popup start' "$FOC" && pass "File opens: EVENT_SYSTEM_MENUPOPUPSTART" || fail "no popup start: $(tr '\n' ';' < "$FOC")"
line=$(grep '^Open...|menu item|' "$FOC" | head -1)
[ -n "$line" ] && pass "the first item focused: \"Open..., menu item\"" || fail "no focus on Open...: $(tr '\n' ';' < "$FOC")"
echo "$line" | grep -q '|Ctrl+O$' && pass "... its keyboard shortcut Ctrl+O" || fail "shortcut: $line"
xdotool key Down; w 1
line=$(tail -n 1 "$FOC")
echo "$line" | grep -q '^Save|menu item|' && [ $(( 0x$(echo "$line" | cut -d'|' -f3) & 1 )) -ne 0 ] \
    && pass "Down: \"Save\", unavailable" || fail "Save: $line"
xdotool key Down; w 1
line=$(tail -n 1 "$FOC")
echo "$line" | grep -q '^Word wrap|menu item|' && [ $(( 0x$(echo "$line" | cut -d'|' -f3) & 0x10 )) -ne 0 ] \
    && pass "Down: \"Word wrap\", checked" || fail "Word wrap: $line"
xdotool key Down; w 1
line=$(tail -n 1 "$FOC")
echo "$line" | grep -q '^Recent|menu item|' && [ $(( 0x$(echo "$line" | cut -d'|' -f3) & 0x40000000 )) -ne 0 ] \
    && pass "Down: \"Recent\", with a popup (the separator skipped)" || fail "Recent: $line"
xdotool key Escape; w 0.5; xdotool key Escape; w 1.5
grep -q '^popup end' "$FOC" && pass "Escape: EVENT_SYSTEM_MENUPOPUPEND" || fail "no popup end: $(tail -n 3 "$FOC" | tr '\n' ';')"

[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
