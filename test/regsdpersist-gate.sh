#!/bin/bash
. "$(dirname "$0")/scratch-home.sh"
# Registry security descriptors set by programs persist, as on Windows (patches/sg/8752; ledger
# i0833, David 2026-11-28). In a shared prefix (SYSTEM = SG_SYSTEM, default sgsystem; a standard
# user SG_USER1, default sgtest1; both in SG_GROUP, default sgwine), test/regsdpersist-probe.c:
#  1. SYSTEM gives HKLM\Software\Wow6432Node\Valve\Steam Steam's descriptor (Users full, as Steam's
#     installer does) and creates HKLM\Software\SgSdTest\Created with it (NtCreateKey); the user
#     writes both
#  2. the user cannot set a descriptor on a key it may not (HKLM\Software\SgSdTest\Locked, made by
#     SYSTEM with none of its own): ACCESS_DENIED
#  3. the server stops (a reboot: the hive is saved) and starts again: the user still writes Steam's
#     key and Created -- before 8752 the machine default (Users read) was back and Steam asked for an
#     administrator at every start -- and still cannot write or re-describe Locked
#  4. only the descriptors programs set are saved: system.reg has exactly those two
# Exit 77 without the accounts or passwordless sudo.
# Mutant: SG_MUTANT_SD_NOT_SAVED (server/registry.c): 3 fails.
#   WINE=... WINESERVER=... test/regsdpersist-gate.sh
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
W=$(mktemp -d /var/tmp/sg-regsdpersist.XXXXXX)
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

"$MINGW" -O1 -municode -o "$W/probe.exe" "$HERE/regsdpersist-probe.c" -ladvapi32 -lntdll || { echo "FAIL build"; exit 1; }
chmod 755 "$W/probe.exe"
for u in "$SG_SYSTEM" "$SG_USER1"; do sudo -n install -d -o "$u" -m 700 "$W/home-$u"; done
sudo -n install -d -o "$SG_SYSTEM" -g "$SG_GROUP" -m 2770 "$PFX"
sudo -n -u "$SG_SYSTEM" touch "$PFX/.sg-system-prefix"
as "$SG_SYSTEM" sh -c "umask 002; '$WINESERVER' -p"
as "$SG_SYSTEM" sh -c "umask 002; timeout -s KILL 300 '$WINE' wineboot -i" >/dev/null 2>&1
as "$SG_SYSTEM" "$WINESERVER" -k 2>/dev/null; sleep 1
as "$SG_SYSTEM" sh -c "umask 002; '$WINESERVER' -p"
sudo -n chmod -R g+rwX "$PFX" 2>/dev/null
sudo -n install -o "$SG_SYSTEM" -g "$SG_GROUP" -m 755 "$W/probe.exe" "$PFX/drive_c/regsdpersist-probe.exe"
probe() { local u=$1; shift; as "$u" timeout -s KILL 120 "$WINE" 'C:\regsdpersist-probe.exe' "$@" 2>/dev/null | tr -d '\r' | tail -1; }
STEAM='Software\Wow6432Node\Valve\Steam'
CREATED='Software\SgSdTest\Created'
LOCKED='Software\SgSdTest\Locked'

# 1, 2: in the running system
[ "$(probe "$SG_SYSTEM" grant "$STEAM")" = "GRANT 0" ] && pass "SYSTEM gives Steam's key Steam's descriptor (Users full)" || fail "grant: $(probe "$SG_SYSTEM" grant "$STEAM")"
[ "$(probe "$SG_SYSTEM" create "$LOCKED")" = "CREATE 0" ] && pass "SYSTEM creates a key with no descriptor of its own" || fail "create"
[ "$(probe "$SG_SYSTEM" createsd "$CREATED")" = "CREATESD 0" ] && pass "SYSTEM creates a key with that descriptor (NtCreateKey)" || fail "createsd: $(probe "$SG_SYSTEM" createsd "$CREATED")"
[ "$(probe "$SG_USER1" write "$STEAM")" = "WRITE 0" ] && pass "$SG_USER1 writes Steam's key" || fail "$SG_USER1 cannot write Steam's key: $(probe "$SG_USER1" write "$STEAM")"
[ "$(probe "$SG_USER1" write "$LOCKED")" = "WRITE 5" ] && pass "$SG_USER1 cannot write the machine's key (Users read)" || fail "Locked written: $(probe "$SG_USER1" write "$LOCKED")"
[ "$(probe "$SG_USER1" setdacl "$LOCKED")" = "SETDACL 5" ] && pass "$SG_USER1 cannot give itself access to it (no WRITE_DAC): ACCESS_DENIED" \
    || fail "$SG_USER1 set a descriptor: $(probe "$SG_USER1" setdacl "$LOCKED")"

# 3. a reboot
as "$SG_SYSTEM" "$WINESERVER" -k 2>/dev/null; sleep 2
as "$SG_SYSTEM" sh -c "umask 002; '$WINESERVER' -p"
sudo -n grep -c '^#sd=' "$PFX/system.reg" > "$W/nsd" 2>/dev/null
[ "$(probe "$SG_USER1" write "$STEAM")" = "WRITE 0" ] && pass "after a restart $SG_USER1 still writes Steam's key (its descriptor was saved)" \
    || fail "after a restart Steam's key is the machine default again: $(probe "$SG_USER1" write "$STEAM")"
[ "$(probe "$SG_USER1" write "$CREATED")" = "WRITE 0" ] && pass "...and the key created with that descriptor" || fail "Created after restart: $(probe "$SG_USER1" write "$CREATED")"
[ "$(probe "$SG_USER1" write "$LOCKED")" = "WRITE 5" ] && [ "$(probe "$SG_USER1" setdacl "$LOCKED")" = "SETDACL 5" ] \
    && pass "...the machine's key stays closed to $SG_USER1, and it still cannot re-describe it" || fail "Locked after restart"

# 4. only those
n=$(cat "$W/nsd"); n=${n:-0}
sect() { sudo -n sed -n "/^\[$1\]/,/^\[/p" "$PFX/system.reg"; }
if sect 'Software\\\\Wow6432Node\\\\Valve\\\\Steam' | grep -q '^#sd=' && sect 'Software\\\\SgSdTest\\\\Created' | grep -q '^#sd=' \
   && [ "$n" = 2 ]; then
    pass "system.reg keeps the descriptors programs set ($n #sd= lines), not the ones the server gives by itself"
else
    fail "system.reg: $n #sd= lines; Steam: $(sect 'Software\\\\Wow6432Node\\\\Valve\\\\Steam' | grep -c '^#sd=')"
fi

as "$SG_USER1" "$WINESERVER" -k 2>/dev/null
echo
[ "$fails" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL ($fails)"
[ "$fails" = 0 ]
