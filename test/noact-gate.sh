#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A click on a button in a window that will not be activated (MA_NOACTIVATE: the taskbar, on-screen keyboards) leaves
# the window in front where it is, with the keys typed (8994, ledger i1865); Wine 12's SetFocus brought the other to the
# front, and Start closed while its button was held. An ordinary window clicked comes to the front.
#   WINE=/opt/wine-sg/bin/wine test/noact-gate.sh      Mutant: SG_MUTANT_NOACTIVATE_FOCUS (win32u/input.c)
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: no mingw"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-noact.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
XP=
trap '"$WINESERVER" -k 2>/dev/null; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -rf "$T"' EXIT INT TERM
RC=0
for t in Xvfb xwininfo xdotool; do command -v $t >/dev/null || { echo "SKIP: no $t"; exit 77; }; done
mkdir -p "$WINEPREFIX"; timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
x86_64-w64-mingw32-gcc -O2 -w -o "$T/p.exe" "$HERE/noact-probe.c" || { echo "FAIL  probe did not build"; exit 1; }
Xvfb -displayfd 3 -screen 0 1024x768x24 -nolisten tcp 3>"$T/display" >/dev/null 2>&1 & XP=$!
i=0; while [ ! -s "$T/display" ] && [ $i -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
export DISPLAY=":$(cat "$T/display")"
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1; "$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x768 /f >/dev/null 2>&1; "$WINESERVER" -w
"$WINE" explorer /desktop=shell,1024x768 >/dev/null 2>&1 &
i=0; while ! xwininfo -root -tree | grep -q "Wine Desktop" && [ $i -lt 100 ]; do sleep 0.5; i=$((i + 1)); done; sleep 4
start() { "$WINE" "$T/p.exe" "$1" > "$T/$1" 2>/dev/null & i=0; while ! grep -q up "$T/$1" && [ $i -lt 240 ]; do sleep 0.5; i=$((i + 1)); done; sleep 1; }
start bar; start plain; start edit
ok() { if [ "$2" = "$3" ]; then echo "PASS  $1"; else echo "FAIL  $1: '$2', want '$3'"; RC=1; fi; }
last() { tr -d '\r' < "$T/$1" | grep "^$2" | tail -1; }
xdotool type --delay 80 abc; sleep 1; ok "typed in the window in front" "$(last edit text)" "text=abc"
for n in 1 2 3; do
    xdotool mousemove 60 330; sleep 0.3; xdotool mousedown 1; sleep 0.8; xdotool mouseup 1; sleep 0.7
    ok "click $n on the bar's button, held: the window typed in stays in front" "$(last bar held)" "held fg=TYPE"
    ok "click $n: the button works" "$(tr -d '\r' < "$T/bar" | grep -c '^clicked')" "$n"
    xdotool type --delay 80 "$n"; sleep 1
done
ok "what was typed in between" "$(last edit text)" "text=abc123"
xdotool mousemove 60 450; sleep 0.3; xdotool mousedown 1; sleep 0.8; xdotool mouseup 1; sleep 0.7
ok "an ordinary window clicked comes to the front" "$(last plain held)" "held fg=PLAIN"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
