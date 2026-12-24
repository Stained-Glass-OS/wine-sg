#!/bin/bash
. "$(dirname "$0")/scratch-home.sh"
# WTSQueryUserToken in a shared prefix (patches/sg/1708): as in a real
# installation, the prefix belongs to the SYSTEM account (SG_SYSTEM, default
# sgsystem) and two standard users (SG_USER1, SG_USER2, default sgtest1 and
# sgtest2, all in SG_GROUP, default sgwine) run programs against its one
# wineserver, each in a session of its own (1706) (test/wtstoken-probe.c):
#  1. SYSTEM (SeTcbPrivilege, as LocalSystem services) gets the primary token
#     of the user logged on to a session: that user's SID, that session
#  2. its own session has no user (ERROR_NO_TOKEN), a session that does not
#     exist is ERROR_CTX_WINSTATION_NOT_FOUND
#  3. a standard user gets ERROR_PRIVILEGE_NOT_HELD, even for its own session
#  4. (5964) the console (WTSGetActiveConsoleSessionId) is the session of the
#     user who logged on last, back to the one still logged on when that user
#     leaves; SYSTEM gets its user's token, as services ask for it (GOG
#     Galaxy's: ERROR_NO_TOKEN while the console stayed SYSTEM's)
#  5. (decide1) the session WTSEnumerateSessions lists as active is the user's,
#     and SYSTEM gets its token from it; another user is refused
#  6. (8986, i1745) a session whose first process is one SYSTEM puts there (its
#     winlogon.exe, started by sg-lockd before the person's first program): the
#     console goes to it, stays when the person's programs start, and goes back
#     when all of them have ended. A user's program cannot join a session.
# Exit 77 without the accounts or passwordless sudo.
# Mutants: SG_MUTANT_SESSION_TOKEN_FOR_ALL (server/token.c),
# SG_MUTANT_CONSOLE_STAYS_SYSTEM, SG_MUTANT_CONSOLE_JOIN_UNSEEN (server/process.c).
#   WINE=... WINESERVER=... test/wtstoken-gate.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
WINE=${WINE:-/opt/wine-sg/bin/wine}
WINESERVER=${WINESERVER:-$(dirname "$WINE")/wineserver}
[ -x "$WINESERVER" ] || WINESERVER=$(dirname "$WINE")/server/wineserver
SG_SYSTEM=${SG_SYSTEM:-sgsystem}
SG_USER1=${SG_USER1:-sgtest1}
SG_USER2=${SG_USER2:-sgtest2}
SG_GROUP=${SG_GROUP:-sgwine}
MINGW=${MINGW:-x86_64-w64-mingw32-gcc}
fails=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; fails=$((fails + 1)); }
for u in "$SG_SYSTEM" "$SG_USER1" "$SG_USER2"; do
    id "$u" >/dev/null 2>&1 && sudo -n -u "$u" true 2>/dev/null || { echo "SKIP: no $u or no sudo"; exit 77; }
done
command -v "$MINGW" >/dev/null || { echo "SKIP: no mingw"; exit 77; }
W=$(mktemp -d /var/tmp/wtstoken.XXXXXX)
chmod 755 "$W"
PFX=$W/prefix
# SYSTEM's programs live in the service window station, as sg-wineserver and
# sg-services-start run them: the interactive WinSta0 is the users'
as() {
    local u=$1 ws=; shift
    [ "$u" = "$SG_SYSTEM" ] && ws='__wineservice_winstation\Default'
    sudo -n -u "$u" env ${ws:+SG_WINSTATION="$ws"} WINEPREFIX="$PFX" WINESERVER="$WINESERVER" WINEDEBUG=-all \
        WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" HOME="$W/home-$u" "$@"
}
cleanup() {
    set +e
    as "$SG_SYSTEM" "$WINESERVER" -k 2>/dev/null
    sleep 1
    [ -n "${KEEP:-}" ] || sudo -n rm -rf "$W"
}
trap cleanup EXIT

"$MINGW" -O1 -o "$W/wtstoken-probe.exe" "$HERE/wtstoken-probe.c" -lwtsapi32 -ladvapi32 || { echo "FAIL build"; exit 1; }
chmod 755 "$W/wtstoken-probe.exe"
for u in "$SG_SYSTEM" "$SG_USER1" "$SG_USER2"; do sudo -n install -d -o "$u" -m 700 "$W/home-$u"; done
sudo -n install -d -o "$SG_SYSTEM" -g "$SG_GROUP" -m 2770 "$PFX"
sudo -n -u "$SG_SYSTEM" touch "$PFX/.sg-system-prefix"
as "$SG_SYSTEM" sh -c "umask 002; '$WINESERVER' -p"
as "$SG_SYSTEM" sh -c "umask 002; timeout -s KILL 300 '$WINE' wineboot -i" >/dev/null 2>&1
# the machine server restarted as at boot (its first process on the services'
# window station, no display recorded), and the display containers
# sg-session's sg_protect_machine_registry makes at every boot, beneath which
# each user's desktop records its display (as test/dispcfg-gate.sh does)
as "$SG_SYSTEM" "$WINESERVER" -k 2>/dev/null; sleep 1
as "$SG_SYSTEM" sh -c "umask 002; '$WINESERVER' -p"
as "$SG_SYSTEM" sh -c "umask 002; timeout -s KILL 300 '$WINE' cmd /c exit" >/dev/null 2>&1
for k in 'HKLM\System\CurrentControlSet\Control\Video' 'HKLM\System\CurrentControlSet\Control\GraphicsDrivers'; do
    as "$SG_SYSTEM" sh -c "umask 002; timeout -s KILL 120 '$WINE' reg add '$k' /f" >/dev/null 2>&1
