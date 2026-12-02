#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# List view hot tracking and LVS_EX_UNDERLINEHOT / UNDERLINECOLD (patches/sg/8312; ledger i1174):
# the item under the pointer becomes the hot item, and with one- or two-click activation its title
# (UNDERLINEHOT) or every other title (UNDERLINECOLD) is underlined, as File Explorer's
# "Single-click to open an item" shows them; without click activation nothing is (as Windows).
# test/lvunderline-probe.c under Xvfb.
#
#   WINE=/opt/wine-sg/bin/wine test/lvunderline-gate.sh
# Mutant: SG_MUTANT_LV_NO_UNDERLINE (dlls/comctl32/listview.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v Xvfb >/dev/null || { echo "SKIP: needs Xvfb"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: x86_64-w64-mingw32-gcc not installed"; exit 77; }
DPY=${SG_LVU_DPY:-134}; XP=""
T=$(mktemp -d /var/tmp/sg-lvunderline.XXXXXX)
# before WINEPREFIX is set: sg_kill_prefix ends whatever carries it
Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER DISPLAY=":$DPY"
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -f "/tmp/.X$DPY-lock"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -o "$T/lvunderline-probe.exe" "$HERE/lvunderline-probe.c" -lcomctl32 -lgdi32 -luser32 \
    || { echo "FAIL  probe did not build"; exit 1; }
cat > "$T/lvunderline-probe.exe.manifest" <<'M'
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0">
  <dependency><dependentAssembly><assemblyIdentity type="win32" name="Microsoft.Windows.Common-Controls"
    version="6.0.0.0" processorArchitecture="*" publicKeyToken="6595b64144ccf1df" language="*"/></dependentAssembly></dependency>
</assembly>
M
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
out=$(cd "$T" && timeout -s KILL 120 "$WINE" "$T/lvunderline-probe.exe" 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$out"
printf '%s\n' "$out" | grep -qx 'RESULT: PASS' && exit 0
printf '%s\n' "$out" | grep -q '^RESULT:' || echo "RESULT: FAIL"
exit 1
