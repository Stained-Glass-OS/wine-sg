#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Root certificates over the package's upgrade from the released Wine 10 to Wine 12 (patches/sg/0042), in a QA VM; run it
# before the upgrade and again once the VM has restarted on Wine 12:
#   SG_VM_SSH="ssh -i KEY -p PORT root@127.0.0.1" test/rootupgrade-vm-gate.sh before
#   SG_VM_SSH=...                                 test/rootupgrade-vm-gate.sh after
# before: SYSTEM adds a root to the machine's store, adds and removes another; the host (Debian) has a CA of its own that
# Wine imports; bob, a standard user, tries to write Wine 10's record and to plant a root. after: the administrator's
# root is kept and trusted for everyone, the removed one is not back, the host's CA, removed from the host meanwhile, is
# not trusted, nor is bob's; bob tries again, and it stays so after a restart of the Windows system.
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
[ -n "${SG_VM_SSH:-}" ] || { echo "SKIP: SG_VM_SSH not set (this gate runs in a QA VM)"; exit 77; }
for t in openssl x86_64-w64-mingw32-gcc; do command -v "$t" >/dev/null || { echo "SKIP: $t not installed"; exit 77; }; done
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
is() { [ "$2" = "$3" ] && pass "$1" || fail "$1: '$2', not '$3'"; }
vm() { $SG_VM_SSH "$@"; }
D=/srv/sg-rootupgrade-gate
P() {   # P USER ARGS...
    u=$1; shift
    vm "cd $D && timeout 180 runuser -u $u -- env -i HOME=\$(getent passwd $u | cut -d: -f6) USER=$u PATH=/opt/wine-sg/bin:/usr/bin:/bin \
WINEPREFIX=/var/lib/stained-glass/prefix WINEDEBUG=-all WINEDLLOVERRIDES=winemenubuilder.exe=d /opt/wine-sg/bin/wine ./probe.exe $* 2>/dev/null | tr -d '\r'"
}
KEPT="registry=1 trusted=1 imported=0" OUT="registry=0 trusted=0 imported=0"
case "${1:-}" in
before)
    T=$(mktemp -d /var/tmp/sg-rootupgrade-vm.XXXXXX); trap 'rm -rf "$T"' EXIT INT TERM
    TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -o "$T/probe.exe" "$HERE/rootupgrade-probe.c" -lcrypt32 -ladvapi32 -luser32 || { echo "FAIL  probe did not build"; exit 1; }
    vm "mkdir -p $D && chmod 755 $D" || { echo "FAIL  no ssh to the VM"; exit 1; }
    for c in admin removed host planted; do
        openssl req -x509 -newkey rsa:2048 -nodes -keyout "$T/key" -out "$T/$c.pem" -days 9 -subj "/CN=Stained Glass Gate $c" \
            -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign" 2>/dev/null
        openssl x509 -in "$T/$c.pem" -outform DER -out "$T/$c.der"; vm "cat > $D/$c.der" < "$T/$c.der"
    done
    vm "cat > $D/probe.exe" < "$T/probe.exe"; vm "chmod 755 $D/probe.exe; chmod 644 $D/*.der; id bob >/dev/null 2>&1 || { useradd -m -s /bin/bash bob; adduser bob sgwine >/dev/null; }"
    vm "cat > /usr/local/share/ca-certificates/sg-gate-host.crt; update-ca-certificates >/dev/null 2>&1" < "$T/host.pem"
    P sgsystem add admin.der >/dev/null; P sgsystem add removed.der >/dev/null; P sgsystem del removed.der >/dev/null
    out=$(P bob crypt planted.der); printf '%s\n' "$out" | sed 's/^/      /'
    is "bob, a standard user, cannot plant a root in the machine's store" "$(printf '%s\n' "$out" | grep '^planted')" "planted=0"
    is "Wine 10: the administrator's root is trusted" "$(P sgsystem state admin.der)" "admin.der $KEPT"
    is "... the host's CA too" "$(P sgsystem state host.der | sed 's/ imported.*//')" "host.der registry=1 trusted=1"
    is "... the removed one is not" "$(P sgsystem state removed.der)" "removed.der $OUT"
    vm "strings -el /var/lib/stained-glass/prefix/system.reg >/dev/null 2>&1; grep -c '^\"ImportedRootCerts\"' /var/lib/stained-glass/prefix/system.reg" | grep -q '^1$' && pass "Wine 10's record is in the registry" || fail "no ImportedRootCerts in system.reg (written at the server's next save?)"
    vm "rm /usr/local/share/ca-certificates/sg-gate-host.crt; update-ca-certificates --fresh >/dev/null 2>&1; sync"
    ;;
after)
    vm "/opt/wine-sg/bin/wine --version 2>/dev/null; dpkg-query -W -f '\${Version}\n' wine-sg" | sed 's/^/      /'
    check() {
        is "$1: the administrator's root is kept" "$(P sgsystem state admin.der)" "admin.der $KEPT"
        is "... and trusted for a standard user" "$(P bob state admin.der | sed 's/ registry=[01]//')" "admin.der trusted=1 imported=0"
        is "... the one an administrator removed is not back" "$(P sgsystem state removed.der)" "removed.der $OUT"
        is "... the CA the host has no more is gone" "$(P sgsystem state host.der)" "host.der $OUT"
        is "... bob's is trusted for nobody else" "$(P sgsystem state planted.der)" "planted.der $OUT"
    }
    check "after the upgrade"
    P bob crypt planted.der | sed 's/^/      /'
    vm "systemctl restart sg-wineserver; sleep 5"
    check "bob tried again, the Windows system restarted"
    P sgsystem del admin.der >/dev/null; vm "systemctl restart sg-wineserver; sleep 5"
    is "removed by an administrator: it stays removed" "$(P sgsystem state admin.der)" "admin.der $OUT"
    ;;
*) echo "usage: $0 before|after"; exit 2 ;;
esac
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
