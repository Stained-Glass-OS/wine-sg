#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The desktop shows pictures of images (wine-sg 8942, ledger i1574), as Windows' desktop does at its
# icons' size, and follows a file type's change. A photo on the desktop showed its type's icon -- and
# after F3D (which takes .png) was uninstalled, F3D's stale icon. On a 1024x700 Wine desktop (Xvfb),
# read from the screen in each item's icon rectangle (explorer's SG_DESKTOP_DUMP):
#   1. photo.png, all red: its icon is the picture (most of the rectangle red)
#   2. "Always show icons, never thumbnails" (IconsOnly=1): the type's icon (not the picture)
#   3. doc.sgtype, whose type's icon is blue; the type's icon becomes green and a program says so
#      (SHCNE_ASSOCCHANGED): the desktop shows the green one, without a restart
#   WINE=/opt/wine-sg/bin/wine test/deskthumb-gate.sh   (ARTIFACTS=DIR keeps the screenshots)
# Mutants: SG_MUTANT_DESKTOP_NO_THUMBNAILS (fails 1), SG_MUTANT_DESKTOP_DEAF_TO_ASSOC (fails 3), both
# programs/explorer/desktop.c.
set -u
unset DISPLAY XAUTHORITY WAYLAND_DISPLAY
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
command -v xvfb-run >/dev/null && command -v import >/dev/null || { echo "SKIP: needs xvfb-run, ImageMagick"; exit 77; }
python3 -c 'import PIL' 2>/dev/null || { echo "SKIP: needs python3-pil"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: needs mingw-w64"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-deskthumb.XXXXXX)
REAL_HOME=$(getent passwd "$(id -un)" | cut -d: -f6); REAL_HOME=${REAL_HOME:-$SG_REAL_HOME}
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
# shellcheck disable=SC2317  # invoked via trap
cleanup() {
    "$WINESERVER" -k 2>/dev/null
    sg_kill_prefix "$WINEPREFIX"
    [ -n "${ARTIFACTS:-}" ] && mkdir -p "$ARTIFACTS" && cp "$T"/*.png "$T"/*.txt "$ARTIFACTS"/ 2>/dev/null
    rm -rf "$T" "$SG_GATE_HOME"
}
trap cleanup EXIT
trap 'exit 1' INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -o "$T/deskthumb.exe" "$HERE/deskthumb-probe.c" -lshell32 ||
    { echo "FAIL  the probe did not build"; exit 1; }
# the pictures: an all-red photo; the type's icons, all blue and all green
python3 -I - "$T" <<'PY'
import struct, sys
from PIL import Image
d = sys.argv[1]
Image.new('RGB', (64, 64), (230, 20, 20)).save(d + '/photo.png')
def ico(path, bgra):
    w = h = 32
    data = struct.pack('<IiiHHIIiiII', 40, w, h * 2, 1, 32, 0, 0, 0, 0, 0, 0) + bytes(bgra) * (w * h) + bytes(4 * h)
    open(path, 'wb').write(struct.pack('<HHH', 0, 1, 1) + struct.pack('<BBBBHHII', w, h, 0, 0, 1, 32, len(data), 22) + data)
ico(d + '/blue.ico', [0xD0, 0x40, 0x10, 0xFF])
ico(d + '/green.ico', [0x30, 0xC0, 0x20, 0xFF])
PY
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x700 /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Control Panel\Colors' /v Background /d '40 40 40' /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Control Panel\Desktop' /v Wallpaper /d '' /f >/dev/null 2>&1
cp "$T/blue.ico" "$T/green.ico" "$WINEPREFIX/drive_c/"
"$WINE" reg add 'HKCU\Software\Classes\.sgtype' /ve /d sgtypefile /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Classes\sgtypefile\DefaultIcon' /ve /d 'C:\blue.ico,0' /f >/dev/null 2>&1
"$WINESERVER" -w
U=$(ls "$WINEPREFIX/drive_c/users" | grep -v -e '^Public$' | head -1)
DESK=$("$WINE" winepath -u "C:\\users\\$U\\Desktop" 2>/dev/null | tr -d '\r')
sg_prefix_safe "$WINEPREFIX" || exit 1
r=$(realpath -m "$DESK")
case "$r/" in "$REAL_HOME"/*) echo "FAIL  refusing to run: $DESK is $r, in the real home"; exit 1;; esac
case "$r" in "$T"/*|"$SG_GATE_HOME"/*) ;; *) echo "FAIL  the Desktop is outside the gate's folder: $DESK"; exit 1;; esac
mkdir -p "$DESK"
cp "$T/photo.png" "$DESK/photo.png"
printf 'x' > "$DESK/doc.sgtype"
cp "$T/deskthumb.exe" "$WINEPREFIX/drive_c/"

cat > "$T/session.sh" <<EOF
#!/bin/sh
case "\$DISPLAY" in :0|:0.0|"") echo "refusing DISPLAY \$DISPLAY"; exit 1;; esac
T="$T"; WINE="$WINE"; WINESERVER="$WINESERVER"; DUMP="$WINEPREFIX/drive_c/desk.txt"; C="$WINEPREFIX/drive_c"
R="\$T/results.txt"; : > "\$R"
pass() { printf 'PASS  %s\n' "\$*" >> "\$R"; }
fail() { printf 'FAIL  %s\n' "\$*" >> "\$R"; }
cd "\$C"
export SG_DESKTOP_DUMP='C:\\desk.txt'
# share NAME SHOT: the share of the item's icon rectangle that is mostly red / blue / green
share() {
    idx=\$(tr -d '\r' < "\$DUMP" | grep "^item [0-9]* [0-9,]* file \$1" | head -1 | cut -d' ' -f2)
    rect=\$(tr -d '\r' < "\$DUMP" | grep "^box \$idx " | head -1 | cut -d' ' -f5 | tr ',' ' ')
    [ -n "\$idx" ] && [ -n "\$rect" ] || { echo "none"; return; }
    import -window root "\$T/\$2.png" 2>/dev/null
    python3 -I -c "
import sys
from PIL import Image
l, t, r, b = [int(v) for v in sys.argv[2:6]]
im = Image.open(sys.argv[1]).convert('RGB')
n = red = blue = green = 0
for y in range(t, b):
    for x in range(l, r):
        p = im.getpixel((x, y)); n += 1
        red += p[0] > 180 and p[1] < 80 and p[2] < 80
        blue += p[2] > 150 and p[0] < 80 and p[1] < 120
        green += p[1] > 150 and p[0] < 80 and p[2] < 100
print('%d %d %d' % (100 * red // max(n, 1), 100 * blue // max(n, 1), 100 * green // max(n, 1)))" "\$T/\$2.png" \$rect
}
desk() {   # start the desktop, wait for both items and the pictures
    rm -f "\$DUMP"
    "\$WINE" explorer /desktop=shell,1024x700 > "\$T/explorer-\$1.txt" 2>&1 &
    i=0; while ! { grep -q ' file photo' "\$DUMP" 2>/dev/null && grep -q ' file doc' "\$DUMP" 2>/dev/null; } && [ \$i -lt 240 ]; do sleep 0.25; i=\$((i + 1)); done
    sleep 5
}
desk 1
set -- \$(share photo shot1); red=\${1:-none}
[ "\$red" != none ] && [ "\$red" -ge 40 ] && pass "photo.png: its picture (\$red% of its icon red)" || fail "photo.png: \$red% of its icon red, want >= 40 (the type's icon)"
set -- \$(share doc shot1b); blue=\${2:-none}
[ "\$blue" != none ] && [ "\$blue" -ge 30 ] && pass "doc.sgtype: its type's blue icon (\$blue%)" || fail "doc.sgtype: \$blue% blue, want >= 30"
"\$WINE" reg add 'HKCU\\Software\\Classes\\sgtypefile\\DefaultIcon' /ve /d 'C:\\green.ico,0' /f >/dev/null 2>&1
"\$WINE" deskthumb.exe >/dev/null 2>&1
sleep 5
set -- \$(share doc shot2); green=\${3:-none}
[ "\$green" != none ] && [ "\$green" -ge 30 ] && pass "a changed file type (SHCNE_ASSOCCHANGED): the desktop shows its new icon (\$green% green)" ||
    fail "after the type's change: \$green% green, want >= 30 (the old icon stayed)"
"\$WINESERVER" -k; "\$WINESERVER" -w
"\$WINE" reg add 'HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Advanced' /v IconsOnly /t REG_DWORD /d 1 /f >/dev/null 2>&1
"\$WINESERVER" -w
desk 2
set -- \$(share photo shot3); red=\${1:-none}
[ "\$red" != none ] && [ "\$red" -lt 20 ] && pass "Always show icons, never thumbnails: photo.png has its type's icon (\$red% red)" ||
    fail "IconsOnly: photo.png \$red% red, want < 20"
"\$WINESERVER" -k
EOF
chmod +x "$T/session.sh"
N=$(( 400 + $$ % 500 ))
while [ -e "/tmp/.X$N-lock" ] || [ -e "/tmp/.X11-unix/X$N" ]; do N=$((N + 1)); done
timeout -s KILL 900 xvfb-run -n "$N" -s '-screen 0 1024x700x24' "$T/session.sh" > "$T/session.txt" 2>&1
cat "$T/results.txt" 2>/dev/null
grep -q '^PASS' "$T/results.txt" 2>/dev/null && ! grep -q '^FAIL' "$T/results.txt" && { echo "RESULT: PASS"; exit 0; }
echo "RESULT: FAIL"; exit 1
