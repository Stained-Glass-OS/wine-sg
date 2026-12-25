#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The taskbar clock's date is whole on a 125% display (i1815). Our "Segoe UI" has no hinting of its own; FreeType's
# then measures it narrower than ClearType draws it (up to 5 px at 14 to 19 px), and the clock, right-aligned and cut
# at its measured width, lost the last digit's right half. The ink of the date on the bar is as wide as the same
# text's drawn on nothing. Needs our Segoe UI (sg-shell's, in Wine's fonts folder): SG_SEGOE_DIR, default
# /opt/wine-sg/share/wine/fonts; skips without a font that is drawn wider than measured.
#   WINE=/opt/wine-sg/bin/wine test/clockcut-gate.sh
# Mutant: explorer -DSG_MUTANT_CLOCK_CUT (programs/explorer/systray.c).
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

T=$(mktemp -d /var/tmp/sg-clockcut.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "${KEEP:-}" ] || rm -rf "$T"' EXIT
trap 'exit 1' INT TERM
"$MINGW" -O2 -o "$T/probe.exe" "$HERE/clockcut-probe.c" -luser32 -lgdi32 || { fail "probe did not build"; exit 1; }
SEGOE="${SG_SEGOE_DIR:-/opt/wine-sg/share/wine/fonts}/segoeui.ttf"
[ -f "$SEGOE" ] || { echo "SKIP: no Segoe UI stand-in at $SEGOE"; exit 77; }
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/probe.exe" "$WINEPREFIX/drive_c/"
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x700 /f >/dev/null 2>&1
"$WINESERVER" -w
cp "$SEGOE" "$WINEPREFIX/drive_c/windows/Fonts/"
R() { "$WINE" reg add 'HKCU\Control Panel\Desktop' "$@" /f >/dev/null 2>&1; }
R /v LogPixels /t REG_DWORD /d 120; R /v FontSmoothing /d 2; R /v FontSmoothingType /t REG_DWORD /d 2; R /v FontSmoothingOrientation /t REG_DWORD /d 1
"$WINE" "$WINEPREFIX/drive_c/probe.exe" font >/dev/null 2>&1
"$WINESERVER" -w
cat > "$T/session.sh" <<EOS
#!/bin/sh
cd "$WINEPREFIX/drive_c"
"$WINE" explorer /desktop=shell,1024x700 > "$T/explorer.out" 2>&1 &
sleep 9
"$WINE" probe.exe ink 2>/dev/null | tr -d '\r' > "$T/ink"
import -window root "$T/bar.png"
"$WINESERVER" -k
EOS
chmod +x "$T/session.sh"
timeout -s KILL 200 xvfb-run -a -s '-screen 0 1024x700x24' "$T/session.sh" >/dev/null 2>&1
[ -n "${ARTIFACTS:-}" ] && mkdir -p "$ARTIFACTS" && cp "$T/bar.png" "$T/ink" "$ARTIFACTS/"
echo "      drawn on nothing: $(cat "$T/ink")"
ink=$(sed -n 's/.* ink=//p' "$T/ink"); measured=$(sed -n 's/.*measured=\([0-9]*\).*/\1/p' "$T/ink")
[ "${ink:-0}" -gt "${measured:-0}" ] || { echo "SKIP: the date is not drawn wider than measured here"; exit 77; }
got=$(python3 - "$T/bar.png" <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB"); w, h = im.size
bg = im.getpixel((w - 2, h - 3))
# the date: the lower half of the 50 px bar, its last 105 px
xs = [x for x in range(w - 105, w) for y in range(h - 24, h - 2) if max(abs(a - b) for a, b in zip(im.getpixel((x, y)), bg)) > 24]
print((max(xs) - min(xs) + 1, w - 1 - max(xs)) if xs else (0, 0))
PY
)
n=$(echo "$got" | tr -dc '0-9 ' | cut -d' ' -f1); gap=$(echo "$got" | tr -dc '0-9 ' | cut -d' ' -f2)
[ "$n" -ge $((ink - 1)) ] && [ "$gap" -ge 1 ] && pass "the date on the bar is whole: $n px of $ink, $gap px from the edge" || fail "the date on the bar is cut: $n px of $ink ($gap px from the edge)"
echo
[ "$RC" -eq 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
