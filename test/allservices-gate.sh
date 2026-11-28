#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# "NT SERVICE\ALL SERVICES" (S-1-5-80-0) is an account Wine's LSA knows (patches/sg/8554): by name, by SID,
# and as a named trustee in an ACL. WiX's SecureObjects looked it up for MariaDB Server's service folder
# and the MSI stopped with 1603 ("failed to get sid for account: NT SERVICE\ALL SERVICES", 0x80070534).
# A name it does not know stays unknown.
#   WINE=/opt/wine-sg/bin/wine test/allservices-gate.sh
# Mutant: SG_MUTANT_NO_ALL_SERVICES (dlls/advapi32/security.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: needs mingw"; exit 77; }
T=$(mktemp -d /var/tmp/sg-allservices.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
unset DISPLAY WAYLAND_DISPLAY
cleanup() { "$(sg_wineserver)" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "${KEEP:-}" ] || rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O2 -o "$T/probe.exe" "$HERE/allservices-probe.c" -ladvapi32 || { fail "the probe did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
C="$WINEPREFIX/drive_c"
cp "$T/probe.exe" "$C/"
out=$( (cd "$C" && timeout -s KILL 120 "$WINE" 'C:\probe.exe' 2>/dev/null | tr -d '\r') )
has() { if printf '%s\n' "$out" | grep -qxF "$1"; then pass "$2"; else fail "$2: no '$1' in: $(printf '%s' "$out" | tr '\n' ' ')"; fi; }
has 'Name=1 S-1-5-80-0 NT SERVICE 5' 'LookupAccountName("NT SERVICE\ALL SERVICES") is S-1-5-80-0, a well-known group of NT SERVICE'
has 'Bare=1 S-1-5-80-0' '...also without its domain'
has 'Sid=1 ALL SERVICES NT SERVICE 5' 'LookupAccountSid(S-1-5-80-0) names it'
has 'Acl=0' 'SetEntriesInAcl takes it as a named trustee (WiX SecureObjects)'
has 'Other=0' 'a name it does not know in NT SERVICE stays unknown'
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
