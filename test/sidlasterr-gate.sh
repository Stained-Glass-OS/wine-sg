#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# ConvertStringSidToSid leaves the last error at ERROR_SUCCESS on success, as Windows does
# (patches/sg/8153, i1103).
#
# Node.js's MSI runs a custom action, GetLocalizedUserNames, that converts S-1-5-11 and looks up
# its localized name ("Authenticated Users") with WiX's ExitOnLastError after each call -- which
# reads GetLastError(), not the result. WiX's own logging left 2 from a GlobalFindAtom miss; on
# Windows the conversion sets ERROR_SUCCESS, here it kept the 2: "GetLocalizedUserNames: Failed to
# convert security identifier (0x80070002)" in the install log, and the AUTHENTICATED_USERS
# property for its folder's permission was never set (console1 2026-11-28).
# Mutant: SG_MUTANT_SID_KEEPS_LAST_ERROR (dlls/sechost/security.c).
#   WINE=/opt/wine-sg/bin/wine test/sidlasterr-gate.sh
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-sidlasterr.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
cleanup() { "$(sg_wineserver)" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "${KEEP:-}" ] || rm -rf "$T"; }
trap cleanup EXIT INT TERM
"$MINGW" -O2 -o "$T/probe.exe" "$HERE/sidlasterr-probe.c" -ladvapi32 || { fail "probe did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
out=$(timeout 60 "$WINE" "$T/probe.exe" 2>/dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
v() { printf '%s\n' "$out" | sed -n "s/^$1 //p"; }
[ "$(v atom-miss)" = 2 ] || echo "      (GlobalFindAtom miss left $(v atom-miss), not 2)"
[ "$(v convert-w)" = "1 0" ] && pass "ConvertStringSidToSidW leaves ERROR_SUCCESS (WiX's ExitOnLastError goes on)" \
    || fail "ConvertStringSidToSidW: $(v convert-w) (Node.js's MSI logs 0x80070002)"
[ "$(v convert-a)" = "1 0" ] && pass "and ConvertStringSidToSidA" || fail "ConvertStringSidToSidA: $(v convert-a)"
[ "$(v convert-bad)" = "0 1337" ] && pass "a bad SID still fails with ERROR_INVALID_SID" || fail "bad SID: $(v convert-bad)"
case "$(v lookup)" in "1 0 "?*) pass "and the lookup gives the name with ERROR_SUCCESS ($(v lookup | cut -d' ' -f3-))" ;;
*) fail "LookupAccountSidW: $(v lookup)" ;; esac
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
