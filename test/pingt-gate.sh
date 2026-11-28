#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# ping (patches/sg/8104; test/pingt-probe.c): -t pings until Ctrl+C (statistics, "Control-C"), Ctrl+Break
# shows the statistics and goes on, the exit code says whether a reply came, -i/-a are taken, and
# a literal address is not repeated in brackets. Wine had no -t and always exited 0.
# Mutant: SG_MUTANT_PING_NO_T (programs/ping/ping_main.c).
#   WINE=/opt/wine-sg/bin/wine test/pingt-gate.sh
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"; export WINESERVER
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-pingt.XXXXXX)
P=pingt-probe; LIBS=""
export WINEPREFIX="$T/prefix" WINEDEBUG=${GATE_DEBUG:--all} WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O2 -o "$T/$P.exe" "$HERE/$P.c" $LIBS 2>"$T/cc.log" ||
    { cat "$T/cc.log"; echo "FAIL  the probe did not build"; echo "RESULT: FAIL"; exit 1; }
command -v i686-w64-mingw32-gcc >/dev/null &&
    TMPDIR=/var/tmp i686-w64-mingw32-gcc -O2 -o "$T/${P}32.exe" "$HERE/$P.c" $LIBS 2>>"$T/cc.log"
mkdir -p "$WINEPREFIX"
unset WAYLAND_DISPLAY DISPLAY
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
# ICMP echo sockets need the gate's group in net.ipv4.ping_group_range (a fresh network
# namespace allows none): without them the replies are not checked, the rest is
ICMP=noicmp
read lo hi < /proc/sys/net/ipv4/ping_group_range 2>/dev/null &&
    [ "$(id -g)" -ge "$lo" ] 2>/dev/null && [ "$(id -g)" -le "$hi" ] && ICMP=
rc=0
for p in $P ${P}32; do
    [ -f "$T/$p.exe" ] || continue
    echo "== $p"
    (cd "$T" && timeout -s KILL 120 "$WINE" "$T/$p.exe" $ICMP </dev/null 2>/dev/null) | tr -d '\r' > "$T/$p.out"
    cat "$T/$p.out"
    grep -qx 'RESULT: PASS' "$T/$p.out" || rc=1
done
[ $rc = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $rc
