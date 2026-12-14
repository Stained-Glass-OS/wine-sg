#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Every thread of the multithreaded apartment is in one COM context, as on Windows (GitHub #38):
# CoGetContextToken is the same on all of them (a thread in the implicit MTA too), an STA's thread
# has its own, and inside ContextCallback into an MTA thread's context the current token is that
# context's. With a token per thread, C#/WinRT releasing an object made on another MTA thread
# entered its context and, still seeing another token, entered it again for ever: ShareX's
# finalizer overflowed its stack when a GIF recording was stopped.
#
#   WINE=/opt/wine-sg/bin/wine test/mtactx-gate.sh
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: needs mingw"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-mtactx.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER DISPLAY=
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "${KEEP:-}" ] || rm -rf "$T"' EXIT INT TERM
x86_64-w64-mingw32-gcc -O2 -o "$T/probe.exe" "$HERE/mtactx-probe.c" -lole32 -luuid || { fail "probe did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
out=$(timeout -s KILL 60 "$WINE" "$T/probe.exe" 2>/dev/null | tr -d '\r')
echo "      $out"
case "$out" in *mta_same=1*) pass "two MTA threads: one context token" ;; *) fail "two MTA threads: $out" ;; esac
case "$out" in *sta_other=1*) pass "an STA thread: a context of its own" ;; *) fail "STA: $out" ;; esac
case "$out" in *implicit_same=1*) pass "a thread in the implicit MTA: the MTA's context" ;; *) fail "implicit MTA: $out" ;; esac
case "$out" in *inside=1*) pass "inside ContextCallback into the MTA's context: its token" ;; *) fail "inside ContextCallback: $out" ;; esac
echo
[ "$RC" -eq 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
