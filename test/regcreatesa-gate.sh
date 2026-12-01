#!/bin/bash
. "$(dirname "$0")/scratch-home.sh"
# RegCreateKeyEx applies its security attributes to the key it creates, as on Windows
# (patches/sg/8620; ledger i1232): kernelbase passed no descriptor to NtCreateKey, so a key an
# installer created with its own descriptor got the creator's defaults instead. In a shared prefix
# (SYSTEM = SG_SYSTEM, default sgsystem; a standard user SG_USER1, default sgtest1; both in SG_GROUP,
# default sgwine), test/regcreatesa-probe.c:
#  1. the user creates HKCU\Software\SgSaTest\Own with "SYSTEM full, interactive users read": that
#     is its DACL, the handle is inheritable (bInheritHandle), and the user may not write it
#  2. created again with another descriptor: opened, the descriptor is not changed
#  3. three levels at once: the last one has the descriptor, the ones on the way keep the defaults
#  4. an owner the caller may not name (SYSTEM, for the user) is refused with ERROR_INVALID_OWNER and
#     nothing is created; its own SID is accepted -- as Windows' SeAssignSecurity checks
#  5. a SACL without SeSecurityPrivilege: ERROR_PRIVILEGE_NOT_HELD, nothing created
#  6. SYSTEM creates HKLM keys with descriptors: "Users full" lets the user write (Steam-style
#     installers), "SYSTEM only" keeps the user from reading -- the machine default would let it
#  7. nothing is widened: the user still cannot create a key under SYSTEM's HKLM key, whatever
#     descriptor it asks for (SgSaTest, made on the way to SYSTEM's Shared, kept the machine default)
# Exit 77 without the accounts or passwordless sudo.
# Mutants: SG_MUTANT_REGCREATE_SA_IGNORED (kernelbase/registry.c): 1, 3, 4, 6 fail;
#          SG_MUTANT_REGCREATE_ANY_OWNER (server/registry.c): 4, 5 fail.
#   WINE=... WINESERVER=... test/regcreatesa-gate.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
WINE=${WINE:-/opt/wine-sg/bin/wine}
WINESERVER=${WINESERVER:-$(sg_wineserver)}
SG_SYSTEM=${SG_SYSTEM:-sgsystem}
SG_USER1=${SG_USER1:-sgtest1}
SG_GROUP=${SG_GROUP:-sgwine}
MINGW=${MINGW:-x86_64-w64-mingw32-gcc}
fails=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; fails=$((fails + 1)); }
for u in "$SG_SYSTEM" "$SG_USER1"; do
    id "$u" >/dev/null 2>&1 && sudo -n -u "$u" true 2>/dev/null || { echo "SKIP: no $u or no sudo"; exit 77; }
done
command -v "$MINGW" >/dev/null || { echo "SKIP: no mingw"; exit 77; }
W=$(mktemp -d /var/tmp/sg-regcreatesa.XXXXXX)
chmod 755 "$W"
PFX=$W/prefix
as() {
    local u=$1 ws=; shift
    [ "$u" = "$SG_SYSTEM" ] && ws='__wineservice_winstation\Default'
    sudo -n -u "$u" env ${ws:+SG_WINSTATION="$ws"} WINEPREFIX="$PFX" WINESERVER="$WINESERVER" WINEDEBUG=-all \
        WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" HOME="$W/home-$u" DISPLAY= "$@"
}
cleanup() {
    set +e
    as "$SG_SYSTEM" "$WINESERVER" -k 2>/dev/null
    sleep 1
    for p in $(sudo -n grep -l "WINEPREFIX=$PFX" /proc/[0-9]*/environ 2>/dev/null | cut -d/ -f3); do sudo -n kill -9 "$p" 2>/dev/null; done
    [ -n "${KEEP:-}" ] || sudo -n rm -rf "$W"
}
trap cleanup EXIT
"$MINGW" -O1 -municode -o "$W/probe.exe" "$HERE/regcreatesa-probe.c" -ladvapi32 || { echo "FAIL build"; exit 1; }
chmod 755 "$W/probe.exe"
for u in "$SG_SYSTEM" "$SG_USER1"; do sudo -n install -d -o "$u" -m 700 "$W/home-$u"; done
sudo -n install -d -o "$SG_SYSTEM" -g "$SG_GROUP" -m 2770 "$PFX"
sudo -n -u "$SG_SYSTEM" touch "$PFX/.sg-system-prefix"
as "$SG_SYSTEM" sh -c "umask 002; '$WINESERVER' -p"
as "$SG_SYSTEM" sh -c "umask 002; timeout -s KILL 300 '$WINE' wineboot -i" >/dev/null 2>&1
as "$SG_SYSTEM" "$WINESERVER" -k 2>/dev/null; sleep 1
as "$SG_SYSTEM" sh -c "umask 002; '$WINESERVER' -p"
sudo -n chmod -R g+rwX "$PFX" 2>/dev/null
sudo -n install -o "$SG_SYSTEM" -g "$SG_GROUP" -m 755 "$W/probe.exe" "$PFX/drive_c/regcreatesa-probe.exe"
probe() { local u=$1; shift; as "$u" timeout -s KILL 120 "$WINE" 'C:\regcreatesa-probe.exe' "$@" 2>/dev/null | tr -d '\r' | tail -1; }
U=$SG_USER1
SD1='D:P(A;;KA;;;SY)(A;;KR;;;IU)'

