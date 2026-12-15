#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# MsiEnumComponentsW asks for each index directly, as Windows does (8388):
# it walked every key before the index, so listing all components took
# quadratic time (Bulk Crap Uninstaller spent hours on 13,600 at start), and
# the second user's components were counted from where the first user's
# ended, so some were never listed. 3000 machine components and 3 for each of
# two users, all listed, within 10 seconds.
#
#   WINE=/opt/wine-sg/bin/wine test/msienum-gate.sh
#   WINESERVER=... when it is not beside $WINE (a build tree)
set -u
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }

command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW missing"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }

T=$(mktemp -d /var/tmp/sg-msienum.XXXXXX)
cleanup() {
    WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null
    sg_kill_prefix "$T/prefix" 2>/dev/null
    rm -rf "$T"
}
trap cleanup EXIT INT TERM

TMPDIR=/var/tmp "$MINGW" -O2 -o "$T/msienum-probe.exe" "$HERE/msienum-probe.c" -lmsi -ladvapi32 || { fail "probe did not build"; exit 1; }

mkdir -p "$T/home" "$T/prefix"
export DISPLAY= HOME="$T/home" WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w

out=$(timeout -s KILL 600 "$WINE" "$T/msienum-probe.exe" 2>/dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
check() {
    if printf '%s\n' "$out" | grep -Eq "^$1( |$)"; then pass "$2"
    else fail "$2 ($(printf '%s\n' "$out" | grep "^${1%%=*}=" || echo none))"; fi
}
check end=1          "the enumeration ends with ERROR_NO_MORE_ITEMS"
check all_listed=1   "every component written is listed"
check users_listed=1 "both users' components are listed"
check fast=1         "3000 components are listed within 10 seconds (each index asked for directly)"
check done=1                    "the probe ran to the end"
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
