#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# IcmpSendEcho2Ex completed through the caller's event, no APC (8384): the
# request's IO_STATUS_BLOCK goes at the end of the caller's reply buffer, as on
# Windows, instead of memory freed on return that the completion then wrote
# into (WinMTR crashed on its first hop: a heap pointer's low half zeroed).
# 64- and 32-bit, an echo to 127.0.0.1 in a network namespace of its own
# (unshare -rn) whose ping_group_range lets the user send ICMP.
#
#   WINE=/opt/wine-sg/bin/wine test/icmpevent-gate.sh
#   WINESERVER=... when it is not beside $WINE (a build tree)
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
export WINE WINESERVER

if [ -z "${SG_ICMPEV_INNER:-}" ]; then
    for need in unshare ip x86_64-w64-mingw32-gcc i686-w64-mingw32-gcc; do
        command -v "$need" >/dev/null || { echo "SKIP: $need missing"; exit 77; }
    done
    [ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
    unshare -rn true 2>/dev/null || { echo "SKIP: no unprivileged network namespace"; exit 77; }
    SG_ICMPEV_INNER=1 exec unshare -rn "$0" "$@"
fi

RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }

T=$(mktemp -d /var/tmp/sg-icmpev.XXXXXX)
trap 'WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$T/prefix" 2>/dev/null; rm -rf "$T"' EXIT INT TERM

ip link set lo up
echo "0 2147483647" > /proc/sys/net/ipv4/ping_group_range 2>/dev/null

for a in 64:x86_64 32:i686; do
    bits=${a%%:*}; cc=${a##*:}-w64-mingw32-gcc
    TMPDIR=/var/tmp "$cc" -O2 -o "$T/icmpev$bits.exe" "$HERE/icmpevent-probe.c" -liphlpapi -lws2_32 ||
        { echo "FAIL  the $bits-bit probe did not build"; exit 1; }
done

mkdir -p "$T/home" "$T/prefix"
export DISPLAY= HOME="$T/home" WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w

for bits in 64 32; do
    out=$(timeout -s KILL 120 "$WINE" "$T/icmpev$bits.exe" 2>/dev/null | tr -d '\r')
    printf '%s\n' "$out" | sed "s/^/      $bits: /"
    check() {
        if printf '%s\n' "$out" | grep -Eq "^$1=1( |$)"; then pass "$bits-bit: $2"
        else fail "$bits-bit: $2 ($(printf '%s\n' "$out" | grep "^$1=" || echo none))"; fi
    }
    check pending           "with an event and no APC the request is pending (ERROR_IO_PENDING)"
    check parsed            "the event comes and the reply parses (one IP_SUCCESS reply)"
    check iosb_in_reply     "its IO_STATUS_BLOCK is at the end of the reply buffer (success, the reply's length)"
    check nothing_past_reply "nothing is written past the reply buffer"
    check heap_ok           "the heap is sound after three such pings"
    check done              "the probe ran to the end"
done
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
