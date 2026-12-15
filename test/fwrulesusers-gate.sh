#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# shellcheck disable=SC2015  # pass/fail one-liners
# Programs' own firewall rules, Windows style (David 2026-12-14, ledger i1480): what an elevated
# program adds, disables or removes with netsh advfirewall (or INetFwPolicy2) takes effect in
# Stained Glass Firewall and stays in effect after wineserver writes the registry to disk (the
# rules are filed under ControlSet001: sg-session's sg-firewall reads them there), profile and
# all; an administrator who has not elevated (alice) and a standard user (bob) cannot add, change
# or remove one -- the FirewallRules key refuses them, as on Windows.
# It runs in a QA VM with the build installed (wine-sg, sg-session, sg-firewall running) and an
# account "alice" in sg-admins (the gate makes "bob" if missing).
#   SG_VM_SSH="ssh -i KEY -p 2617 root@127.0.0.1" test/fwrulesusers-gate.sh
# Skips (77) without SG_VM_SSH. Mutants: sg-session's FW_CCS_ONLY (bin/sg-firewall), wine-sg's
# SG_MUTANT_NETSH_SET_NOOP (programs/netsh/netsh.c).
set -u
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
[ -n "${SG_VM_SSH:-}" ] || { echo "SKIP: SG_VM_SSH not set (this gate runs in a QA VM)"; exit 77; }
vm() { $SG_VM_SSH "$@"; }
vm 'id bob >/dev/null 2>&1 || { useradd -m -s /bin/bash bob; getent group sgwine >/dev/null && adduser bob sgwine >/dev/null; }' ||
    { echo "FAIL  no ssh to the VM"; exit 1; }
netsh() {   # netsh ACCOUNT ARGS...
    a=$1; shift
    vm "cd /tmp && timeout 120 runuser -u $a -- env -i HOME=\$(getent passwd $a | cut -d: -f6) USER=$a \
PATH=/opt/wine-sg/bin:/usr/bin:/bin WINEPREFIX=/var/lib/stained-glass/prefix WINEDEBUG=-all \
WINEDLLOVERRIDES=winemenubuilder.exe=d /opt/wine-sg/bin/wine netsh $* 2>/dev/null | tr -d '\r'"
}
rule() { vm "grep -P '^rule\treg:SgGateRule\t' /run/stained-glass-firewall/status"; }
saved() {   # wait until wineserver has written system.reg after now (its save period is 30 s)
    t=$(vm 'date +%s'); i=0
    while [ $i -lt 50 ] && [ "$(vm 'stat -c %Y /var/lib/stained-glass/prefix/system.reg')" -le "$t" ]; do sleep 2; i=$((i + 1)); done
    sleep 3
}
netsh sgsystem advfirewall firewall delete rule name=SgGateRule >/dev/null
out=$(netsh sgsystem advfirewall firewall add rule name=SgGateRule dir=in action=allow protocol=TCP localport=8199 profile=private)
sleep 3
r=$(rule)
[ "$(printf '%s' "$r" | cut -f3-7)" = "$(printf '1\tallow\tprivate\ttcp\t8199')" ] && pass "elevated: add rule (Private only) is in force at once" || fail "add: $out / $r"
saved
r=$(rule)
[ "$(printf '%s' "$r" | cut -f3-7)" = "$(printf '1\tallow\tprivate\ttcp\t8199')" ] && pass "...and still once wineserver wrote system.reg (ControlSet001)" || fail "after the save: '$r'"
for u in alice bob; do
    o1=$(netsh "$u" advfirewall firewall add rule name=SgGateUser dir=in action=allow protocol=TCP localport=8198)
    o2=$(netsh "$u" advfirewall firewall set rule name=SgGateRule new enable=no)
    o3=$(netsh "$u" advfirewall firewall delete rule name=SgGateRule)
    case "$o1$o2$o3" in *Ok.*|*Updated*|*Deleted*) fail "$u: $o1 / $o2 / $o3" ;;
        *) printf '%s\n%s\n%s\n' "$o1" "$o2" "$o3" | grep -c 'requires elevation' | grep -qx 3 \
               && pass "$u (not elevated): add, set and delete are refused (requires elevation)" || fail "$u: $o1 / $o2 / $o3" ;; esac
done
sleep 3
[ -z "$(vm "grep -c 'reg:SgGateUser' /run/stained-glass-firewall/status | grep -v '^0$'")" ] && [ -n "$(rule)" ] \
    && pass "...and nothing changed in the firewall" || fail "a refused change reached the firewall"
out=$(netsh sgsystem advfirewall firewall set rule name=SgGateRule new enable=no profile=domain,private)
sleep 3
[ "$(rule | cut -f3,5)" = "$(printf '0\tdomain,private')" ] && pass "elevated: set rule ... enable=no profile=domain,private, in force" || fail "set: $out / $(rule)"
saved
[ "$(rule | cut -f3,5)" = "$(printf '0\tdomain,private')" ] && pass "...and still once system.reg was written" || fail "set after the save: '$(rule)'"
out=$(netsh sgsystem advfirewall firewall delete rule name=SgGateRule)
saved
[ -z "$(rule)" ] && pass "elevated: delete rule, gone for good" || fail "delete: $out / $(rule)"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
