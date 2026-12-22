#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A layered window with SetLayeredWindowAttributes (colour key + constant alpha) on a
# top-level X window of a rootless Xwayland -- an elevated program's display -- has its
# key and alpha in its pixels (wine-sg 8804): wlroots' X window manager uses neither the
# shape mask nor _NET_WM_WINDOW_OPACITY, and Bulk Crap Uninstaller's list was covered
# by ObjectListView's overlay panel, an opaque white box (i1560).
# On Xvfb (no XWAYLAND extension) SG_X11_BAKE_LAYERED=1 asks for what Xwayland gets:
# the panel is a 32-bit window, its key-coloured pixels fully transparent, its red
# square red at half alpha, premultiplied (0x80800000). Without it Xvfb keeps the old
# way (a 24-bit window, the key cut out by the shape mask).
#
#   WINE=/opt/wine-sg/bin/wine test/layeredbake-gate.sh
#   WINESERVER=... when it is not beside $WINE (a build tree)
# Mutant: SG_MUTANT_LAYERED_NOT_BAKED (winex11.drv/window.c).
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
for t in xvfb-run xwininfo xwd python3; do
    command -v $t >/dev/null || { echo "SKIP: needs $t"; exit 77; }
done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
unset DISPLAY

T=$(mktemp -d /var/tmp/sg-layeredbake.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "${KEEP:-}" ] || rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/layeredbake-probe.exe" "$HERE/layeredbake-probe.c" -lgdi32 -luser32 \
    || { echo "FAIL  probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/layeredbake-probe.exe" "$WINEPREFIX/drive_c/"

# run.sh BAKE OUT: the probe with SG_X11_BAKE_LAYERED=BAKE; OUT.txt (depth, pixels) from its panel
cat > "$T/run.sh" <<EOS
#!/bin/sh
cd "$WINEPREFIX/drive_c"
SG_X11_BAKE_LAYERED=\$1 timeout -s KILL 60 "$WINE" layeredbake-probe.exe </dev/null > "\$2.probe" 2>/dev/null &
i=0; while [ \$i -lt 40 ] && ! grep -q '^panel' "\$2.probe"; do sleep 1; i=\$((i+1)); done
sleep 2
W=\$(tr -d "\\r" < "\$2.probe" | sed -n "s/^panel //p")
xwininfo -id "\$W" > "\$2.info" 2>&1
xwd -silent -id "\$W" > "\$2.xwd" 2>/dev/null
"$WINESERVER" -k
EOS
chmod +x "$T/run.sh"
for mode in 1 0; do
    timeout -s KILL 200 xvfb-run -a -s '-screen 0 800x600x24' "$T/run.sh" $mode "$T/m$mode" >/dev/null 2>&1
done

# px FILE X Y: the 32-bit pixel at X,Y of an xwd dump, as 0xAARRGGBB
px() {
    python3 -I - "$@" <<'PY'
import struct, sys
d = open(sys.argv[1], 'rb').read()
h = struct.unpack('>25I', d[:100])
hsize, fmt, depth, w, ht, order, bpp, bpl, ncolors = h[0], h[2], h[3], h[4], h[5], h[7], h[11], h[12], h[19]
off = hsize + ncolors * 12
x, y = int(sys.argv[2]), int(sys.argv[3])
if bpp != 32:
    print('bpp%d' % bpp); sys.exit()
p = d[off + y * bpl + x * 4: off + y * bpl + x * 4 + 4]
v = struct.unpack('<I' if order == 0 else '>I', p)[0]
print('0x%08x' % v)
PY
}

depth1=$(sed -n 's/.*Depth: *//p' "$T/m1.info")
depth0=$(sed -n 's/.*Depth: *//p' "$T/m0.info")
echo "baked: depth ${depth1:-?}; unbaked: depth ${depth0:-?}"
[ "${depth1:-}" = 32 ] && pass "the baked layered window is a 32-bit window" ||
    fail "the baked layered window is not a 32-bit window (depth ${depth1:-none})"
[ "${depth0:-}" = 24 ] && pass "without baking (Xvfb, no Xwayland) it stays a 24-bit window" ||
    fail "without baking it is not a 24-bit window (depth ${depth0:-none})"
if [ -s "$T/m1.xwd" ] && [ "${depth1:-}" = 32 ]; then
    key=$(px "$T/m1.xwd" 150 100); red=$(px "$T/m1.xwd" 40 40)
    echo "baked: key area $key, red square $red"
    [ "$key" = 0x00000000 ] && pass "the key colour's pixels are fully transparent" ||
        fail "the key colour's pixels are not transparent ($key)"
    [ "$red" = 0x80800000 ] && pass "the red square is red at half alpha, premultiplied" ||
        fail "the red square is not premultiplied half-alpha red ($red)"
else
    fail "no 32-bit picture of the baked panel"
fi
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
