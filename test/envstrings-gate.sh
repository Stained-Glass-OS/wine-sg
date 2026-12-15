#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# SetEnvironmentStringsW takes cmd.exe's own environment block (names that
# start with '=', "=C:=C:\dir") and cmd.exe's endlocal puts the saved block
# back with it, as Windows' cmd.exe does (8381, 8382). Clink, which Tabby
# starts in its cmd tabs, hooks SetEnvironmentStringsW in cmd's import table
# and printed "Unable to inject Clink" when it was not there.
#
#   WINE=/opt/wine-sg/bin/wine test/envstrings-gate.sh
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

T=$(mktemp -d /var/tmp/sg-envstrings.XXXXXX)
cleanup() {
    WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null
    sg_kill_prefix "$T/prefix" 2>/dev/null
    rm -rf "$T"
}
trap cleanup EXIT INT TERM

TMPDIR=/var/tmp "$MINGW" -O2 -o "$T/envstrings-probe.exe" "$HERE/envstrings-probe.c" || { fail "probe did not build"; exit 1; }
printf '@echo off\r\ncd /d C:\\windows\r\nset SGLOCAL=\r\nsetlocal\r\nset SGLOCAL=inner\r\ncd system32\r\nendlocal\r\necho endlocal_var=[%%SGLOCAL%%]\r\necho endlocal_dir=%%CD%%\r\n' >"$T/envstrings.cmd"

mkdir -p "$T/home" "$T/prefix"
export DISPLAY= HOME="$T/home" WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w

winpath=$(printf 'Z:%s' "$T" | sed 's|/|\\|g')
out=$(timeout -s KILL 120 "$WINE" "$T/envstrings-probe.exe" "$winpath" 2>/dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
check() {
    if printf '%s\n' "$out" | grep -Eq "^$1( |$)"; then pass "$2"
    else fail "$2 ($(printf '%s\n' "$out" | grep "^${1%%=*}=" || echo none))"; fi
}
check drive_block=1             "SetEnvironmentStringsW takes a block holding a drive's directory (=C:=C:\\windows)"
check drive_var=1               "and =C: reads back"
check plain_var=1               "the block's other variables are set"
check empty_name_refused=1      "a name that is only '=' is still refused (ERROR_INVALID_PARAMETER)"
check restored=1                "the process's own block (with its =C: entries) is taken back"
check cmd_imports=1             "cmd.exe imports SetEnvironmentStringsW (Clink hooks it: Tabby's cmd tabs)"
check 'endlocal_var=\[\]'       "endlocal: a variable set after setlocal is gone"
check 'endlocal_dir=C:\\windows' "endlocal: the directory is back"
check done=1                    "the probe ran to the end"
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
