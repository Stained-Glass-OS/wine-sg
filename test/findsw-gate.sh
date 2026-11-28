#!/bin/bash
. "$(dirname "$0")/scratch-home.sh"
# find.exe's switches (patches/sg/8103), as Windows' find documents them: /V (lines without the
# string), /C (only the count), /N (line numbers), /I (any case), /OFF[LINE]; switches anywhere
# on the line; wildcards in file names; /?. Wine's find took no switch: "find /c /v """ (count
# lines), "find /i" and "tasklist | find /i "app.exe"" all said "FIND: Invalid switch".
# Mutant: SG_MUTANT_FIND_NOSWITCH (programs/find/find.c).
#   WINE=/opt/wine-sg/bin/wine test/findsw-gate.sh
set -u
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"; export WINESERVER
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-findsw.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
fails=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; fails=$((fails + 1)); }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
printf 'Apple pie\r\nbanana\r\n\r\nAPPLE juice\r\ncherry\r\n' > "$T/a.txt"
printf 'apple tart\r\nplum\r\n' > "$T/b.txt"
# runv CMDLINE: the line in a batch file (quotes reach find as typed), its stdout without CRs,
# then "el=" and find's exit code
runv() {
    printf '@echo off\r\n%s\r\necho el=%%errorlevel%%\r\n' "$1" > "$T/t.bat"
    (cd "$T" && timeout -s KILL 60 "$WINE" cmd /c t.bat </dev/null 2>/dev/null) | tr -d '\r'
}
check() { # NAME CMDLINE EXPECTED (lines joined by |)
    got=$(runv "$2" | paste -sd'|')
    [ "$got" = "$3" ] && pass "$1: $got" || fail "$1: got '$got', want '$3'"
}
check 'find /c /v "" counts every line (blank ones too)' 'type a.txt | find /c /v ""' '5|el=0'
check 'find /i matches any case' 'type a.txt | find /i "apple"' 'Apple pie|APPLE juice|el=0'
check 'find without /i is case-sensitive' 'type a.txt | find "apple"' 'el=1'
check 'find /v prints the lines without the string' 'type a.txt | find /v /i "apple"' 'banana||cherry|el=0'
check 'find /n numbers the lines' 'type a.txt | find /n "an"' '[2]banana|el=0'
check 'find /c counts matches' 'type a.txt | find /c /i "APPLE"' '2|el=0'
check 'find /c with no match counts 0 and fails' 'type a.txt | find /c "kiwi"' '0|el=1'
check 'a switch after the string' 'type a.txt | find "PIE" /I' 'Apple pie|el=0'
check 'find /off is accepted' 'type a.txt | find /off "cherry"' 'cherry|el=0'
check 'files: each file under its own header' 'find /i "apple" a.txt b.txt' '|---------- A.TXT|Apple pie|APPLE juice||---------- B.TXT|apple tart|el=0'
check 'files with /c: a count per file' 'find /c /i "apple" a.txt b.txt' '|---------- A.TXT: 2||---------- B.TXT: 1|el=0'
check 'wildcards in file names' 'find /c "plum" b.*' '|---------- B.TXT: 1|el=0'
check 'an unknown switch is refused' 'type a.txt | find /x "a"' 'FIND: Invalid switch|el=2'
got=$(runv 'find /?' | head -1)
[[ "$got" == FIND* ]] && pass "find /? prints its usage ($got)" || fail "find /?: $got"
echo "findsw-gate: $fails failure(s)"
[ "$fails" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
[ "$fails" = 0 ]
