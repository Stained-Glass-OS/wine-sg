#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The taskbar from the keyboard for screen readers (patches/sg/9367, on 9025's
# Win+T / Win+B), on a shell desktop; test/accprobe.c listens from another
# process as Narrator does:
#
#  - Win+T: EVENT_OBJECT_FOCUS on the program's button, read "One, push button"
#  - Win+B: on the notification icon, a push button named by its tooltip
#    ("Keyboard Probe, push button"), focused
#  - with taskbar high contrast (9362): the bar in the system colours
#
#   WINE=/opt/wine-sg/bin/wine test/taskbaracc-gate.sh
#   WINESERVER=... when not beside $WINE (a build tree: obj/server/wineserver)
# Mutants: SG_MUTANT_TASKBAR_NO_FOCUS_EVENT, SG_MUTANT_TRAY_NO_ACC, SG_MUTANT_TASKBAR_NO_HC
# (programs/explorer/systray.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
command -v "$MINGW" >/dev/null && command -v xdotool >/dev/null && command -v import >/dev/null \
    || { echo "SKIP: needs mingw-w64, xdotool and ImageMagick"; exit 77; }
python3 -c 'import PIL' 2>/dev/null || { echo "SKIP: needs python3-pil"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-taskbaracc.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;winedbg.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT INT TERM
"$MINGW" -O2 -o "$T/vdesk-probe.exe" "$HERE/vdesk-probe.c" -ldwmapi -lgdi32 -lole32 &&
"$MINGW" -O2 -o "$T/taskbarkb-probe.exe" "$HERE/taskbarkb-probe.c" -lshell32 -lole32 -luuid &&
"$MINGW" -O2 -municode -o "$T/accprobe.exe" "$HERE/accprobe.c" -lole32 -loleaut32 -luuid -loleacc -luser32 \
    || { fail "probe did not build"; exit 1; }
sg_gate_display || exit $?
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
sg_prefix_safe "$WINEPREFIX" || exit 1
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x700 /f >/dev/null 2>&1
"$WINESERVER" -w
C="$WINEPREFIX/drive_c"
cp "$T/vdesk-probe.exe" "$T/taskbarkb-probe.exe" "$T/accprobe.exe" "$C/"
cd "$C" || exit 1
K() { xdotool key "$@"; sleep 1.5; }
WINEDEBUG=-all "$WINE" explorer /desktop=shell,1024x700 >/dev/null 2>&1 &
sleep 8
"$WINE" taskbarkb-probe.exe icon 'C:\icon.log' >/dev/null 2>&1 &
"$WINE" vdesk-probe.exe window One 60 60 >/dev/null 2>&1 &
sleep 4
i=0; while ! grep -q ready "$C/icon.log" 2>/dev/null && [ $i -lt 40 ]; do sleep 0.5; i=$((i + 1)); done
sleep 2
"$WINE" accprobe.exe focus 60 'C:\focus.txt' >/dev/null 2>&1 &
i=0; while ! grep -q ready "$C/focus.txt" 2>/dev/null && [ $i -lt 20 ]; do sleep 0.5; i=$((i + 1)); done
K super+1; K super+1
K super+t
grep -q '^One|push button' "$C/focus.txt" && pass "Win+T: \"One, push button\" (EVENT_OBJECT_FOCUS on its button)" \
    || fail "Win+T: $(tr '\n' ';' < "$C/focus.txt")"
K Escape; K super+b
line=$(grep '^Keyboard Probe|push button|' "$C/focus.txt" | tail -n 1)
[ -n "$line" ] && pass "Win+B: the notification icon, \"Keyboard Probe, push button\"" || fail "Win+B: $(tail -n 3 "$C/focus.txt" | tr '\n' ';')"
[ -n "$line" ] && [ $(( 0x$(echo "$line" | cut -d'|' -f3) & 4 )) -ne 0 ] && pass "... focused" || fail "icon state: $line"
K Escape
# high contrast (9362): another process turns it on, as Settings does
cat > "$T/hc.c" <<'EOS'
#include <windows.h>
int main(int c, char **v)
{
    HIGHCONTRASTW h = { sizeof(h) }; int on = c > 1 && v[1][0] == '1';
    int idx[2] = { COLOR_WINDOW, COLOR_WINDOWTEXT }; COLORREF col[2] = { RGB(0,0,0), RGB(255,255,255) };
    if (on) SetSysColors(2, idx, col);
    SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof(h), &h, 0);
    h.dwFlags = on ? h.dwFlags | HCF_HIGHCONTRASTON : h.dwFlags & ~HCF_HIGHCONTRASTON; h.lpszDefaultScheme = NULL;
    SystemParametersInfoW(SPI_SETHIGHCONTRAST, sizeof(h), &h, SPIF_UPDATEINIFILE | SPIF_SENDCHANGE);
    return 0;
}
EOS
"$MINGW" -O2 -o "$C/hc.exe" "$T/hc.c" -luser32 || fail "hc helper did not build"
"$WINE" hc.exe 1 >/dev/null 2>&1
bar_black() {
    import -window root "$T/hc.png" 2>/dev/null
    python3 -I - "$T/hc.png" <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB"); w, h = im.size
bar = im.crop((200, h - 30, w - 300, h - 4)); px = list(bar.getdata())
print(100 * sum(1 for p in px if p == (0, 0, 0)) // len(px))
PY
}
i=0; share=0; while [ "${share:-0}" -lt 70 ] && [ $i -lt 10 ]; do sleep 1; share=$(bar_black); i=$((i + 1)); done
[ -n "${SHOT:-}" ] && cp "$T/hc.png" "$SHOT"
[ "${share:-0}" -ge 70 ] && pass "high contrast: the taskbar in the window colour (${share}% black)" || fail "taskbar not high contrast: ${share}% black"
"$WINE" hc.exe 0 >/dev/null 2>&1; sleep 1
"$WINESERVER" -k 2>/dev/null; "$WINESERVER" -w 2>/dev/null
sg_kill_prefix "$WINEPREFIX"
[ $RC = 0 ] && echo "taskbaracc-gate: all PASS" || echo "taskbaracc-gate: FAIL"
exit $RC
