#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A plain dialog's labels in the dark colour scheme are light, not black (GitHub #39: Steam's
# updater, "Opdaterer Steam..." black on dark). Its procedure answers WM_CTLCOLORSTATIC with a
# brush and a transparent background but no text colour of its own, so the label took whatever
# the DC had: the DC's default, black. The static control now starts the DC with the window text
# colour, as DefWindowProc's WM_CTLCOLORSTATIC gives it (black in the light scheme: no change
# there). Dark app mode on a shell desktop; two probes: 64-bit with user32's static, 32-bit with a
# common controls 6 manifest (comctl32's static, as Steam's 32-bit updater); the label's pixels
# are measured: light text, no black.
#   WINE=/opt/wine-sg/bin/wine test/stattext-gate.sh
# Mutant: SG_MUTANT_STATIC_TEXT_DEFAULT (dlls/user32/static.c, dlls/comctl32/static.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
MINGW32="${MINGW32:-i686-w64-mingw32-gcc}"
WINDRES="${WINDRES:-x86_64-w64-mingw32-windres}"
WINDRES32="${WINDRES32:-i686-w64-mingw32-windres}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
for t in "$MINGW" "$WINDRES" "$MINGW32" "$WINDRES32"; do command -v "$t" >/dev/null || { echo "SKIP: needs $t"; exit 77; }; done
command -v xvfb-run >/dev/null && command -v import >/dev/null || { echo "SKIP: needs xvfb-run and ImageMagick"; exit 77; }
python3 -c 'import PIL' 2>/dev/null || { echo "SKIP: needs python3 PIL"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }

T=$(mktemp -d /var/tmp/sg-stattext.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "${KEEP:-}" ] || rm -rf "$T"' EXIT
trap 'exit 1' INT TERM
(cd "$HERE" && "$WINDRES" stattext-probe.rc -O coff -o "$T/p64.res.o" && "$WINDRES32" stattext-probe.rc -O coff -o "$T/p32.res.o" \
    && "$WINDRES32" stattext-probe6.rc -O coff -o "$T/m32.res.o") || { fail "resources did not build"; exit 1; }
"$MINGW" -municode -O2 -o "$T/probe64.exe" "$HERE/stattext-probe.c" "$T/p64.res.o" -lcomctl32 -luser32 -lgdi32 \
    && "$MINGW32" -municode -O2 -o "$T/probe32v6.exe" "$HERE/stattext-probe.c" "$T/p32.res.o" "$T/m32.res.o" -lcomctl32 -luser32 -lgdi32 \
    || { fail "probes did not build"; exit 1; }
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/probe64.exe" "$T/probe32v6.exe" "$WINEPREFIX/drive_c/"
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x700 /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' /v AppsUseLightTheme /t REG_DWORD /d 0 /f >/dev/null 2>&1
"$WINESERVER" -w
cat > "$T/session.sh" <<EOS
#!/bin/sh
cd "$WINEPREFIX/drive_c"
"$WINE" explorer /desktop=shell,1024x700 > "$T/explorer.out" 2>&1 &
sleep 8
for p in probe64 probe32v6; do
    "$WINE" \$p.exe "C:\\\\\$p.txt" &
    i=0; while [ ! -s "$WINEPREFIX/drive_c/\$p.txt" ] && [ \$i -lt 60 ]; do sleep 0.5; i=\$((i + 1)); done
    sleep 1
    import -window root "$T/\$p.png"
    "$WINE" taskkill /im \$p.exe >/dev/null 2>&1; sleep 2
done
"$WINESERVER" -k
EOS
chmod +x "$T/session.sh"
timeout -s KILL 400 xvfb-run -a -s '-screen 0 1024x700x24' "$T/session.sh" >/dev/null 2>&1
for p in probe64 probe32v6; do
    R=$(tr -d '\r\n' < "$WINEPREFIX/drive_c/$p.txt" 2>/dev/null)
    [ -n "$R" ] || { fail "$p: its dialog did not come up"; continue; }
    res=$(python3 - "$T/$p.png" "$R" <<'PY'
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
    echo "      $p label at $R: $res"
    case "$res" in bg=[0-9]\ *|bg=[0-9][0-9]\ *) pass "$p: the dialog is dark" ;; *) fail "$p: the dialog is not dark: $res" ;; esac
    light=$(echo "$res" | sed -n 's/.*light=\([0-9]*\).*/\1/p'); black=$(echo "$res" | sed -n 's/.*black=\([0-9]*\).*/\1/p')
    [ "${light:-0}" -gt 40 ] && [ "${black:-1}" -lt 10 ] && pass "$p: its label is light text, not black ($light light, $black black pixels)" \
        || fail "$p: its label: $light light, $black black pixels"
done
echo
[ "$RC" -eq 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
