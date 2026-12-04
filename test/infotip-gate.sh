#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The list view's info tip (patches/sg/8316, 8319): File Explorer's pop-up descriptions are shown
# below the pointer; the tip lets the mouse through (it covered the next row and took its clicks,
# ledger i1410), and a right click, a left click, a key or scrolling ends it -- it stayed up over
# the context menu that opened under it, covering the menu's items "Open with" and 7-Zip's (ledger
# i1411); with another window active (a dialog it opened) no tip shows. test/infotip-probe.c
# under Xvfb.
#
#   WINE=/opt/wine-sg/bin/wine test/infotip-gate.sh
# Mutants: SG_MUTANT_INFOTIP_STAYS, SG_MUTANT_INFOTIP_INACTIVE, SG_MUTANT_INFOTIP_TAKES_CLICKS,
# SG_MUTANT_INFOTIP_STALE_TEXT, SG_MUTANT_INFOTIP_IN_MENU (8337: every tip showed the first item's text; a tip came up over the context menu; ledger i1433)
# (dlls/comctl32/listview.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v Xvfb >/dev/null || { echo "SKIP: needs Xvfb"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: x86_64-w64-mingw32-gcc not installed"; exit 77; }
DPY=${SG_INFOTIP_DPY:-137}; XP=""
T=$(mktemp -d /var/tmp/sg-infotip.XXXXXX)
# before WINEPREFIX is set: sg_kill_prefix ends whatever carries it
Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER DISPLAY=":$DPY"
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -f "/tmp/.X$DPY-lock"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -o "$T/infotip-probe.exe" "$HERE/infotip-probe.c" -lcomctl32 -lgdi32 -luser32 \
    || { echo "FAIL  probe did not build"; exit 1; }
cat > "$T/infotip-probe.exe.manifest" <<'M'
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0">
  <dependency><dependentAssembly><assemblyIdentity type="win32" name="Microsoft.Windows.Common-Controls"
    version="6.0.0.0" processorArchitecture="*" publicKeyToken="6595b64144ccf1df" language="*"/></dependentAssembly></dependency>
</assembly>
M
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
out=$(cd "$T" && timeout -s KILL 120 "$WINE" "$T/infotip-probe.exe" 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$out"
printf '%s\n' "$out" | grep -qx 'RESULT: PASS' && exit 0
printf '%s\n' "$out" | grep -q '^RESULT:' || echo "RESULT: FAIL"
exit 1
