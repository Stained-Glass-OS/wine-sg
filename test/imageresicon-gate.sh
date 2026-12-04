#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# imageres.dll has the icons programs ask for by id (patches/sg/8333; ledger i1427). AutoHotkey's
# Dash lists "Help files" (imageres -99), "Compile" (-111) and "Launch settings" (-116); imageres
# had none of them and those rows had no picture. test/imageresicon-probe.c extracts each, and the
# shield (-78) that was there before.
#   WINE=/opt/wine-sg/bin/wine test/imageresicon-gate.sh
# Mutant: SG_MUTANT_IMAGERES_NO_TOOL_ICONS (dlls/imageres/imageres.rc).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-imageresicon.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
unset DISPLAY WAYLAND_DISPLAY
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/imageresicon-probe.exe" "$HERE/imageresicon-probe.c" -lshell32 -luser32 \
    || { echo "FAIL  probe did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
out=$(timeout -s KILL 120 "$WINE" "$T/imageresicon-probe.exe" 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
for id in -99 -111 -116; do
    if printf '%s\n' "$out" | grep -qx "id $id: icon"; then echo "PASS  imageres $id has an icon"; else echo "FAIL  imageres $id has no icon"; RC=1; fi
done
printf '%s\n' "$out" | grep -qx "id -78: icon" && echo "PASS  the shield (-78) is still there" || { echo "FAIL  the shield (-78) is gone"; RC=1; }
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
