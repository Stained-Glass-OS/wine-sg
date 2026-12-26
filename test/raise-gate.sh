#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A window put on top is on top on the screen too, though it was before and another was put over it since (8993,
# ledger i1864): Magnifier's toolbar lay under its docked view; Wine 12 did not ask X a second time.
#   WINE=/opt/wine-sg/bin/wine test/raise-gate.sh      Mutant: SG_MUTANT_RAISED_ONCE (winex11.drv/window.c)
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: no mingw"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-raise.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
XP=
trap '"$WINESERVER" -k 2>/dev/null; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -rf "$T"' EXIT INT TERM
RC=0
for t in Xvfb xwininfo; do command -v $t >/dev/null || { echo "SKIP: no $t"; exit 77; }; done
mkdir -p "$WINEPREFIX"; timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
x86_64-w64-mingw32-gcc -O2 -w -o "$T/p.exe" "$HERE/raise-probe.c" -lgdi32 || { echo "FAIL  probe did not build"; exit 1; }
Xvfb -displayfd 3 -screen 0 1024x768x24 -nolisten tcp 3>"$T/display" >/dev/null 2>&1 & XP=$!
i=0; while [ ! -s "$T/display" ] && [ $i -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
export DISPLAY=":$(cat "$T/display")"
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1; "$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x768 /f >/dev/null 2>&1; "$WINESERVER" -w
"$WINE" explorer /desktop=shell,1024x768 >/dev/null 2>&1 &
i=0; while ! xwininfo -root -tree | grep -q "Wine Desktop" && [ $i -lt 100 ]; do sleep 0.5; i=$((i + 1)); done; sleep 4
"$WINE" "$T/p.exe" > "$T/out" 2>/dev/null &
i=0; while ! grep -q "Wine:" "$T/out" && [ $i -lt 240 ]; do sleep 0.5; i=$((i + 1)); done
tr -d '\r' < "$T/out"; grep -q "^PASS" "$T/out" || RC=1
o=$(xwininfo -root -tree | grep -o '"ZBar"\|"ZView"' | tr '\n' ' ')
[ "$o" = '"ZBar" "ZView" ' ] && echo "PASS  the screen: it is on top there" || { echo "FAIL  the screen, top first: $o"; RC=1; }
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
