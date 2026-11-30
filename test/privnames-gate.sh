#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# LookupPrivilegeValue and LookupPrivilegeName know privileges 31-36 as Windows numbers them
# (patches/sg/8160, i1152).
#
# Windows numbers six privileges after SeCreateGlobalPrivilege (30): SeTrustedCredManAccess 31,
# SeRelabel 32, SeIncreaseWorkingSet 33, SeTimeZone 34, SeCreateSymbolicLink 35 and
# SeDelegateSessionUserImpersonate 36. Wine's table ended at 30, so a program enabling
# SeTimeZonePrivilege before setting the time zone gave up at the lookup, and the name of 34 or
# 35 -- which the server already puts in tokens -- could not be shown. Names only: what a token
# holds is unchanged.
# Mutant: SG_MUTANT_PRIVILEGES_END_AT_30 (include/winternl.h, dlls/advapi32/security.c).
#   WINE=/opt/wine-sg/bin/wine test/privnames-gate.sh
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-privnames.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
cleanup() { "$(sg_wineserver)" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "${KEEP:-}" ] || rm -rf "$T"; }
trap cleanup EXIT INT TERM
"$MINGW" -O2 -o "$T/probe.exe" "$HERE/privnames-probe.c" -ladvapi32 || { fail "probe did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
out=$(timeout 60 "$WINE" "$T/probe.exe" 2>/dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
v() { printf '%s\n' "$out" | sed -n "s/^$1 //p"; }
ok=1
for i in 31 32 33 34 35 36; do [ "$(v value-$i)" = "1 $i" ] || ok=0; done
[ $ok = 1 ] && pass "LookupPrivilegeValue: SeTrustedCredManAccess 31 ... SeTimeZone 34, SeCreateSymbolicLink 35, SeDelegateSessionUserImpersonate 36" \
    || fail "LookupPrivilegeValue 31-36: $(for i in 31 32 33 34 35 36; do printf '%s; ' "$(v value-$i)"; done)"
[ "$(v name-34)" = "1 SeTimeZonePrivilege 19" ] && [ "$(v name-31)" = "1 SeTrustedCredManAccessPrivilege 31" ] \
    && [ "$(v name-36)" = "1 SeDelegateSessionUserImpersonatePrivilege 41" ] \
    && pass "LookupPrivilegeName gives their names (and the length without the terminator)" \
    || fail "LookupPrivilegeName: 31 '$(v name-31)' 34 '$(v name-34)' 36 '$(v name-36)'"
[ "$(v name-37)" = "0 1313" ] && pass "37 is no privilege: ERROR_NO_SUCH_PRIVILEGE" || fail "37: $(v name-37)"
[ "$(v value-a)" = "1 34" ] && [ "$(v name-a)" = "1 SeCreateSymbolicLinkPrivilege" ] \
    && pass "the A forms too, and names in any case" || fail "A forms: '$(v value-a)' '$(v name-a)'"
[ "$(v name-short)" = "0 122 42" ] && pass "a short buffer: ERROR_INSUFFICIENT_BUFFER and the size needed" \
    || fail "short buffer: $(v name-short)"
[ "$(v display)" = "1 Change the time zone" ] && pass "its display name: \"Change the time zone\"" || fail "display: $(v display)"
[ "$(v value-30)" = "1 30" ] && pass "the privileges up to 30 as before" || fail "30: $(v value-30)"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
