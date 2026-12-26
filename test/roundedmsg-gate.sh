#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The Rounded style's corners are a window region of our own (0492). Setting it went through SetWindowPos, and
# the program heard WM_WINDOWPOSCHANGING / WM_WINDOWPOSCHANGED of a change it never made: twice for each size,
# and for a new window before WM_NCCREATE. Tk reads its window's state in WM_WINDOWPOSCHANGED, took each new
# window for a hidden one ("withdrawn") and never showed it: IDLE and every Python tkinter program had no window.
# With the style on a window hears just what it hears with the style off (that its corners are round: rounded-gate).
#
#   WINE=/opt/wine-sg/bin/wine test/roundedmsg-gate.sh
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
for t in xvfb-run; do command -v $t >/dev/null || { echo "SKIP: needs $t"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }

T=$(mktemp -d /var/tmp/sg-roundedmsg.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; rm -rf "$T"' EXIT INT TERM
"$MINGW" -O2 -o "$T/p.exe" "$HERE/roundedmsg-probe.c" -lgdi32 || { fail "probe did not build"; exit 1; }
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/p.exe" "$WINEPREFIX/drive_c/"
cat > "$T/session.sh" <<EOF2
#!/bin/sh
cd "$WINEPREFIX/drive_c"
for s in 0 1; do
  "$WINE" reg add 'HKCU\\Software\\Stained Glass\\Style' /v Rounded /t REG_DWORD /d \$s /f >/dev/null 2>&1; sleep 1
  "$WINE" p.exe > "$T/out\$s" 2>/dev/null &
  i=0; while ! grep -q ready "$T/out\$s" && [ \$i -lt 60 ]; do sleep 0.5; i=\$((i + 1)); done
  wait \$!
done
EOF2
chmod +x "$T/session.sh"
timeout -s KILL 180 xvfb-run -a -s "-screen 0 800x600x24" "$T/session.sh" > "$T/session.log" 2>&1
row() { tr -d '\r' < "$T/out$1" | grep "^$2 "; }
v() { row "$1" "$2" | tr ' ' '\n' | sed -n "s/^$3=//p"; }
grep -q ready "$T/out0" && grep -q ready "$T/out1" || { fail "the probe did not run: $(tail -3 "$T/session.log")"; echo "RESULT: FAIL"; exit 1; }
[ "$(v 0 create before)" = 0 ] && [ "$(v 0 resize changed)" = 1 ] && pass "style off: $(row 0 create); $(row 0 resize)" || fail "style off: $(row 0 create); $(row 0 resize)"
[ "$(v 1 create before)" = 0 ] && pass "style on: no WM_WINDOWPOSCHANGED before WM_CREATE" || fail "WM_WINDOWPOSCHANGED before WM_CREATE: $(v 1 create before)"
[ "$(v 1 create hidden)" = "$(v 0 create hidden)" ] && pass "a new window hears of no change while hidden (Tk)" || fail "changes heard while hidden: $(v 1 create hidden), style off $(v 0 create hidden)"
[ "$(row 1 resize)" = "$(row 0 resize)" ] && pass "a resize: the same messages as with the style off ($(row 1 resize))" || fail "resize: $(row 1 resize); style off: $(row 0 resize)"
[ "$(row 1 ownrgn)" = "$(row 0 ownrgn)" ] && [ "$(v 1 ownrgn changed)" = 1 ] && pass "a program's own region: heard, and its own ($(row 1 ownrgn))" || fail "own region: $(row 1 ownrgn); style off: $(row 0 ownrgn)"
echo
[ "$RC" -eq 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