done
sudo -n chmod -R g+rwX "$PFX" 2>/dev/null
# no display here: the null graphics driver, so windows can be made
for u in "$SG_USER1" "$SG_USER2"; do
    as "$u" timeout -s KILL 120 "$WINE" reg add 'HKCU\Software\Wine\Drivers' /v Graphics /d null /f >/dev/null 2>&1
done
sudo -n install -o "$SG_SYSTEM" -g "$SG_GROUP" -m 755 "$W/wtstoken-probe.exe" "$PFX/drive_c/wtstoken-probe.exe"
# a user's first program sets the user up (profile, desktop): done first,
# for both, so the timing below is that of programs, not of first logons
# (the first attempt may give up)
for u in "$SG_USER1" "$SG_USER2"; do
    for i in 1 2 3; do
        as "$u" timeout -s KILL 300 "$WINE" 'C:\wtstoken-probe.exe' query cur >"$W/warm-$u.out" 2>/dev/null && break
    done
    echo "warm-up $u: $(tr -d '\r' < "$W/warm-$u.out" | grep SESSION)"
done
probe() { local u=$1; shift; as "$u" timeout -s KILL 90 "$WINE" 'C:\wtstoken-probe.exe' "$@" 2>/dev/null | tr -d '\r'; }
v() { printf '%s\n' "$1" | sed -n "s/^$2 //p" | head -1; }

c0=$(v "$(probe "$SG_SYSTEM" console)" CONSOLE)
as "$SG_USER1" timeout -s KILL 400 "$WINE" 'C:\wtstoken-probe.exe' hold > "$W/hold.out" 2>/dev/null &
for i in $(seq 240); do grep -q HELD "$W/hold.out" 2>/dev/null && break; sleep 1; done
s1=$(v "$(tr -d '\r' < "$W/hold.out")" SESSION)
[ -n "$s1" ] && [ "$s1" != 1 ] && pass "$SG_USER1 is logged on to session $s1" || fail "$SG_USER1's session: $s1"
out=$(probe "$SG_SYSTEM" query "$s1")
q=$(v "$out" QUERY)
case "$q" in
    "1 S-1-5-21-"*" $s1 primary") pass "SYSTEM gets a primary token for session $s1's user: $q";;
    *) fail "SYSTEM, session $s1: $q";;
esac
# the user's SID: the same as the user's own processes have
own=$(as "$SG_USER1" timeout -s KILL 90 "$WINE" cmd /c whoami /user 2>/dev/null | tr -d '\r' | grep -o 'S-1-5-21-[0-9-]*' | head -1)
[ -n "$own" ] && [ "$(printf '%s' "$q" | awk '{print $2}')" = "$own" ] && pass "...it is $SG_USER1's ($own)" \
    || fail "token user $(printf '%s' "$q" | awk '{print $2}'), $SG_USER1 is $own"
[ "$(v "$(probe "$SG_SYSTEM" query 1)" QUERY)" = "0 1008" ] && pass "SYSTEM's own session has no user (ERROR_NO_TOKEN)" \
    || fail "session 1: $(v "$(probe "$SG_SYSTEM" query 1)" QUERY)"
[ "$(v "$(probe "$SG_SYSTEM" query 77)" QUERY)" = "0 7022" ] && pass "a session that does not exist: ERROR_CTX_WINSTATION_NOT_FOUND" \
    || fail "session 77: $(v "$(probe "$SG_SYSTEM" query 77)" QUERY)"
[ "$(v "$(probe "$SG_USER2" query "$s1")" QUERY)" = "0 1314" ] && pass "$SG_USER2 cannot have $SG_USER1's token (ERROR_PRIVILEGE_NOT_HELD)" \
    || fail "$SG_USER2, session $s1: $(v "$(probe "$SG_USER2" query "$s1")" QUERY)"
[ "$(v "$(probe "$SG_USER1" query cur)" QUERY)" = "0 1314" ] && pass "...nor $SG_USER1 its own" \
    || fail "$SG_USER1, its session: $(v "$(probe "$SG_USER1" query cur)" QUERY)"

# 5. (decide1, i0834) the other way a service finds the person at the console: the session
#    WTSEnumerateSessions lists as active (9632), and SYSTEM gets that person's token from it
a1=$(v "$(probe "$SG_SYSTEM" active)" ACTIVE)
qa=$(v "$(probe "$SG_SYSTEM" query active)" QUERY)
case "$a1:$qa" in
    "$s1:1 $own $s1 primary") pass "SYSTEM: WTSEnumerateSessions' active session is $SG_USER1's ($s1), and its token is $SG_USER1's";;
    *) fail "SYSTEM: the active session is $a1 ($SG_USER1 is in $s1), its token: $qa (GOG's 1008: ERROR_NO_TOKEN)";;