# 1
r=$(probe "$U" create HKCU 'Software\SgSaTest\Own' "$SD1")
[ "$r" = "CREATE 0 1 1" ] && pass "$U creates a key with its own descriptor (new, inheritable handle)" || fail "create Own: $r"
r=$(probe "$U" dacl HKCU 'Software\SgSaTest\Own')
[ "$r" = "DACL 0 $SD1" ] && pass "...the key's DACL is the one asked for ($SD1)" || fail "Own's DACL: $r"
r=$(probe "$U" write HKCU 'Software\SgSaTest\Own')
[ "$r" = "WRITE 5" ] && pass "...and $U may only read it, as the descriptor says" || fail "Own written: $r"
# 2
r=$(probe "$U" create HKCU 'Software\SgSaTest\Own' 'D:P(A;;KA;;;WD)')
r2=$(probe "$U" dacl HKCU 'Software\SgSaTest\Own')
[ "$r" = "CREATE 0 2 1" ] && [ "$r2" = "DACL 0 $SD1" ] && pass "created again: opened, its descriptor unchanged" || fail "again: $r / $r2"
# 3
r=$(probe "$U" create HKCU 'Software\SgSaTest\A\B\C' "$SD1")
r2=$(probe "$U" dacl HKCU 'Software\SgSaTest\A\B\C')
[ "$r" = "CREATE 0 1 1" ] && [ "$r2" = "DACL 0 $SD1" ] && pass "three levels at once: the key created has the descriptor" || fail "A\\B\\C: $r / $r2"
r=$(probe "$U" dacl HKCU 'Software\SgSaTest\A')
case "$r" in "DACL 0 $SD1") fail "the key on the way (A) got the descriptor too: $r" ;;
    "DACL 0 "*) pass "...the keys on the way to it keep the defaults" ;; *) fail "A: $r" ;; esac
# 4
r=$(probe "$U" create HKCU 'Software\SgSaTest\Steal' 'O:SYD:P(A;;KA;;;WD)')
r2=$(probe "$U" exists HKCU 'Software\SgSaTest\Steal')
[ "$r" = "CREATE 1307 0 0" ] && [ "$r2" = "EXISTS 0" ] && pass "an owner $U may not name (SYSTEM): ERROR_INVALID_OWNER, nothing created" \
    || fail "owner SYSTEM: $r / $r2"
sid=$(probe "$U" whoami | sed -n 's/^USER //p')
r=$(probe "$U" create HKCU 'Software\SgSaTest\Mine' "O:${sid}D:P(A;;KA;;;SY)(A;;KA;;;$sid)")
r2=$(probe "$U" owner HKCU 'Software\SgSaTest\Mine')
[ "$r" = "CREATE 0 1 1" ] && [ "$r2" = "OWNER 0 O:$sid" ] && pass "...its own SID ($sid) as owner is accepted" || fail "own owner: $r / $r2"
# 5
r=$(probe "$U" create HKCU 'Software\SgSaTest\Audit' 'D:P(A;;KA;;;WD)S:(AU;SA;KA;;;WD)')
r2=$(probe "$U" exists HKCU 'Software\SgSaTest\Audit')
[ "$r" = "CREATE 1314 0 0" ] && [ "$r2" = "EXISTS 0" ] && pass "an audit SACL without SeSecurityPrivilege: ERROR_PRIVILEGE_NOT_HELD, nothing created" \
    || fail "SACL: $r / $r2"
# 6
r=$(probe "$SG_SYSTEM" create HKLM 'Software\SgSaTest\Shared' 'D:P(A;CI;KA;;;SY)(A;CI;KA;;;BA)(A;CI;KA;;;BU)')
r2=$(probe "$U" write HKLM 'Software\SgSaTest\Shared')
[ "$r" = "CREATE 0 1 1" ] && [ "$r2" = "WRITE 0" ] && pass "SYSTEM creates an HKLM key giving Users full control: $U writes it" || fail "Shared: $r / $r2"
r=$(probe "$SG_SYSTEM" create HKLM 'Software\SgSaTest\Private' 'D:P(A;;KA;;;SY)')
r2=$(probe "$U" read HKLM 'Software\SgSaTest\Private')
[ "$r" = "CREATE 0 1 1" ] && [ "$r2" = "READ 5" ] && pass "SYSTEM creates one for SYSTEM only: $U cannot even read it" || fail "Private: $r / $r2"
# 7
r=$(probe "$U" create HKLM 'Software\SgSaTest\Grab' 'D:P(A;;KA;;;WD)')
r2=$(probe "$U" exists HKLM 'Software\SgSaTest\Grab')
[ "$r" = "CREATE 5 0 0" ] && [ "$r2" = "EXISTS 0" ] && pass "$U still cannot create a key under SYSTEM's HKLM key, whatever descriptor it asks for" \
    || fail "Grab: $r / $r2"

as "$U" "$WINESERVER" -k 2>/dev/null
echo
[ "$fails" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL ($fails)"
[ "$fails" = 0 ]
