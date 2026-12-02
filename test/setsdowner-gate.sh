#!/bin/bash
. "$(dirname "$0")/scratch-home.sh"
# NtSetSecurityObject refuses an owner the caller may not name, as Windows does (patches/sg/8760;
# ledger i1360): only its user, one of its enabled SE_GROUP_OWNER groups, or -- with SeRestorePrivilege
# enabled -- any SID; otherwise STATUS_INVALID_OWNER (ERROR_INVALID_OWNER, 1307). Upstream took any SID
# from whoever had WRITE_OWNER, so a user could make its key look SYSTEM's. In a shared prefix (SYSTEM =
# SG_SYSTEM, default sgsystem; a standard user SG_USER1, default sgtest1; both in SG_GROUP, default
# sgwine), test/setsdowner-probe.c:
#  1. the user, on its own key: owner SYSTEM -> 1307, the owner stays the user's; owner Administrators
#     (a group it is not in) -> 1307; its own SID -> 0
#  2. the user cannot enable SeRestorePrivilege (not held): SYSTEM as owner still 1307
#  3. the user, on an event of its own: owner SYSTEM -> 1307; its own SID -> 0
#  4. SYSTEM (an installer's account) on an HKLM key: owner Administrators (its SE_GROUP_OWNER group)
#     -> 0; itself -> 0; the user's SID -> 1307 with SeRestorePrivilege off (held, not enabled, as on
#     Windows) and 0 once it enables it
# Exit 77 without the accounts or passwordless sudo.
# Mutant: SG_MUTANT_SETSD_ANY_OWNER (server/handle.c): 1, 2, 3 and 4's refusal fail.
#   WINE=... WINESERVER=... test/setsdowner-gate.sh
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
W=$(mktemp -d /var/tmp/sg-setsdowner.XXXXXX)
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
"$MINGW" -O1 -municode -o "$W/probe.exe" "$HERE/setsdowner-probe.c" -ladvapi32 || { echo "FAIL build"; exit 1; }
chmod 755 "$W/probe.exe"
for u in "$SG_SYSTEM" "$SG_USER1"; do sudo -n install -d -o "$u" -m 700 "$W/home-$u"; done
sudo -n install -d -o "$SG_SYSTEM" -g "$SG_GROUP" -m 2770 "$PFX"
sudo -n -u "$SG_SYSTEM" touch "$PFX/.sg-system-prefix"
as "$SG_SYSTEM" sh -c "umask 002; '$WINESERVER' -p"
as "$SG_SYSTEM" sh -c "umask 002; timeout -s KILL 300 '$WINE' wineboot -i" >/dev/null 2>&1
as "$SG_SYSTEM" "$WINESERVER" -k 2>/dev/null; sleep 1
as "$SG_SYSTEM" sh -c "umask 002; '$WINESERVER' -p"
sudo -n chmod -R g+rwX "$PFX" 2>/dev/null
sudo -n install -o "$SG_SYSTEM" -g "$SG_GROUP" -m 755 "$W/probe.exe" "$PFX/drive_c/setsdowner-probe.exe"
probe() { local u=$1; shift; as "$u" timeout -s KILL 120 "$WINE" 'C:\setsdowner-probe.exe' "$@" 2>/dev/null | tr -d '\r' | tail -1; }
U=$SG_USER1
K='Software\SgOwnTest'

# 1
probe "$U" create HKCU "$K" >/dev/null
r=$(probe "$U" owner HKCU "$K"); USID=${r#OWNER 0 O:}
case "$r" in "OWNER 0 O:S-1-5-21-"*) pass "$U's key is its own ($USID)" ;; *) fail "owner of $U's key: $r"; USID=? ;; esac
r=$(probe "$U" setowner HKCU "$K" SY)
r2=$(probe "$U" owner HKCU "$K")
[ "$r" = "SETOWNER 1307 0" ] && pass "$U may not make SYSTEM its key's owner (ERROR_INVALID_OWNER)" || fail "owner SYSTEM by $U: $r"
[ "$r2" = "OWNER 0 O:$USID" ] && pass "...the key's owner stays $U" || fail "owner after: $r2"
r=$(probe "$U" setowner HKCU "$K" BA)
[ "$r" = "SETOWNER 1307 0" ] && pass "...nor Administrators, a group it is not in" || fail "owner BA by $U: $r"
r=$(probe "$U" setowner HKCU "$K" "$USID")
[ "$r" = "SETOWNER 0 0" ] && pass "...its own SID: yes" || fail "own SID by $U: $r"
# 2
r=$(probe "$U" setowner HKCU "$K" SY restore)
[ "$r" = "SETOWNER 1307 1300" ] && pass "$U cannot enable SeRestorePrivilege (not held): SYSTEM still refused" || fail "restore by $U: $r"
# 3
r=$(probe "$U" event SY)
[ "$r" = "EVENT 1307 O:$USID 0" ] && pass "$U's event: SYSTEM as its owner refused, the owner stays $U" || fail "event SY: $r"
r=$(probe "$U" event "$USID")
[ "$r" = "EVENT 0 O:$USID 0" ] && pass "...its own SID: yes" || fail "event own: $r"
# 4
S=$SG_SYSTEM
KM='Software\SgOwnTest'
probe "$S" create HKLM "$KM" >/dev/null
r=$(probe "$S" setowner HKLM "$KM" BA); r2=$(probe "$S" owner HKLM "$KM")
[ "$r" = "SETOWNER 0 0" ] && [ "$r2" = "OWNER 0 O:BA" ] && pass "SYSTEM makes Administrators an HKLM key's owner (an installer's stamp)" || fail "BA by SYSTEM: $r / $r2"
r=$(probe "$S" setowner HKLM "$KM" SY); r2=$(probe "$S" owner HKLM "$KM")
[ "$r" = "SETOWNER 0 0" ] && [ "$r2" = "OWNER 0 O:SY" ] && pass "...and itself" || fail "SY by SYSTEM: $r / $r2"
r=$(probe "$S" setowner HKLM "$KM" "$USID")
[ "$r" = "SETOWNER 1307 0" ] && pass "...not $U without SeRestorePrivilege enabled" || fail "user SID by SYSTEM: $r"
r=$(probe "$S" setowner HKLM "$KM" "$USID" restore); r2=$(probe "$S" owner HKLM "$KM")
[ "$r" = "SETOWNER 0 0" ] && [ "$r2" = "OWNER 0 O:$USID" ] && pass "...with SeRestorePrivilege enabled: any SID" || fail "user SID with restore: $r / $r2"
probe "$S" delete HKLM "$KM" >/dev/null

echo
[ "$fails" -eq 0 ] && { echo "RESULT: PASS"; exit 0; } || { echo "RESULT: FAIL ($fails)"; exit 1; }
