#!/bin/bash
. "$(dirname "$0")/scratch-home.sh"
# Gate for wine-sg 8560: a block opened by "(" with a space (or tab) after it at the end of a line,
# inside another block, parses as on Windows. The lexer stripped the trailing blanks at a command
# start, landed on the line's terminator and read on past it into the line buffer's old contents:
# "Mismatch in parentheses" and nothing of the batch file ran. The VS Developer Command Prompt's
# vsdevcmd\core\msbuild.bat is written so, and MSBuild stayed off PATH.
#   WINE=... test/cmdparenspace-gate.sh
set -u
WINE=${WINE:-/opt/wine-sg/bin/wine}
WINESERVER=${WINESERVER:-$(dirname "$WINE")/wineserver}
[ -x "$WINESERVER" ] || WINESERVER=$(dirname "$WINE")/server/wineserver
W=$(mktemp -d /var/tmp/sg-cmdparenspace.XXXXXX)
fails=0
pass() { printf 'PASS %s\n' "$*"; }
fail() { printf 'FAIL %s\n' "$*"; fails=$((fails + 1)); }
cleanup() { set +e; WINEPREFIX=$W/prefix "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$W/prefix"; rm -rf "$W"; }
trap cleanup EXIT
export WINEPREFIX=$W/prefix WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
unset DISPLAY WAYLAND_DISPLAY
"$WINE" wineboot -i >/dev/null 2>&1
mkdir -p "$W/prefix/drive_c/work"
bat() { printf "$2" | sed 's/$/\r/' > "$W/prefix/drive_c/work/$1.bat"; }
run() { (cd "$W/prefix/drive_c/work" && timeout 60 "$WINE" cmd /c "$1.bat" 2>&1 | tr -d '\r'); }
# devtools1's repro of msbuild.bat's shape: nested if/else blocks, "( " at the line ends
bat nested '@echo off\nif exist "C:\\windows" (\n    if "A" == "B" ( \n        set "P=x"\n    ) else ( \n        set "P=y"\n    )\n) else (\n    echo no\n)\necho RESULT=%%P%%\n'
# only the inner if, no else
bat inner '@echo off\nif exist "C:\\windows" (\n    if "A" == "A" ( \n        set "Q=in"\n    )\n)\necho RESULT=%%Q%%\n'
# a tab after the parenthesis, a for loop's body inside a block
bat tab '@echo off\nif 1 == 1 (\n    for %%%%i in (a b) do (\t\n        call set "R=%%%%R%%%%%%%%i"\n    )\n)\necho RESULT=%%R%%\n'
# a long line before the short one, so the buffer's old contents hold a "(" past the terminator
bat stale '@echo off\nif 1 == 1 (\n    rem ((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((\n    if 2 == 2 ( \n        set "S=ok"\n    )\n)\necho RESULT=%%S%%\n'
# still a real mismatch when there is one
bat broken '@echo off\nif 1 == 1 (\n    if 2 == 2 ( \n        echo x\n)\necho RESULT=ran\n'
o=$(run nested); grep -qx 'RESULT=y' <<<"$o" && pass "nested if/else with '( '" || fail "nested if/else with '( ': $o"
o=$(run inner); grep -qx 'RESULT=in' <<<"$o" && pass "inner if with '( '" || fail "inner if with '( ': $o"
o=$(run tab); grep -qx 'RESULT=ab' <<<"$o" && pass "for body with '(<tab>'" || fail "for body with '(<tab>': $o"
o=$(run stale); grep -qx 'RESULT=ok' <<<"$o" && pass "after a longer line" || fail "after a longer line: $o"
o=$(run broken); grep -q 'RESULT=ran' <<<"$o" && fail "an unclosed block ran: $o" || pass "an unclosed block still does not run"
# the shape of vsdevcmd\core\msbuild.bat: the PATH it builds
mkdir -p "$W/prefix/drive_c/BT/MSBuild/Current/Bin/amd64"
bat msb '@echo off\nset "VSINSTALLDIR=C:\\BT\\"\nset "VSCMD_ARG_HOST_ARCH=x64"\nif exist "%%VSINSTALLDIR%%MSBuild\\Current\\Bin" ( \n    if "%%VSCMD_ARG_HOST_ARCH%%" == "x64" ( \n        set "__MSBUILD_PATH=%%VSINSTALLDIR%%MSBuild\\Current\\Bin\\amd64"\n    ) else ( \n        set "__MSBUILD_PATH=%%VSINSTALLDIR%%MSBuild\\Current\\Bin"\n    )\n)\nif "%%__MSBUILD_PATH%%" NEQ "" set "PATH=%%__MSBUILD_PATH%%;%%PATH%%"\necho %%PATH%%\n'
o=$(run msb); grep -q '^C:\\BT\\MSBuild\\Current\\Bin\\amd64;' <<<"$o" && pass "msbuild.bat's shape puts MSBuild on PATH" || fail "msbuild.bat shape: $o"
echo "cmdparenspace-gate: $fails failure(s)"
[ "$fails" = 0 ]
