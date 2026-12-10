#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# SPI_SETMOUSESPEED takes the speed in pvParam (1..20, uiParam 0), as Windows documents it and
# Settings' Cursor speed slider passes it. Wine saved uiParam: every speed was kept as 0 and read
# back as 0, and Settings reopened its slider at the far left (GitHub #31). The probe sets 15 in
# one process; another reads it back, and the registry has MouseSensitivity "15".
#
#   WINE=/opt/wine-sg/bin/wine test/mousespeed-gate.sh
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
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-mousespeed.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER DISPLAY=
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "${KEEP:-}" ] || rm -rf "$T"' EXIT INT TERM
"$MINGW" -municode -O2 -o "$T/probe.exe" "$HERE/mousespeed-probe.c" -luser32 || { fail "probe did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
set1=$(timeout 60 "$WINE" "$T/probe.exe" 15 2>/dev/null | tr -d '\r' | tr '\n' ' ')
"$WINESERVER" -w
get=$(timeout 60 "$WINE" "$T/probe.exe" 2>/dev/null | tr -d '\r' | sed -n 's/^get //p')
regv=$(timeout 60 "$WINE" reg query 'HKCU\Control Panel\Mouse' /v MouseSensitivity 2>/dev/null | tr -d '\r' | awk '/MouseSensitivity/ { print $2 " " $3 }')
echo "      set: $set1| another process reads: $get | registry: $regv"
case "$set1" in *"get 15"*) pass "the speed set (15) is the speed read back" ;; *) fail "set 15, read back: $set1" ;; esac
[ "$get" = 15 ] && pass "another process reads 15" || fail "another process reads '$get'"
[ "$regv" = "REG_SZ 15" ] && pass "saved as Windows does: MouseSensitivity REG_SZ 15" || fail "registry: '$regv'"
echo
[ "$RC" -eq 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