esac
[ "$(v "$(probe "$SG_USER2" query active)" QUERY)" = "0 1314" ] && pass "...$SG_USER2 asking the same is refused (ERROR_PRIVILEGE_NOT_HELD)" \
    || fail "$SG_USER2, the active session: $(v "$(probe "$SG_USER2" query active)" QUERY)"

# 4. the console follows logons
c1=$(v "$(probe "$SG_SYSTEM" console)" CONSOLE)
[ "$c1" = "$s1" ] && pass "the console is $SG_USER1's session ($s1), not SYSTEM's ($c0 before)" \
    || fail "the console is session $c1 with $SG_USER1 logged on to $s1 (before: $c0)"
qc=$(v "$(probe "$SG_SYSTEM" query console)" QUERY)
case "$qc" in
    "1 $own $s1 primary") pass "SYSTEM gets the console user's token: $qc";;
    *) fail "SYSTEM, the console's session: $qc (a service's WTSQueryUserToken(WTSGetActiveConsoleSessionId()))";;
esac
as "$SG_USER2" timeout -s KILL 120 "$WINE" 'C:\wtstoken-probe.exe' hold 20 > "$W/hold2.out" 2>/dev/null &
h2=$!
for i in $(seq 90); do grep -q HELD "$W/hold2.out" 2>/dev/null && break; sleep 1; done
s2=$(v "$(tr -d '\r' < "$W/hold2.out")" SESSION)
c2=$(v "$(probe "$SG_SYSTEM" console)" CONSOLE)
[ -n "$s2" ] && [ "$c2" = "$s2" ] && pass "$SG_USER2 logs on (session $s2): the console is $SG_USER2's" \
    || fail "the console is $c2 with $SG_USER2 logged on to $s2"
wait "$h2"
for i in $(seq 30); do c3=$(v "$(probe "$SG_SYSTEM" console)" CONSOLE); [ "$c3" = "$s1" ] && break; sleep 1; done
[ "$c3" = "$s1" ] && pass "$SG_USER2 leaves: the console is back with $SG_USER1 ($s1)" \
    || fail "after $SG_USER2 left the console is $c3, $SG_USER1 is $s1"

# 6. SYSTEM's program first in the user's session, as each session's winlogon.exe
join() {   # ACCOUNT SECONDS OUT: its program, asking for SG_USER2's session
    sudo -n -u "$1" env SG_SESSION_UID="$(id -u "$SG_USER2")" WINEPREFIX="$PFX" WINESERVER="$WINESERVER" WINEDEBUG=-all \
        WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" HOME="$W/home-$1" \
        timeout -s KILL 120 "$WINE" 'C:\wtstoken-probe.exe' hold "$2" > "$3" 2>/dev/null &
    for i in $(seq 90); do grep -q HELD "$3" 2>/dev/null && break; sleep 1; done
}
console_is() { for i in $(seq 40); do c=$(v "$(probe "$SG_SYSTEM" console)" CONSOLE); [ "$c" = "$1" ] && return 0; sleep 1; done; return 1; }
join "$SG_USER1" 5 "$W/refused.out"; j=$!
sr=$(v "$(tr -d '\r' < "$W/refused.out")" SESSION); c4=$(v "$(probe "$SG_SYSTEM" console)" CONSOLE)
[ "$sr" = "$s1" ] && [ "$c4" = "$s1" ] && pass "a user's program that asks for $SG_USER2's session stays in its own, the console where it was" \
    || fail "$SG_USER1's program asking for session $s2 is in $sr, the console is $c4"
wait "$j"
join "$SG_SYSTEM" 30 "$W/wl.out"; j=$!
sj=$(v "$(tr -d '\r' < "$W/wl.out")" SESSION); c5=$(v "$(probe "$SG_SYSTEM" console)" CONSOLE)
[ -n "$s2" ] && [ "$sj" = "$s2" ] && [ "$c5" = "$s2" ] && pass "SYSTEM's program first in $SG_USER2's session ($s2): the console is there" \
    || fail "SYSTEM's program is in session $sj ($SG_USER2's is $s2), the console is $c5"
as "$SG_USER2" timeout -s KILL 120 "$WINE" 'C:\wtstoken-probe.exe' hold 5 > "$W/hold3.out" 2>/dev/null
c6=$(v "$(probe "$SG_SYSTEM" console)" CONSOLE)
[ -n "$s2" ] && [ "$c6" = "$s2" ] && pass "...and stays there as $SG_USER2's own programs come and go" || fail "with $SG_USER2's program after SYSTEM's the console is $c6"
wait "$j"
console_is "$s1" && pass "...and is back with $SG_USER1 when that session has ended" || fail "after $SG_USER2's session ended the console is $c, $SG_USER1 is $s1"

as "$SG_USER1" "$WINESERVER" -k 2>/dev/null; wait
echo
[ "$fails" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL ($fails)"
[ "$fails" = 0 ]
