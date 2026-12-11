#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A program's icon on the taskbar is 24x24 at 100%, as on Windows 10 (GitHub #34: it was the 16 px
# small icon, small beside Windows'). A program with a solid magenta icon runs on a shell desktop;
# the magenta on its taskbar button is measured: 24x24 at 100%.
#
#   WINE=/opt/wine-sg/bin/wine test/tbiconsize-gate.sh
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
command -v "$MINGW" >/dev/null && command -v "$WINDRES" >/dev/null || { echo "SKIP: needs $MINGW and $WINDRES"; exit 77; }
command -v xvfb-run >/dev/null && command -v import >/dev/null || { echo "SKIP: needs xvfb-run and ImageMagick"; exit 77; }
python3 -c 'import PIL' 2>/dev/null || { echo "SKIP: needs python3 PIL"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }

T=$(mktemp -d /var/tmp/sg-tbiconsize.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "${KEEP:-}" ] || rm -rf "$T"' EXIT INT TERM
python3 - "$T/app.ico" <<'PY'
import sys
from PIL import Image
Image.new("RGBA", (32, 32), (255, 0, 255, 255)).save(sys.argv[1], sizes=[(16, 16), (32, 32), (48, 48)])
PY
printf '1 ICON "%s"\n' "$T/app.ico" > "$T/app.rc"
"$WINDRES" "$T/app.rc" -O coff -o "$T/app.res.o" || { fail "icon resource did not build"; exit 1; }
"$MINGW" -municode -mwindows -O2 -o "$T/iconapp.exe" "$HERE/tbiconsize-app.c" "$T/app.res.o" -luser32 || { fail "app did not build"; exit 1; }
"$MINGW" -municode -O2 -o "$T/taskbar-probe.exe" "$HERE/taskbar-probe.c" -lshell32 -lgdi32 -luser32 || { fail "probe did not build"; exit 1; }
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/iconapp.exe" "$T/taskbar-probe.exe" "$WINEPREFIX/drive_c/"
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x700 /f >/dev/null 2>&1
"$WINESERVER" -w

# measure DPI: a run at that LogPixels
measure() {
    "$WINE" reg add 'HKCU\Control Panel\Desktop' /v LogPixels /t REG_DWORD /d "$1" /f >/dev/null 2>&1
    "$WINESERVER" -w
    cat > "$T/session.sh" <<EOS
#!/bin/sh
cd "$WINEPREFIX/drive_c"
"$WINE" explorer /desktop=shell,1024x700 > "$T/explorer.out" 2>&1 &
sleep 6
"$WINE" iconapp.exe &
sleep 6
"$WINE" taskbar-probe.exe state 2>/dev/null | tr -d '\r' > "$T/state-$1"
import -window root "$T/shot-$1.png"
"$WINESERVER" -k
EOS
    chmod +x "$T/session.sh"
    timeout -s KILL 200 xvfb-run -a -s '-screen 0 1024x700x24' "$T/session.sh" >/dev/null 2>&1
    B=$(sed -n 's/^button=//p' "$T/state-$1" | tail -1)
    python3 - "$T/shot-$1.png" "$B" <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB")
l, t, r, b = (int(v) for v in sys.argv[2].split(","))
xs, ys = [], []
for y in range(t, b):
    for x in range(l, r):
        p = im.getpixel((x, y))
        if p[0] > 200 and p[1] < 60 and p[2] > 200: xs.append(x); ys.append(y)
print("%dx%d" % (max(xs) - min(xs) + 1, max(ys) - min(ys) + 1) if xs else "none")
PY
}
s100=$(measure 96 2>/dev/null)
echo "      100%: button $(sed -n 's/^button=//p' "$T/state-96" 2>/dev/null | tail -1), icon $s100"
[ "$s100" = 24x24 ] && pass "at 100% the program's icon on its taskbar button is 24x24, as on Windows 10" \
    || fail "at 100% the icon on the taskbar button is $s100, not 24x24"
echo
[ "$RC" -eq 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
