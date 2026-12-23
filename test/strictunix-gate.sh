#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Strict handle checks raise only for the program's own system calls (patches/sg/8310; ledger
# i1390). ntdll's check_invalid_handle (1705) raised STATUS_INVALID_HANDLE also when a unix
# library's Nt call failed -- winepulse's timer loop signalling an event the program had closed
# (Chrome's sandboxed audio service, i0857). Windows never raises for its own components'
# handle use.
#
# Wine 12: the audio drivers are pure unix libraries and a stream's timer loop is a Wine system
# thread (no TEB, no syscall frame). test/strictunix-probe.c, with ProcessStrictHandleCheckPolicy
# on: the program's own SetEvent and CloseHandle of bad handles raise; an ALSA stream (null device)
# given a bad event handle through the unix interface signals it from its timer loop, and that
# raises nothing in the program and does not crash the process.
#
#   WINE=/opt/wine-sg/bin/wine test/strictunix-gate.sh
#   WINESERVER=... when it is not beside $WINE (a build tree)
# Mutant: SG_MUTANT_STRICT_SYSTHREAD_RAISES (ntdll/unix/server.c). Skips (77) without mingw or
# winealsa's unix library (libasound); no sound server or card is needed (ALSA's null device).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: x86_64-w64-mingw32-gcc not installed"; exit 77; }
T=$(mktemp -d /var/tmp/sg-strictunix.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -o "$T/strictunix-probe.exe" "$HERE/strictunix-probe.c" \
    || { echo "FAIL  probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
out=$(timeout -s KILL 120 env DISPLAY= "$WINE" "$T/strictunix-probe.exe" 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$out"
case "$out" in SKIP*) exit 77 ;; esac
printf '%s\n' "$out" | grep -qx 'RESULT: PASS' && exit 0
printf '%s\n' "$out" | grep -q '^RESULT:' || echo "FAIL  the probe died before its result (the process crashed: a raise on a system thread, or on the way back from a unix call)"
echo "RESULT: FAIL"
exit 1
