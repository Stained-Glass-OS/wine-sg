#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The file dialog opens over the window it belongs to, as on Windows (the SG Store's "Install from a
# file" dialog came up at the screen's top left: its template's 0,0). The probe's window is at
# 400,250 (500x350) on a 1280x900 screen; the dialog's centre must be within 40 px of the window's.
#
#   WINE=/opt/wine-sg/bin/wine test/filedlgpos-gate.sh
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
command -v x86_64-w64-mingw32-gcc >/dev/null && command -v xvfb-run >/dev/null || { echo "SKIP: needs mingw and xvfb-run"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-filedlgpos.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "${KEEP:-}" ] || rm -rf "$T"' EXIT INT TERM
x86_64-w64-mingw32-gcc -municode -O2 -o "$T/probe.exe" "$HERE/filedlgpos-probe.c" -lcomdlg32 -lole32 -luser32 || { fail "probe did not build"; exit 1; }
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
out=$(timeout -s KILL 120 xvfb-run -a -s '-screen 0 1280x900x24' "$WINE" "$T/probe.exe" 2>/dev/null | tr -d '\r' | grep '^dialog=')
echo "      $out"
oc=$(echo "$out" | sed -n 's/.*owner_centre=\([-0-9]*\),\([-0-9]*\).*/\1 \2/p'); dc=$(echo "$out" | sed -n 's/.*dialog_centre=\([-0-9]*\),\([-0-9]*\).*/\1 \2/p')
if [ -n "$oc" ] && [ -n "$dc" ]; then
    set -- $oc $dc
    dx=$(( $1 > $3 ? $1 - $3 : $3 - $1 )); dy=$(( $2 > $4 ? $2 - $4 : $4 - $2 ))
    [ $dx -le 40 ] && [ $dy -le 40 ] && pass "the file dialog opens over its window (centres $dx,$dy px apart)" \
        || fail "the file dialog's centre is $dx,$dy px from its window's ($out)"
else fail "no dialog: $out"; fi
echo
[ "$RC" -eq 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
