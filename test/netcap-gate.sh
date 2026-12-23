#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# shellcheck disable=SC2015  # pass/fail one-liners
# Packet capture as Npcap's administrators-only mode has it (David 2026-12-14, ledger i1517: "match
# Npcap's admin only"; wine-sg 8464, sg-session's sg-netcap):
#   - SYSTEM (elevated programs run as SYSTEM) captures on the VM's interface through wpcap -- the
#     way dumpcap opens an adapter: pcap_create, promiscuous, a read timeout, pcap_activate -- and a
#     filter ("udp port 9") keeps only what it asks for; the read timeout and non-blocking mode come
#     back empty, as Npcap's; pcap_stats counts what came;
#   - an administrator who has not elevated (alice) and a standard user (bob) are refused at
#     pcap_activate with Npcap's words: "Error opening adapter: Access is denied.";
#   - sg-netcap itself refuses everyone but SYSTEM; it is the only program with cap_net_raw (not
#     wine, not wineserver), and no sg-netcap is left once a capture is closed.
# It runs in a QA VM with the build installed (wine-sg, sg-session) and an account "alice" in
# sg-admins (the gate makes "bob" if missing); it sends UDP to the gateway's port 9 itself.
#   SG_VM_SSH="ssh -i KEY -p 2617 root@127.0.0.1" test/netcap-gate.sh [IFACE]
# Skips (77) without SG_VM_SSH or mingw. Mutants: SG_MUTANT_NETCAP_EVERYONE, SG_MUTANT_NETCAP_LIBPCAP_FILTER
# (wpcap unixlib.c),
# SG_MUTANT_NETCAP_ANYONE (sg-session capture/sg-netcap.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
[ -n "${SG_VM_SSH:-}" ] || { echo "SKIP: SG_VM_SSH not set (this gate runs in a QA VM)"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: mingw not installed"; exit 77; }
T=$(mktemp -d /var/tmp/sg-netcap.XXXXXX)
trap 'rm -rf "$T"' EXIT INT TERM
vm() { $SG_VM_SSH "$@"; }
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O2 -o "$T/p64.exe" "$HERE/netcap-probe.c" || { echo "FAIL  probe did not build"; exit 1; }
vm 'mkdir -p /srv/sg-netcap-gate && chmod 755 /srv/sg-netcap-gate' || { echo "FAIL  no ssh to the VM"; exit 1; }
vm 'cat > /srv/sg-netcap-gate/p64.exe' < "$T/p64.exe"
vm 'chmod 755 /srv/sg-netcap-gate/p64.exe; id bob >/dev/null 2>&1 || { useradd -m -s /bin/bash bob; getent group sgwine >/dev/null && adduser bob sgwine >/dev/null; }'
IFACE=${1:-$(vm "ip -o route show default | awk '{print \$5; exit}'")}
GW=$(vm "ip -o route show default | awk '{print \$3; exit}'")
# UDP to the gateway's port 9 (discard) for a minute: something to capture
vm "nohup python3 -c 'import socket,time
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
for i in range(400): s.sendto(b\"sg-netcap-gate\",(\"$GW\",9)); time.sleep(0.15)' >/dev/null 2>&1 &"
# ...and traffic the filter does not keep, between those packets (UDP to port 13, every 10 ms): a
# non-blocking read with only such packets come back empty at once, as Npcap's -- libpcap's own filter
# on sg-netcap's stream read on to the next packet it kept (up to 150 ms), wine-sg 8464
vm "nohup python3 -c 'import socket,time
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
for i in range(6000): s.sendto(b\"sg-netcap-noise\",(\"$GW\",13)); time.sleep(0.01)' >/dev/null 2>&1 &"
probe() {   # probe ACCOUNT
    vm "cd /tmp && timeout 120 runuser -u $1 -- env -i HOME=\$(getent passwd $1 | cut -d: -f6) USER=$1 \
PATH=/opt/wine-sg/bin:/usr/bin:/bin WINEPREFIX=/var/lib/stained-glass/prefix WINEDEBUG=-all \
WINEDLLOVERRIDES=winemenubuilder.exe=d /opt/wine-sg/bin/wine /srv/sg-netcap-gate/p64.exe $IFACE 3 2>/dev/null | tr -d '\r'"
}
out=$(probe sgsystem)
printf '%s\n' "$out" | sed 's/^/      sgsystem: /'
printf '%s\n' "$out" | grep -qx 'activate=0' && pass "SYSTEM (elevated): the adapter opens ($IFACE)" || fail "SYSTEM: the adapter does not open"
printf '%s\n' "$out" | grep -qx 'packets=3' && ! printf '%s\n' "$out" | grep -q 'not udp port 9' \
    && pass "...and captures, through the filter (3 packets, udp port 9)" || fail "SYSTEM: capture: $out"
printf '%s\n' "$out" | grep -qx 'nonblock=0/1' && pass "...non-blocking reads come back empty at once" || fail "SYSTEM: non-blocking"
ms=$(printf '%s\n' "$out" | sed -n 's/^nonblockslowest=//p')
[ -n "$ms" ] && [ "$ms" -lt 60 ] && pass "...even with packets the filter does not keep coming (slowest read ${ms} ms)" \
    || fail "SYSTEM: a non-blocking read waited ${ms:-?} ms (for the next packet the filter keeps)"
printf '%s\n' "$out" | grep -q '^stats=0/1 ' && pass "...pcap_stats counts what came" || fail "SYSTEM: stats"
sleep 1
[ -z "$(vm 'pgrep -x sg-netcap')" ] && pass "no sg-netcap left once the capture closed" || fail "sg-netcap still runs after pcap_close"
for u in alice bob; do
    out=$(probe "$u")
    printf '%s\n' "$out" | grep -qx 'activate=-8' && printf '%s\n' "$out" | grep -q '^err=Error opening adapter: Access is denied' \
        && pass "$u (not elevated): refused at pcap_activate, in Npcap's words" || fail "$u: $out"
done
err=$(vm "runuser -u alice -- /usr/libexec/stained-glass/sg-netcap capture $IFACE 64 0 2>&1 >/dev/null | head -c 300")
case "$err" in *"refused: only the SYSTEM account"*) pass "sg-netcap refuses alice itself" ;; *) fail "sg-netcap as alice: $err" ;; esac
caps=$(vm 'getcap -r /opt/wine-sg 2>/dev/null; getcap /usr/libexec/stained-glass/sg-netcap 2>/dev/null')
[ "$caps" = "/usr/libexec/stained-glass/sg-netcap cap_net_raw=ep" ] && pass "cap_net_raw is sg-netcap's alone (nothing under /opt/wine-sg)" \
    || fail "capabilities: $caps"
vm 'rm -rf /srv/sg-netcap-gate'
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
