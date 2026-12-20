#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# test/mxwriter-save-gate.sh in C (wine-sg 1480), for builds without cscript:
# saving formatted XML through MSXML's SAX reader and MXXMLWriter, the VB
# interfaces (Delphi's xmldoc: Meedio Configuration saving its settings). The
# writer's output set to a string is "write to a string"; indenting puts no
# line break inside an element's text and no second one after a comment.
# test/mxwriter-savec-probe.c, for MSXML 3 and 6.
#   WINE=/opt/wine-sg/bin/wine test/mxwriter-savec-gate.sh
# Mutants: SG_MUTANT_MXWRITER_NO_STRING_OUTPUT, SG_MUTANT_MXWRITER_COMMENT_BREAK (mxwriter.c).
# (On Wine 12 the reader gives VB handlers an empty namespace and the writer keeps an
# element's text unbroken upstream.)
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER=$(sg_wineserver)
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW missing"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
RC=0
pass() { echo "PASS  $*"; }
fail() { echo "FAIL  $*"; RC=1; }
T=$(mktemp -d /var/tmp/sg-mxwriterc.XXXXXX)
cleanup() { WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$T/prefix" 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O2 -municode -o "$T/probe.exe" "$HERE/mxwriter-savec-probe.c" -lole32 -loleaut32 -luuid ||
    { echo "FAIL  the probe did not build"; exit 1; }
mkdir -p "$T/prefix"
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;${WINEDLLOVERRIDES:-}" WINESERVER
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
rm -f "$WINEPREFIX/dosdevices/z:"
cp "$T/probe.exe" "$WINEPREFIX/drive_c/"
want='<?xml version="1.0" encoding="UTF-16" standalone="no"?>\n<a>\n	<b>x</b>\n	<!-- c -->\n</a>'
for v in 3.0 6.0; do
    out=$(cd "$WINEPREFIX/drive_c" && timeout -s KILL 120 "$WINE" probe.exe "$v" 2>/dev/null </dev/null | tr -d '\r')
    printf '%s\n' "$out" | sed 's/^/      /'
    printf '%s\n' "$out" | grep -qx "output = '': ok" && pass "MSXML $v: the writer's output set to a string" \
        || fail "MSXML $v: output = '': $(printf '%s\n' "$out" | grep "^output = ")"
    printf '%s\n' "$out" | grep -qx "parse: ok" && pass "MSXML $v: the reader feeds the writer through the VB interfaces" \
        || fail "MSXML $v: parse: $(printf '%s\n' "$out" | grep "^parse")"
    [ "$(printf '%s\n' "$out" | sed -n 's/^output: ok //p')" = "$want" ] \
        && pass "MSXML $v: indented as Windows writes it (no line break inside an element's text)" \
        || fail "MSXML $v: written: $(printf '%s\n' "$out" | sed -n 's/^output: //p')"
done
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
