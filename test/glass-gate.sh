#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# DwmExtendFrameIntoClientArea (patches/sg/0435): negative margins make a
# window a "sheet of glass" -- what the program draws is shown with its own
# per-pixel alpha. Firefox draws its popups (permission doorhangers, menus,
# the notification prompt) this way, with a soft shadow in a transparent
# margin; without it that margin was an opaque black frame. Under Xvfb:
# the window gets a 32-bit ARGB visual and its pixels keep their alpha;
# zero margins put it back on the ordinary visual. The same for
# DwmEnableBlurBehindWindow on and off (8363): GTK 4 turns it on (with an
# empty blur region) for its client-side shadows, which were an opaque black
# band around Pinta's window. Zero margins after blur behind leave the window
# glass and send no WM_WINDOWPOSCHANGED inside the call (8380: WezTerm).
# A framed, captioned window with blur behind (GTK 3 turns it on for every
# window) keeps its frame and caption opaque, as DWM draws them: the caption's
# text showed the desktop through it (8808: ART's, GnuCash's title).
#   Mutant: SG_MUTANT_GLASS_FRAME_SEE_THROUGH (winex11.drv/bitblt.c).
#
#   WINE=/opt/wine-sg/bin/wine test/glass-gate.sh
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
DPY="${DPY:-$((700 + $$ % 200))}"
RC=0 XP=
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
[ "$DPY" = 0 ] && { echo "refusing display :0"; exit 2; }
for need in Xvfb xdpyinfo xwininfo xwd python3 "$MINGW"; do command -v "$need" >/dev/null || { echo "SKIP: $need missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }

T=$(mktemp -d /var/tmp/sg-glass.XXXXXX)
cleanup() {
    WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null
    [ -n "$XP" ] && kill "$XP" 2>/dev/null
    rm -f "/tmp/.X${DPY}-lock"; rm -rf "$T"
}
trap cleanup EXIT INT TERM

TMPDIR=/var/tmp "$MINGW" -O2 -o "$T/glass-probe.exe" "$HERE/glass-probe.c" -ldwmapi -lgdi32 -luser32 \
    || { fail "probe did not build"; exit 1; }

Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
mkdir -p "$T/home" "$T/prefix"
export DISPLAY=":$DPY" HOME="$T/home" WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
i=0; while ! xdpyinfo >/dev/null 2>&1 && [ $i -lt 20 ]; do sleep 0.25; i=$((i + 1)); done
DISPLAY= timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w

# depth and the alpha/colour of a transparent and an opaque pixel
look() {
    xwininfo -id "$1" | awk '/Depth:/{printf "depth %s ", $2}'
    xwd -silent -id "$1" | python3 -c '
import struct, sys
d = sys.stdin.buffer.read()
h = struct.unpack(">25I", d[:100])
off, bpl = h[0] + h[19] * 12, h[12]
px = lambda x, y: d[off + y * bpl + x * 4: off + y * bpl + x * 4 + 4]
print("left %s right %s" % (px(20, 50)[::-1 if h[7] == 0 else 1].hex(), px(180, 50)[::-1 if h[7] == 0 else 1].hex()))'
}
winpath=$(printf '%s' "$T" | sed 's|/|\\|g')
run_case() { # MODE LABEL
MODE=$1
rm -f "$T/next" "$T/done" "$T/still"
: >"$T/out"   # else the last case's GLASS line answers for this one's, on a busy machine
timeout -s KILL 180 "$WINE" "$T/glass-probe.exe" "Z:$winpath" $1 >"$T/out" 2>/dev/null </dev/null & PP=$!
i=0; while ! grep -q '^GLASS' "$T/out" && [ $i -lt 240 ]; do sleep 0.5; i=$((i + 1)); done
tr -d '\r' <"$T/out" | sed 's/^/      /'
[ "$1" = margins ] && { grep -q '^NULLMARGINS 80070057' "$T/out" && pass "no margins: E_INVALIDARG" || fail "no margins: $(grep NULLMARGINS "$T/out")"; }
set -- "$2" $(tr -d '\r' <"$T/out" | grep '^GLASS')
L=$1; shift
if [ "${2:-}" = 00000000 ] && [ -n "${3:-}" ]; then
    got=$(look "0x$3"); echo "      $got"
    case "$got" in *"depth 32 "*) pass "$L: a 32-bit ARGB visual";; *) fail "$L: glass visual: $got";; esac
    case "$got" in *"left 00000000 right ff0000ff"*) pass "$L: its pixels keep their alpha: transparent stays transparent, opaque stays opaque";;
                   *) fail "$L: glass pixels: $got";; esac
