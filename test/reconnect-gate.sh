#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A socket whose connection was refused connects again, and the new attempt reports its own
# FD_CONNECT (patches/sg/8561): MSYS2's dirmngr tries Tor's port 9050, then 9150 on the same socket
# and waited for ever for the second answer (the MSYS2 installer never finished). WSAEventSelect +
# WSAEnumNetworkEvents as cygwin polls, twice refused then an open port; select() twice refused
# (test/reconnect-probe.c). Loopback only, no display; run it under /var/tmp/sgwork/netns-run.sh on
# a shared machine.
#   WINE=/opt/wine-sg/bin/wine test/reconnect-gate.sh
# Mutant: SG_MUTANT_SOCK_RECONNECT_NO_EVENT (server sock.c).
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
T=$(mktemp -d /var/tmp/sg-reconnect.XXXXXX)
trap 'WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$T/prefix"; rm -rf "$T"' EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/probe.exe" "$HERE/reconnect-probe.c" -lws2_32 || { fail "probe did not build"; exit 1; }
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINESERVER WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
unset DISPLAY WAYLAND_DISPLAY
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
cp "$T/probe.exe" "$WINEPREFIX/drive_c/"
out=$(timeout -s KILL 120 "$WINE" 'C:\probe.exe' 2>/dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
check() {
    if printf '%s\n' "$out" | grep -Eq "^$1=1( |$)"; then pass "$2"
    else fail "$2 ($(printf '%s\n' "$out" | grep "^$1=" || echo none))"; fi
}
check event_first      "the first refused connect reports FD_CONNECT with WSAECONNREFUSED"
check event_second     "a second connect on the same socket reports its own FD_CONNECT (refused)"
check event_third_open "a third one to an open port reports FD_CONNECT without error and is accepted"
check select_second    "select() reports both refusals of a reused non-blocking socket"
check done             "the probe ran to the end"
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
