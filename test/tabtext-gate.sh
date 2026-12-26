#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A themed tab control's captions follow the colour scheme (GitHub #39: Internet Options' and every other
# property sheet's tabs were black on dark, the focused one alone light). TAB_DrawItemInterior set a text colour
# only for an unthemed tab; a themed one's text took the DC's default, black. Now the theme's own text colour for
# the tab, else the button text's. Dark app mode, then light, on a shell desktop; a common controls 6 tab control
# with three tabs and the focus elsewhere; each caption's pixels are measured.
#   WINE=/opt/wine-sg/bin/wine test/tabtext-gate.sh
# Mutant: SG_MUTANT_TAB_THEMED_TEXT_BLACK (dlls/comctl32/tab.c).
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
for t in "$MINGW" "$WINDRES"; do command -v "$t" >/dev/null || { echo "SKIP: needs $t"; exit 77; }; done
command -v xvfb-run >/dev/null && command -v import >/dev/null || { echo "SKIP: needs xvfb-run and ImageMagick"; exit 77; }
python3 -c 'import PIL' 2>/dev/null || { echo "SKIP: needs python3 PIL"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }

T=$(mktemp -d /var/tmp/sg-tabtext.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "${KEEP:-}" ] || rm -rf "$T"' EXIT
trap 'exit 1' INT TERM
(cd "$HERE" && "$WINDRES" stattext-probe6.rc -O coff -o "$T/m.res.o") || { fail "resources did not build"; exit 1; }
"$MINGW" -municode -O2 -o "$T/probe.exe" "$HERE/tabtext-probe.c" "$T/m.res.o" -lcomctl32 -luser32 -lgdi32 || { fail "probe did not build"; exit 1; }
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/probe.exe" "$WINEPREFIX/drive_c/"
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x700 /f >/dev/null 2>&1
"$WINESERVER" -w
cat > "$T/session.sh" <<EOS
#!/bin/sh
cd "$WINEPREFIX/drive_c"
"$WINE" explorer /desktop=shell,1024x700 > "$T/explorer.out" 2>&1 &
sleep 8
"$WINE" probe.exe "C:\\\\\$1.txt" &
i=0; while [ ! -s "$WINEPREFIX/drive_c/\$1.txt" ] && [ \$i -lt 60 ]; do sleep 0.5; i=\$((i + 1)); done
sleep 1
import -window root "$T/\$1.png"
"$WINESERVER" -k
EOS
chmod +x "$T/session.sh"
for mode in dark light; do
    [ $mode = dark ] && v=0 || v=1
    "$WINE" reg add 'HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' /v AppsUseLightTheme /t REG_DWORD /d $v /f >/dev/null 2>&1
    "$WINESERVER" -w
    timeout -s KILL 200 xvfb-run -a -s '-screen 0 1024x700x24' "$T/session.sh" $mode >/dev/null 2>&1
    [ -n "${ARTIFACTS:-}" ] && mkdir -p "$ARTIFACTS" && cp "$T/$mode.png" "$ARTIFACTS/"
    [ -s "$WINEPREFIX/drive_c/$mode.txt" ] || { fail "$mode: the window did not come up"; continue; }
    n=0
    for R in $(tr -d '\r' < "$WINEPREFIX/drive_c/$mode.txt"); do
        n=$((n + 1))
        res=$(python3 - "$T/$mode.png" "$R" <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB")
l, t, r, b = (int(v) for v in sys.argv[2].split(","))
lum = lambda p: (p[0] * 299 + p[1] * 587 + p[2] * 114) // 1000
px = [lum(im.getpixel((x, y))) for y in range(t, b) for x in range(l, r)]
bg = sorted(px)[len(px) // 2]
print(bg, sum(1 for v in px if v > 170), sum(1 for v in px if v < 25))
PY
)
        # shellcheck disable=SC2086  # three numbers
        set -- $res
        if [ $mode = dark ]; then
            [ "${1:-255}" -lt 90 ] && [ "${2:-0}" -gt 10 ] && [ "${3:-1}" -lt 5 ] && pass "dark: tab $n is light text on dark ($res)" || fail "dark: tab $n: background, light and black pixels $res"
        else
            [ "${1:-0}" -gt 180 ] && [ "${3:-0}" -gt 5 ] && pass "light: tab $n is dark text on light ($res)" || fail "light: tab $n: background, light and black pixels $res"
        fi
    done
    [ $n = 3 ] || fail "$mode: $n tabs measured, not 3"
done
echo
[ "$RC" -eq 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
