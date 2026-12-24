#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A menu bar's size is computed without painting it, and its owner-drawn items are measured without the user lock
# (patches/sg/win32u/8962): Wine 12 drew the bar in WM_NCCALCSIZE (PeaZip lost its title bar and menu) and sent
# WM_MEASUREITEM under the lock from GetMenuItemRect and MenuItemFromPoint (MPC-HC ended at its start). 64- and
# 32-bit, Xvfb; test/menubarlayout-probe.c.
#   WINE=/opt/wine-sg/bin/wine test/menubarlayout-gate.sh
# Mutant (dlls/win32u/menu.c): SG_MUTANT_MENU_BAR_LAYOUT_PAINTS.
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
for t in x86_64-w64-mingw32-gcc i686-w64-mingw32-gcc; do
    command -v "$t" >/dev/null || { echo "SKIP: $t not installed"; exit 77; }
done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-menubarlayout.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER TMPDIR=/var/tmp
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T" "${SG_GATE_HOME:-$T}"; }
trap cleanup EXIT INT TERM
sg_gate_display || exit $?
for a in x86_64 i686; do
    "$a-w64-mingw32-gcc" -O1 -o "$T/$a.exe" "$HERE/menubarlayout-probe.c" -luser32 -lgdi32 || { echo "FAIL  the probe did not build"; exit 1; }
done
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
# no crash dialog: a probe that ends early is a failure at once
"$WINE" reg add 'HKCU\Software\Wine\WineDbg' /v ShowCrashDialog /t REG_DWORD /d 0 /f >/dev/null 2>&1
RC=0
for a in x86_64 i686; do
    echo "== $a"
    out=$(timeout -s KILL 60 "$WINE" "$T/$a.exe" 2>/dev/null </dev/null | tr -d '\r')
    printf '%s\n' "$out"
    printf '%s\n' "$out" | grep -qx 'done 0' || { echo "FAIL  $a: rows failed, or it ended before its last one"; RC=1; }
done
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
