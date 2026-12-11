#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A property sheet page's labels in the dark colour scheme are light, not black (GitHub #39:
# Internet Options, Ethernet Status). Every property sheet page has the tab's dialog texture
# (EnableThemeDialogTexture ETDT_ENABLETAB); uxtheme's WM_CTLCOLORSTATIC for it gave the brush but
# left the text colour as it was: black on the dark page. Dark app mode on a shell desktop; the
# label's pixels are measured: light text, no black.
#
#   WINE=/opt/wine-sg/bin/wine test/tabpagetext-gate.sh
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

T=$(mktemp -d /var/tmp/sg-tabpagetext.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "${KEEP:-}" ] || rm -rf "$T"' EXIT INT TERM
(cd "$HERE" && "$WINDRES" tabpagetext-probe.rc -O coff -o "$T/probe.res.o") || { fail "resources did not build"; exit 1; }
"$MINGW" -municode -O2 -o "$T/probe.exe" "$HERE/tabpagetext-probe.c" "$T/probe.res.o" -lcomctl32 -luser32 || { fail "probe did not build"; exit 1; }
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/probe.exe" "$WINEPREFIX/drive_c/"
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x700 /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' /v AppsUseLightTheme /t REG_DWORD /d 0 /f >/dev/null 2>&1
"$WINESERVER" -w
cat > "$T/session.sh" <<EOS
#!/bin/sh
cd "$WINEPREFIX/drive_c"
"$WINE" explorer /desktop=shell,1024x700 > "$T/explorer.out" 2>&1 &
sleep 8
"$WINE" probe.exe 'C:\\label.txt' &
i=0; while [ ! -s "$WINEPREFIX/drive_c/label.txt" ] && [ \$i -lt 60 ]; do sleep 0.5; i=\$((i + 1)); done
sleep 1
import -window root "$T/shot.png"
"$WINESERVER" -k
EOS
chmod +x "$T/session.sh"
timeout -s KILL 300 xvfb-run -a -s '-screen 0 1024x700x24' "$T/session.sh" >/dev/null 2>&1
R=$(tr -d '\r\n' < "$WINEPREFIX/drive_c/label.txt" 2>/dev/null)
[ -n "$R" ] || { fail "the probe's page did not come up"; exit 1; }
res=$(python3 - "$T/shot.png" "$R" <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB")
l, t, r, b = (int(v) for v in sys.argv[2].split(","))
lum = lambda p: (p[0] * 299 + p[1] * 587 + p[2] * 114) // 1000
px = [lum(im.getpixel((x, y))) for y in range(t, b) for x in range(l, r)]
bg = sorted(px)[len(px) // 2]
print("bg=%d light=%d black=%d" % (bg, sum(1 for v in px if v > 170), sum(1 for v in px if v < 25)))
PY
)
echo "      label at $R: $res"
case "$res" in bg=[0-9]\ *|bg=[0-9][0-9]\ *) pass "the page is dark" ;; *) fail "the page is not dark: $res" ;; esac
light=$(echo "$res" | sed -n 's/.*light=\([0-9]*\).*/\1/p'); black=$(echo "$res" | sed -n 's/.*black=\([0-9]*\).*/\1/p')
[ "${light:-0}" -gt 40 ] && [ "${black:-1}" -lt 10 ] && pass "its label is light text, not black ($light light, $black black pixels)" \
    || fail "its label: $light light, $black black pixels"
echo
[ "$RC" -eq 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