else fail "$L: glass: $*"; fi
: >"$T/next"
if [ "$MODE" = blurmargins ]; then
    i=0; while ! grep -q '^STILL' "$T/out" && [ $i -lt 120 ]; do sleep 0.5; i=$((i + 1)); done
    sleep 1
    set -- $(tr -d '\r' <"$T/out" | grep '^STILL')
    if [ "${2:-}" = 00000000 ] && [ -n "${3:-}" ]; then
        got=$(look "0x$3"); echo "      $got"
        case "$got" in *"depth 32 "*) pass "$L, then zero margins: still glass (blur behind owns it)";; *) fail "$L, zero margins: glass lost: $got";; esac
        [ "${4:-x}" = 0 ] && pass "$L, zero margins: no WM_WINDOWPOSCHANGED inside the call (WezTerm panicked on it)" \
                          || fail "$L, zero margins: ${4:-?} WM_WINDOWPOSCHANGED inside the call"
    else fail "$L, zero margins: $*"; fi
    : >"$T/still"
fi
i=0; while ! grep -q '^OPAQUE' "$T/out" && [ $i -lt 120 ]; do sleep 0.5; i=$((i + 1)); done
set -- $(tr -d '\r' <"$T/out" | grep '^OPAQUE')
if [ "${2:-}" = 00000000 ] && [ -n "${3:-}" ]; then
    got=$(look "0x$3"); echo "      $got"
    case "$got" in *"depth 24 "*) pass "$L off again: back on the ordinary visual";; *) fail "$L off: opaque visual: $got";; esac
else fail "$L off: opaque: $*"; fi
: >"$T/done"
wait "$PP"
}
# a pixel's alpha and colour at X Y of window XID
pixel() {
    xwd -silent -id "$1" | python3 -c '
import struct, sys
d = sys.stdin.buffer.read()
h = struct.unpack(">25I", d[:100])
off, bpl = h[0] + h[19] * 12, h[12]
x, y = int(sys.argv[1]), int(sys.argv[2])
p = d[off + y * bpl + x * 4: off + y * bpl + x * 4 + 4]
print(p[::-1 if h[7] == 0 else 1].hex())' "$2" "$3"
}
# how many pixels of window XID's rectangle X0 Y0 X1 Y1 are not fully opaque
seethrough() {
    xwd -silent -id "$1" | python3 -c '
import struct, sys
d = sys.stdin.buffer.read()
h = struct.unpack(">25I", d[:100])
off, bpl = h[0] + h[19] * 12, h[12]
x0, y0, x1, y1 = map(int, sys.argv[1:5])
a = 0 if h[7] == 0 else 3
print(sum(1 for y in range(y0, y1) for x in range(x0, x1) if d[off + y * bpl + x * 4 + 3 - a] != 255))' "$2" "$3" "$4" "$5"
}
run_framed() {
rm -f "$T/next" "$T/done" "$T/still"
: >"$T/out"   # else the last case's GLASS line answers for this one's, on a busy machine
# on a Wine desktop (the session's way), where the frame is Wine's own
"$WINESERVER" -k 2>/dev/null; "$WINESERVER" -w
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x768 /f >/dev/null 2>&1
timeout -s KILL 180 "$WINE" "$T/glass-probe.exe" "Z:$winpath" framed >"$T/out" 2>/dev/null </dev/null & PP=$!
i=0; while ! grep -q '^FRAME' "$T/out" && [ $i -lt 240 ]; do sleep 0.5; i=$((i + 1)); done
sleep 1
tr -d '\r' <"$T/out" | sed 's/^/      /'
set -- $(tr -d '\r' <"$T/out" | grep '^GLASS') $(tr -d '\r' <"$T/out" | grep '^FRAME')
if [ "${2:-}" = 00000000 ] && [ -n "${3:-}" ] && [ -n "${6:-}" ]; then
    xid=$3 dx=$5 dy=$6
    cap=$(seethrough "0x$xid" 0 0 $((dx + 200)) "$dy"); left=$(pixel "0x$xid" $((dx + 20)) $((dy + 50)))
    right=$(pixel "0x$xid" $((dx + 180)) $((dy + 50)))
    echo "      caption: $cap pixels not opaque; client left $left, client right $right"
    [ "$cap" = 0 ] && pass "framed glass window: its frame and caption (title text too) are opaque" \
        || fail "framed glass window: $cap pixels of the frame and caption are see-through"

    [ "$left" = 00000000 ] && [ "$right" = ff0000ff ] && pass "framed glass window: its client area keeps its own alpha" \
        || fail "framed glass window: client pixels $left $right"
else fail "framed: $*"; fi
: >"$T/next"
i=0; while ! grep -q '^OPAQUE' "$T/out" && [ $i -lt 120 ]; do sleep 0.5; i=$((i + 1)); done
: >"$T/done"
wait "$PP"
}
run_case margins "negative margins (a sheet of glass)"
run_case blur "blur behind on, an empty region (GTK 4's shadows)"
run_case blurmargins "blur behind on (WezTerm)"
run_framed
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
