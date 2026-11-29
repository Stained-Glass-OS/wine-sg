#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# tzutil.exe and getmac.exe, as Windows ships them (patches/sg/8154).
#
# Scripts read the time zone with "tzutil /g" and set it with "tzutil /s ID", and read MAC
# addresses with "getmac /fo csv /nh"; Wine had neither (console1 2026-11-28: missing console
# programs). tzutil: /g prints the ID with no line end, /l the display names and IDs in UTC offset
# order, /s goes to sg-admind (a stand-in spool here: SG_ADMIN_SPOOL, never the machine's) as
# "timezone IANA-name", an unknown ID fails with 2. getmac: each adapter of this network namespace
# (ip link: Ethernet-type, not loopback) with its MAC as XX-XX-XX-XX-XX-XX, the transport
# name or "Media disconnected"; TABLE/CSV/LIST, /NH refused with LIST. Run inside a namespace
# with adapters for the MAC lines (the netns harness has only loopback: then only the formats).
# Mutants: SG_MUTANT_GETMAC_COLONS (programs/getmac), SG_MUTANT_TZUTIL_G_NEWLINE (programs/tzutil).
#   WINE=/opt/wine-sg/bin/wine test/tzgetmac-gate.sh
set -u
WINE="${WINE:-/opt/wine-sg/bin/wine}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-tzgetmac.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
export SG_ADMIN_SPOOL="$T/spool"
mkdir -p "$T/spool/requests" "$T/spool/replies"
RESP=
cleanup() { [ -n "$RESP" ] && kill "$RESP" 2>/dev/null; "$(sg_wineserver)" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "${KEEP:-}" ] || rm -rf "$T"; }
trap cleanup EXIT INT TERM
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
w() { timeout 60 "$WINE" "$@" 2>/dev/null; }

# tzutil
g=$(w tzutil /g | od -An -c | tr -d ' \n')
id=$(w tzutil /g)
w tzutil /l | tr -d '\r' > "$T/list"
if [ -n "$id" ] && grep -qxF "$id" "$T/list" && ! printf '%s' "$g" | grep -q '\\n$'; then
    pass "tzutil /g prints the current ID ($id), with no line end, as Windows'"
else fail "tzutil /g: '$id' ($g)"; fi
head -2 "$T/list" | tr '\n' '|' | grep -qxF '(UTC-12:00) International Date Line West|Dateline Standard Time|' \
    && grep -qx 'Tokyo Standard Time' "$T/list" && [ "$(sed -n 3p "$T/list")" = "" ] \
    && pass "tzutil /l: display name, ID, a blank line, from UTC-12 on" || fail "tzutil /l: $(head -4 "$T/list" | tr '\n' '|')"
( while :; do for f in "$T"/spool/requests/*.req; do [ -f "$f" ] || continue
      b=${f##*/}; cp "$f" "$T/last.req"; printf 'OK\n' > "$T/spool/replies/${b%.req}.rep"; rm -f "$f"; done; sleep 0.2; done ) &
RESP=$!
w tzutil /s "Tokyo Standard Time" > "$T/set.out"; rc=$?
[ "$rc" = 0 ] && [ "$(tr '\n' ' ' < "$T/last.req" 2>/dev/null)" = "timezone Asia/Tokyo " ] \
    && pass "tzutil /s \"Tokyo Standard Time\" asks sg-admind for Asia/Tokyo" \
    || fail "tzutil /s: rc $rc, request '$(cat "$T/last.req" 2>/dev/null)', $(cat "$T/set.out")"
w tzutil /s "No Such Zone Time" > /dev/null; rc=$?
[ "$rc" = 2 ] && pass "an unknown ID fails (2)" || fail "unknown ID: rc $rc"
w tzutil /q > /dev/null; rc=$?
[ "$rc" = 87 ] && pass "a bad switch fails with usage (87)" || fail "bad switch: rc $rc"

# getmac
w getmac /fo csv /nh | tr -d '\r' > "$T/csv"
w getmac | tr -d '\r' > "$T/table"
n=0; bad=
for mac in $(ip -o link show 2>/dev/null | sed -n 's/.* link\/ether \([0-9a-f:]*\) .*/\1/p' | tr 'a-f:' 'A-F-'); do
    [ "$mac" = "00-00-00-00-00-00" ] && continue
    n=$((n + 1))
    grep -q "^\"$mac\",\"" "$T/csv" || bad="$bad $mac"
done
if [ "$n" -gt 0 ]; then
    [ -z "$bad" ] && pass "getmac /fo csv /nh lists this namespace's $n adapter(s) as XX-XX-XX-XX-XX-XX" \
        || fail "getmac misses or misprints:$bad -- $(tr '\n' ' ' < "$T/csv")"
    grep -q '"\\Device\\Tcpip_{[0-9A-F-]*}"\|"Media disconnected"' "$T/csv" && pass "with the transport name or Media disconnected" \
        || fail "transport column: $(head -2 "$T/csv" | tr '\n' ' ')"
else
    grep -q 'No network adapters found' "$T/table" && pass "getmac with no adapters says so (no MAC lines to check here)" \
        || fail "getmac with no adapters: $(tr '\n' ' ' < "$T/table")"
fi
[ "$(sed -n 2p "$T/table" | cut -c1-36)" = "Physical Address    Transport Name" ] && sed -n 3p "$T/table" | grep -q '^=================== =' \
    || [ "$n" = 0 ] && pass "getmac's table: the header and its rule as Windows prints them" || fail "table: $(head -3 "$T/table" | tr '\n' '|')"
w getmac /nh /fo list > /dev/null; rc=$?
[ "$rc" = 1 ] && pass "/NH with LIST is refused" || fail "/nh /fo list: rc $rc"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
