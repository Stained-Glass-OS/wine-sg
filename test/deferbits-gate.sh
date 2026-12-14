#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Windows moved in one DeferWindowPos batch each keep their own picture.
# EndDeferWindowPos applied the moves one by one, and each copied its old bits
# from a surface an earlier move of the same batch had already written over:
# Bulk Rename Utility moves its ~250 controls in one batch on maximize and was
# left with copies of other panels over its Preview/Rename buttons (i1469). A
# window whose old place an earlier window of the batch has landed on is not
# copied but repainted. The probe moves red, green and blue children one place
# right in one batch; each must still show its own colour.
#
#   WINE=/opt/wine-sg/bin/wine test/deferbits-gate.sh
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
command -v "$MINGW" >/dev/null || { echo "SKIP: needs $MINGW"; exit 77; }
command -v Xvfb >/dev/null || { echo "SKIP: needs Xvfb"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }

T=$(mktemp -d /var/tmp/sg-deferbits.XXXXXX)
XP=""
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
cleanup() {
    "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"
    [ -n "$XP" ] && kill "$XP" 2>/dev/null
    [ -n "${KEEP:-}" ] || rm -rf "$T"
}
trap cleanup EXIT INT TERM
"$MINGW" -municode -O2 -o "$T/probe.exe" "$HERE/deferbits-probe.c" -luser32 -lgdi32 || { fail "probe did not build"; exit 1; }
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/probe.exe" "$WINEPREFIX/drive_c/"

Xvfb -displayfd 3 -screen 0 1024x768x24 -nolisten tcp 3>"$T/display" >/dev/null 2>&1 & XP=$!
i=0; while [ ! -s "$T/display" ] && [ $i -lt 40 ]; do sleep 0.25; i=$((i + 1)); done
DPY=$(cat "$T/display" 2>/dev/null); [ -n "$DPY" ] || { fail "Xvfb did not start"; exit 1; }
export DISPLAY=":$DPY"
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x768 /f >/dev/null 2>&1
WINEDEBUG=+explorer "$WINE" explorer > "$T/explorer.log" 2>&1 &
i=0; while ! grep -q 'desktop message loop' "$T/explorer.log" 2>/dev/null && [ $i -lt 120 ]; do sleep 0.25; i=$((i + 1)); done
grep -q 'desktop message loop' "$T/explorer.log" || { fail "the desktop did not start"; exit 1; }
OUT="$WINEPREFIX/drive_c/probe.out"
(cd "$WINEPREFIX/drive_c" && timeout -s KILL 120 "$WINE" probe.exe 'C:\probe.out' > "$T/probe.log" 2>&1)
r=$(tr -d '\r' < "$OUT" 2>/dev/null)
echo "      probe: $r"
case "$r" in *"A 0000ff "*) pass "the first window of the batch shows its own colour (red)" ;; *) fail "first window: $r" ;; esac
case "$r" in *"B 00ff00 "*) pass "the second, moved onto where the first had been copied, shows its own colour (green)" ;; *) fail "second window shows another's bits: $r" ;; esac
case "$r" in *"C ff0000"*) pass "the third shows its own colour (blue)" ;; *) fail "third window shows another's bits: $r" ;; esac

echo
[ "$RC" -eq 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
