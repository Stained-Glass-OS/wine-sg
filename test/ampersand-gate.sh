#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# "&" in a window's title or a file's name is an "&" on the taskbar, on the desktop, in Task View, in Alt+Tab and in menus (8955,
# ledger i1877): it was taken for the mark of a menu's letter ("Alarms & Clock" was "Alarms _Clock").
#   WINE=/opt/wine-sg/bin/wine test/ampersand-gate.sh      (a build without 8955 fails every row)
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: no mingw"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-ampersand.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
XP=
trap '"$WINESERVER" -k 2>/dev/null; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -rf "$T"' EXIT INT TERM
RC=0
for t in Xvfb xwininfo xdotool import python3; do command -v $t >/dev/null || { echo "SKIP: no $t"; exit 77; }; done
mkdir -p "$WINEPREFIX"; timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
x86_64-w64-mingw32-gcc -O2 -w -o "$T/&&&&&&&&.exe" "$HERE/ampersand-probe.c" -lgdi32 || { echo "FAIL  probe did not build"; exit 1; }
Xvfb -displayfd 3 -screen 0 1024x768x24 -nolisten tcp 3>"$T/display" >/dev/null 2>&1 & XP=$!
i=0; while [ ! -s "$T/display" ] && [ $i -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
export DISPLAY=":$(cat "$T/display")"
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1; "$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x768 /f >/dev/null 2>&1; "$WINESERVER" -w
D=$(find "$WINEPREFIX/drive_c/users" -maxdepth 2 -name Desktop | grep -v Public | head -1); : > "$D/&&&&&&&&"
"$WINE" explorer /desktop=shell,1024x768 >/dev/null 2>&1 &
i=0; while ! xwininfo -root -tree | grep -q "Wine Desktop" && [ $i -lt 100 ]; do sleep 0.5; i=$((i + 1)); done; sleep 4
"$WINE" "$T/&&&&&&&&.exe" > "$T/out" 2>/dev/null & i=0; while ! grep -q up "$T/out" && [ $i -lt 240 ]; do sleep 0.5; i=$((i + 1)); done; sleep 2
import -window root "$T/s.png"; [ -n "${SHOT:-}" ] && cp "$T/s.png" "$SHOT"
xdotool keydown alt; sleep 0.3; xdotool key Tab; sleep 1.5; import -window root "$T/alt.png"; xdotool keyup alt; sleep 1
xdotool key super+Tab; sleep 2; import -window root "$T/tv.png"; xdotool key Escape; sleep 1
xdotool mousemove 130 748 click 3; sleep 1.5; import -window root "$T/menu.png"; xdotool key Escape; sleep 0.5
[ -n "${SHOT:-}" ] && for n in alt tv menu; do cp "$T/$n.png" "$SHOT.$n.png"; done
bar=$(tr -d '\r' < "$T/out" | sed -n 's/^bar //p') icon=$(tr -d '\r' < "$T/out" | sed -n 's/^icon //p')
python3 - "$T/s.png" "${bar:-0}" "${icon:-0}" "$T/alt.png" "$T/tv.png" "$T/menu.png" <<'EOF'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB")
def ink(x0, y0, x1, y1):
    # bright letters on a dark or coloured ground
    xs = [x for x in range(x0, x1) for y in range(y0, y1) if min(im.getpixel((x, y))) > 170]
    return max(xs) - min(xs) + 1 if xs else 0
bad = 0
bar, icon = int(sys.argv[2]), int(sys.argv[3])
rows = [("the taskbar button's title", ink(92, 738, 222, 758), bar), ("the desktop icon's name", ink(0, 144, 100, 160), icon)]
im = Image.open(sys.argv[4]).convert("RGB"); rows.append(("the title in Alt+Tab", ink(395, 300, 600, 317), icon))
im = Image.open(sys.argv[5]).convert("RGB"); rows.append(("the title in Task View", ink(262, 262, 700, 280), icon))
im = Image.open(sys.argv[6]).convert("RGB"); xs = [x for x in range(140, 300) for y in range(647, 662) if max(im.getpixel((x, y))) < 100]
rows.append(("the program's name in the button's menu", max(xs) - min(xs) + 1 if xs else 0, icon))
for what, got, want in rows:
    ok = want * 3 // 4 <= got <= want * 5 // 4 and want     # (fonts differ a little; four of them are half)
    bad |= not ok
    print(("PASS  " if ok else "FAIL  ") + f"{what}: eight & are {got} pixels wide, want {want}")
sys.exit(bad)
EOF
RC=$?
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
