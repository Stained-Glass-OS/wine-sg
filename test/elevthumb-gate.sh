#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# An elevated program's window has its program's icon in its taskbar thumbnail (ledger i1464).
# There is no picture of a window on an elevated program's own display, and its tile was an empty
# dark box: its icon was left out with the WM_GETICON message it must not be sent. The elevated
# program (elevmin-probe.c, a window on WinSta0\sg-elevated-3) has a magenta icon; the pointer
# rests on its taskbar button and the thumbnail above the bar must show magenta.
#
#   WINE=/opt/wine-sg/bin/wine test/elevthumb-gate.sh
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
WINDRES="${WINDRES:-x86_64-w64-mingw32-windres}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
command -v "$MINGW" >/dev/null && command -v "$WINDRES" >/dev/null && command -v cc >/dev/null || { echo "SKIP: needs mingw, windres and cc"; exit 77; }
command -v xvfb-run >/dev/null && command -v xdotool >/dev/null && command -v import >/dev/null || { echo "SKIP: needs xvfb-run, xdotool, ImageMagick"; exit 77; }
python3 -c 'import PIL' 2>/dev/null || { echo "SKIP: needs python3 PIL"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }

T=$(mktemp -d /var/tmp/sg-elevthumb.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "${KEEP:-}" ] || rm -rf "$T"' EXIT INT TERM
cc -O2 -o "$T/fake-lockctl" "$HERE/fake-lockctl.c" || { fail "stand-in did not build"; exit 1; }
python3 - "$T/app.ico" <<'PY'
import sys
from PIL import Image
Image.new("RGBA", (32, 32), (255, 0, 255, 255)).save(sys.argv[1], sizes=[(16, 16), (32, 32), (48, 48)])
PY
printf '1 ICON "%s"\n' "$T/app.ico" > "$T/app.rc"
"$WINDRES" "$T/app.rc" -O coff -o "$T/app.res.o" || { fail "icon resource did not build"; exit 1; }
"$MINGW" -municode -O2 -o "$T/elevmin-probe.exe" "$HERE/elevmin-probe.c" "$T/app.res.o" -luser32 || { fail "elevated probe did not build"; exit 1; }
"$MINGW" -municode -O2 -o "$T/taskbar-probe.exe" "$HERE/taskbar-probe.c" -lshell32 -lgdi32 -luser32 || { fail "probe did not build"; exit 1; }
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/taskbar-probe.exe" "$T/elevmin-probe.exe" "$WINEPREFIX/drive_c/"
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x700 /f >/dev/null 2>&1
"$WINESERVER" -w
printf 'END\n' > "$T/list"

cat > "$T/session.sh" <<EOF
#!/bin/sh
cd "$WINEPREFIX/drive_c"
mkdir -p "$T/run"
export SG_LOCK_CONTROL=/nonexistent SG_LOCKCTL="$T/fake-lockctl" SG_FAKE_DIR="$T" XDG_RUNTIME_DIR="$T/run"
mid() { echo "\$1" | awk -F, '{ printf "%d %d", (\$1 + \$3) / 2, (\$2 + \$4) / 2 }'; }
"$WINE" explorer /desktop=shell,1024x700 > "$T/explorer.out" 2>&1 &
i=0; while ! grep -q 'desktop message loop starting' "$T/explorer.out" 2>/dev/null && [ \$i -lt 60 ]; do sleep 0.5; i=\$((i + 1)); done
sleep 4
"$WINE" elevmin-probe.exe > "$T/probe.out" 2>&1 &
i=0; while ! grep -q 'xwin=' "$T/probe.out" 2>/dev/null && [ \$i -lt 60 ]; do sleep 0.5; i=\$((i + 1)); done
X=\$(sed -n 's/^xwin=//p' "$T/probe.out" | tr -d '\r')
printf '3 %s 100 100 300 200 shown - Elevated Probe\n' "\$X" > "$T/windows"
sleep 3
"$WINE" taskbar-probe.exe state 2>/dev/null | tr -d '\r' > "$T/state"
B=\$(sed -n 's/^button=//p' "$T/state" | head -1)
echo "\$B" > "$T/button"
xdotool mousemove \$(mid "\$B"); sleep 0.3; xdotool mousemove_relative 2 0; sleep 2
import -window root "$T/shot.png"
"$WINESERVER" -k
EOF
chmod +x "$T/session.sh"
timeout -s KILL 300 xvfb-run -a -s '-screen 0 1024x700x24' "$T/session.sh" >/dev/null 2>&1
B=$(cat "$T/button" 2>/dev/null)
[ -n "$B" ] || { fail "the elevated window has no taskbar button ($(cat "$T/probe.out" 2>/dev/null))"; exit 1; }
res=$(python3 - "$T/shot.png" "$B" <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB")
l, t, r, b = (int(v) for v in sys.argv[2].split(","))
# above the bar: the thumbnail
n = 0
for y in range(max(0, t - 260), t):
    for x in range(0, im.width):
        p = im.getpixel((x, y))
        if p[0] > 200 and p[1] < 60 and p[2] > 200: n += 1
print(n)
PY
)
echo "      button $B; magenta pixels above the bar: $res"
[ "${res:-0}" -ge 400 ] && pass "the elevated window's thumbnail shows its program's icon ($res magenta pixels)" \
    || fail "the elevated window's thumbnail has no icon ($res magenta pixels above the bar)"
echo
[ "$RC" -eq 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
