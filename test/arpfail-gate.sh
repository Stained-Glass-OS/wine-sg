#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# shellcheck disable=SC2015  # pass/fail one-liners
# An address nothing answers ARP for is unreachable, not a neighbour at 00:00:00:00:00:00 (wine-sg
# 8460, ledger i1511): Angry IP Scanner's ARP pinger (SendARP) called every address of a subnet
# alive, MAC 00:00:00:00:00:00 "XEROX". Two network namespaces joined by a veth pair: this PC
# (10.77.0.1) and another computer (10.77.0.2); 10.77.0.9 is nobody. The probe runs in the first,
# as the calling user, against a prefix of its own.
#   WINE=/opt/wine-sg/bin/wine test/arpfail-gate.sh
# Needs root for the namespaces (sudo -n): exits 77 without it, or without ip.
# Mutants: SG_MUTANT_ARP_INCOMPLETE_STALE (nsiproxy ip.c), SG_MUTANT_ARP_GEN_FAILURE (iphlpapi entries.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW=x86_64-w64-mingw32-gcc
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v $MINGW >/dev/null || { echo "SKIP: $MINGW missing"; exit 77; }
if [ "$(id -u)" = 0 ]; then SUDO=""; else SUDO="sudo -n"; fi
$SUDO true 2>/dev/null || { echo "SKIP: needs root (sudo -n)"; exit 77; }
IP=$(PATH=/usr/sbin:/sbin:$PATH command -v ip) || { echo "SKIP: no ip"; exit 77; }
T=$(mktemp -d /var/tmp/sg-arpfail.XXXXXX)
chmod 755 "$T"
A=sgarpa$$
B=sgarpb$$
export WINEPREFIX="$T/pfx" WINEDEBUG=-all WINESERVER
export WINEDLLOVERRIDES="mscoree,mshtml=;$WINEDLLOVERRIDES"
unset DISPLAY XAUTHORITY WAYLAND_DISPLAY
# shellcheck disable=SC2317  # invoked via trap
cleanup() {
    "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"
    $SUDO "$IP" netns del "$A" 2>/dev/null; $SUDO "$IP" netns del "$B" 2>/dev/null
    rm -rf "$T"
}
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/probe.exe" "$HERE/arpfail-probe.c" -liphlpapi -lws2_32 2>"$T/cc.log" ||
    { cat "$T/cc.log"; echo "FAIL  probe did not build"; exit 1; }
$SUDO "$IP" netns add "$A" && $SUDO "$IP" netns add "$B" || { echo "SKIP: cannot make network namespaces"; exit 77; }
$SUDO "$IP" link add "aa$$" netns "$A" type veth peer name "ab$$" netns "$B" || { echo "SKIP: no veth"; exit 77; }
$SUDO "$IP" -n "$A" addr add 10.77.0.2/24 dev "aa$$"
$SUDO "$IP" -n "$B" addr add 10.77.0.1/24 dev "ab$$"
for n in "$A" "$B"; do $SUDO "$IP" -n "$n" link set lo up; done
$SUDO "$IP" -n "$A" link set "aa$$" up
$SUDO "$IP" -n "$B" link set "ab$$" up
# as the calling user, inside this PC's namespace, with the gate's environment
inb() { $SUDO "$IP" netns exec "$B" setpriv --reuid="$(id -u)" --regid="$(id -g)" --init-groups env "$@"; }
mkdir -p "$WINEPREFIX"
inb HOME="$HOME" PATH="$PATH" WINEPREFIX="$WINEPREFIX" WINESERVER="$WINESERVER" WINEDEBUG=-all \
    WINEDLLOVERRIDES="$WINEDLLOVERRIDES" XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-}" \
    sh -c 'timeout -s KILL 300 "$0" wineboot -i >/dev/null 2>&1; "$1" -w' "$WINE" "$WINESERVER"
cp "$T/probe.exe" "$WINEPREFIX/drive_c/probe.exe"
# the kernel's neighbour table first: the other computer answered, 10.77.0.9 did not (FAILED)
$SUDO "$IP" netns exec "$B" ping -c 1 -W 1 10.77.0.2 >/dev/null 2>&1
$SUDO "$IP" netns exec "$B" ping -c 1 -W 3 10.77.0.9 >/dev/null 2>&1
inb HOME="$HOME" PATH="$PATH" WINEPREFIX="$WINEPREFIX" WINESERVER="$WINESERVER" WINEDEBUG=-all \
    WINEDLLOVERRIDES="$WINEDLLOVERRIDES" XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-}" \
    timeout -s KILL 120 "$WINE" 'C:\probe.exe' 10.77.0.2 10.77.0.9 > "$T/out" 2>&1
tr -d "\r" < "$T/out"; $SUDO "$IP" netns exec "$B" cat /proc/net/arp
inb "$WINESERVER" -k 2>/dev/null
grep -q '^RESULT: PASS' "$T/out" && exit 0
grep -q '^RESULT: FAIL' "$T/out" && exit 1
echo "FAIL  the probe did not finish"; exit 1
