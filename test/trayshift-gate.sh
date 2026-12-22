#!/bin/bash
. "$(dirname "$0")/scratch-home.sh"
# Gate for wine-sg 8881 (GitHub #38): when one notification-area icon went -- its
# program ended from Task Manager (Discord), or it removed its icon -- every
# icon after it moved along the bar and was left blank, still there for the
# pointer (tooltips) and clicks, until each program restarted. Under Xvfb: the
# shell's taskbar, a red, a green and a blue icon after a yellow one; the
# yellow one goes (its process ended; NIM_DELETE), and each icon's place on the
# screen must still show its colour.
#   WINE=... test/trayshift-gate.sh
# Mutant: SG_MUTANT_TRAY_SHIFT_COPIES_BITS (programs/explorer/systray.c).
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
WINE=${WINE:-/opt/wine-sg/bin/wine}
WINESERVER=${WINESERVER:-$(dirname "$WINE")/wineserver}
[ -x "$WINESERVER" ] || WINESERVER=$(dirname "$WINE")/server/wineserver
MINGW=${MINGW:-x86_64-w64-mingw32-gcc}
DPY=${DPY:-$((700 + $$ % 200))}
W=$(mktemp -d /var/tmp/trayshift-gate.XXXXXX)
fails=0 XP= EP=
pass() { printf 'PASS %s\n' "$*"; }
fail() { printf 'FAIL %s\n' "$*"; fails=$((fails + 1)); }
for t in Xvfb xdpyinfo "$MINGW"; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
cleanup() { set +e; [ -n "$EP" ] && kill "$EP" 2>/dev/null; WINEPREFIX=$W/prefix "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$W/prefix"; [ -n "$XP" ] && kill "$XP"; sleep 1; rm -rf "$W" "/tmp/.X${DPY}-lock"; }
trap cleanup EXIT
TMPDIR=/var/tmp "$MINGW" -O2 -o "$W/probe.exe" "$HERE/trayshift-probe.c" -luser32 -lgdi32 -lshell32 || { fail "probe did not build"; exit 1; }
Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
export DISPLAY=":$DPY" WINEPREFIX=$W/prefix WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
i=0; while ! xdpyinfo >/dev/null 2>&1 && [ $i -lt 20 ]; do sleep 0.25; i=$((i + 1)); done
DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINESERVER" -w
"$WINE" explorer /desktop=shell,1024x768 >/dev/null 2>&1 & EP=$!
sleep 8
for mode in kill delete; do
    out=$(timeout 60 "$WINE" "$W/probe.exe" $mode 2>/dev/null | tr -d '\r')
    printf '%s\n' "$out" | sed 's/^/      /'
    for c in red green blue; do
        b=$(sed -n "s/^before_$c=\([0-9]*\) .*/\1/p" <<<"$out")
        a=$(sed -n "s/^after_$c=\([0-9]*\) .*/\1/p" <<<"$out")
        [ "${b:-0}" -gt 200 ] || { fail "$mode: the $c icon did not show at first: '$(grep "before_$c" <<<"$out")'"; continue; }
        [ "${a:-0}" -gt 200 ] && pass "$mode: the $c icon still shows after it moved along ($a pixels)" \
            || fail "$mode: the $c icon is blank after it moved along: '$(grep "after_$c" <<<"$out")'"
    done
done
echo "trayshift-gate: $fails failure(s)"
[ "$fails" = 0 ]
