#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# GetTokenInformation's claim and device-group classes (8387): a token of
# this machine's own logon has no user or device claims and no device groups,
# each an empty list, as .NET's WindowsIdentity.Claims expects. Wine answered
# ERROR_INVALID_FUNCTION: Bulk Crap Uninstaller stopped at start with a
# SecurityException ("Invalid function").
#
#   WINE=/opt/wine-sg/bin/wine test/tokenclaims-gate.sh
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

T=$(mktemp -d /var/tmp/sg-tokenclaims.XXXXXX)
cleanup() {
    WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null
    sg_kill_prefix "$T/prefix" 2>/dev/null
    rm -rf "$T"
}
trap cleanup EXIT INT TERM

TMPDIR=/var/tmp "$MINGW" -O2 -o "$T/tokenclaims-probe.exe" "$HERE/tokenclaims-probe.c" || { fail "probe did not build"; exit 1; }

mkdir -p "$T/home" "$T/prefix"
export DISPLAY= HOME="$T/home" WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w

out=$(timeout -s KILL 120 "$WINE" "$T/tokenclaims-probe.exe" 2>/dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
check() {
    if printf '%s\n' "$out" | grep -Eq "^$1( |$)"; then pass "$2"
    else fail "$2 ($(printf '%s\n' "$out" | grep "^${1%%=*}=" || echo none))"; fi
}
check userclaims_size=1 "TokenUserClaimAttributes: a size query says how big (ERROR_INSUFFICIENT_BUFFER)"
check userclaims_empty=1 "TokenUserClaimAttributes: an empty list"
check deviceclaims_size=1 "TokenDeviceClaimAttributes: a size query says how big (ERROR_INSUFFICIENT_BUFFER)"
check deviceclaims_empty=1 "TokenDeviceClaimAttributes: an empty list"
check devicegroups_size=1 "TokenDeviceGroups: a size query says how big (ERROR_INSUFFICIENT_BUFFER)"
check devicegroups_empty=1 "TokenDeviceGroups: an empty list"
check restricteddevicegroups_size=1 "TokenRestrictedDeviceGroups: a size query says how big (ERROR_INSUFFICIENT_BUFFER)"
check restricteddevicegroups_empty=1 "TokenRestrictedDeviceGroups: an empty list"
check done=1                    "the probe ran to the end"
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
