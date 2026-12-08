#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# ScriptStringAnalyse places the glyphs at the widths the caller asks for (piDx) (patches/sg/8350, ledger
# i1450). mintty -- Git Bash's terminal -- passes its cell width for every character; Wine ignored it, and
# a bold run (Lucida Console has no bold face: the synthesized one is a pixel wider) ran on past its cells,
# the last characters cut off: "HEAD -> master" read "HEAL -> maste:". test/uspdx-probe.c.
#   WINE=/opt/wine-sg/bin/wine test/uspdx-gate.sh
# Mutant: SG_MUTANT_USP_IGNORE_DX (dlls/gdi32/uniscribe/usp10.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-uspdx.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
unset DISPLAY WAYLAND_DISPLAY
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/uspdx-probe.exe" "$HERE/uspdx-probe.c" -lusp10 -lgdi32 \
    || { echo "FAIL  probe did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
out=$(timeout -s KILL 120 "$WINE" "$T/uspdx-probe.exe" 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$out"
printf '%s\n' "$out" | grep -qx 'RESULT: PASS' && exit 0
printf '%s\n' "$out" | grep -q '^RESULT:' || echo "RESULT: FAIL"
exit 1
