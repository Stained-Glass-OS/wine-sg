#!/bin/bash
. "$(dirname "$0")/scratch-home.sh"
# "A Linux window has the keyboard on this administrator's display" (8957, ledger i1874) holds the foreground without a
# time-out, so only an administrator's program may say it: not a program of the session, whatever desktop it is on --
# one it made, one it made with an elevated desktop's name, or the elevated program's own if it gets that open.
# As in a real installation the prefix is SYSTEM's; the elevated program runs as sg-elevated-run starts it.
# Exit 77 without the accounts or passwordless sudo.
#   WINE=... WINESERVER=... GATE_INC=<Wine source>/include test/adminlinuxsay-gate.sh
# Mutant: SG_MUTANT_ELEVATED_LINUX_SAID_BY_ANYONE (server/queue.c)
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
WINE=${WINE:-/opt/wine-sg/bin/wine}
WINESERVER=$(sg_wineserver)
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
W=$(mktemp -d /var/tmp/adminlinuxsay.XXXXXX)
chmod 755 "$W"
PFX=$W/prefix
as() {
    local u=$1 ws=; shift
    [ "$u" = "$SG_SYSTEM" ] && ws='__wineservice_winstation\Default'
    sudo -n -u "$u" env ${ws:+SG_WINSTATION="$ws"} WINEPREFIX="$PFX" WINESERVER="$WINESERVER" WINEDEBUG=-all \
        WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" HOME="$W/home-$u" "$@"
}
cleanup() {
    set +e
    [ -n "${bg:-}" ] && kill $bg 2>/dev/null
    as "$SG_SYSTEM" "$WINESERVER" -k 2>/dev/null
    sleep 1
    [ -n "${KEEP:-}" ] || sudo -n rm -rf "$W"
}
trap cleanup EXIT

"$MINGW" -O1 -o "$W/adminlinuxsay-probe.exe" "$HERE/adminlinuxsay-probe.c" || { echo "FAIL build"; exit 1; }
chmod 755 "$W/adminlinuxsay-probe.exe"
for u in "$SG_SYSTEM" "$SG_USER1"; do sudo -n install -d -o "$u" -m 700 "$W/home-$u"; done
sudo -n install -d -o "$SG_SYSTEM" -g "$SG_GROUP" -m 2770 "$PFX"
sudo -n -u "$SG_SYSTEM" touch "$PFX/.sg-system-prefix"
as "$SG_SYSTEM" sh -c "umask 002; '$WINESERVER' -p"
as "$SG_SYSTEM" sh -c "umask 002; timeout -s KILL 300 '$WINE' wineboot -i" >/dev/null 2>&1
as "$SG_SYSTEM" "$WINESERVER" -k 2>/dev/null; sleep 1
as "$SG_SYSTEM" sh -c "umask 002; '$WINESERVER' -p"
as "$SG_SYSTEM" sh -c "umask 002; timeout -s KILL 300 '$WINE' cmd /c exit" >/dev/null 2>&1
sudo -n chmod -R g+rwX "$PFX" 2>/dev/null
for u in "$SG_USER1"; do
    as "$u" timeout -s KILL 120 "$WINE" reg add 'HKCU\Software\Wine\Drivers' /v Graphics /d null /f >/dev/null 2>&1
done
sudo -n install -o "$SG_SYSTEM" -g "$SG_GROUP" -m 755 "$W/adminlinuxsay-probe.exe" "$PFX/drive_c/adminlinuxsay-probe.exe"
v() { printf '%s\n' "$1" | sed -n "s/^$2 //p" | head -1; }
w() { v "$@" | cut -d' ' -f1; }
uid1=$(id -u "$SG_USER1")
P='C:\adminlinuxsay-probe.exe'
elevated() { as "$SG_SYSTEM" env SG_SESSION_UID="$uid1" SG_ELEVATED_IDENTITY=1 USER="$SG_USER1" timeout -s KILL 90 "$WINE" "$P" "$@" 2>/dev/null | tr -d '\r'; }
user1() { as "$SG_USER1" timeout -s KILL 90 "$WINE" "$P" "$@" 2>/dev/null | tr -d '\r'; }
system() { as "$SG_SYSTEM" timeout -s KILL 90 "$WINE" "$P" "$@" 2>/dev/null | tr -d '\r'; }

H=""
for d in ${GATE_INC:-} "$HERE"/../build/wine-*/include; do [ -f "$d/ntuser.h" ] && { H=$d/ntuser.h; break; }; done
[ -n "$H" ] || { echo "SKIP: no ntuser.h (GATE_INC=<Wine source>/include)"; exit 77; }
SG_FG_CODE=$(awk '/NtUserCallTwoParam_GetDialogProc,/ && !on { on = 1; n = -1 } on && /^ *NtUser[A-Za-z_]*,/ { n++; if (/_SgForegroundLock,/) { print n; exit } }' "$H")
[ -n "$SG_FG_CODE" ] || { fail "the operation's number is not in ntuser.h"; exit 1; }
user1() { as "$SG_USER1" env SG_WINSTATION='WinSta0\shell' SG_FG_CODE="$SG_FG_CODE" timeout -s KILL 90 "$WINE" "$P" "$@" 2>/dev/null | tr -d '\r'; }
# the session: a program that stays in it, so that its window station does
mkfifo "$W/s.in" "$W/e.in"; exec 7<>"$W/s.in" 8<>"$W/e.in"
as "$SG_USER1" env SG_WINSTATION='WinSta0\shell' SG_FG_CODE="$SG_FG_CODE" "$WINE" "$P" hold - < "$W/s.in" > "$W/s.out" 2>/dev/null & bg=$!
as "$SG_SYSTEM" env SG_FG_CODE="$SG_FG_CODE" SG_SESSION_UID="$uid1" SG_ELEVATED_IDENTITY=1 USER="$SG_USER1" SG_WINSTATION='WinSta0\sg-elevated-7' \
    "$WINE" "$P" hold sg-elevated-7 < "$W/e.in" > "$W/e.out" 2>/dev/null & bg="$bg $!"
i=0; while { [ ! -s "$W/s.out" ] || [ ! -s "$W/e.out" ]; } && [ $i -lt 120 ]; do sleep 0.5; i=$((i + 1)); done; sleep 1
echo "      session: $(tr -d '\r' < "$W/s.out"); elevated: $(tr -d '\r' < "$W/e.out")"
esay() { echo "$1" >&8; sleep 1.5; tr -d '\r' < "$W/e.out" | tail -1; }
no() {     # DESKTOP WHAT: refused there, and the session's programs may come to the front as before
    o=$(user1 say "$1" 1); c=$(user1 can)
    case "$o $c" in *"said=0"*"can=1") pass "$2: refused, nothing changes ($o)" ;; *) fail "$2: $o, then $c" ;; esac
}
c=$(user1 can); [ "$c" = can=1 ] && pass "nobody has said it: the session's program may come to the front" || fail "at the start: $c"
no fgmine "from a desktop the program made"
no sg-elevated-9 "from one it made with an elevated desktop's name"
no sg-elevated-7 "from the administrator's program's own"
o=$(esay 1); c=$(user1 can)
[ "$o $c" = "said=1 error=0 can=0" ] && pass "the administrator's program says it: nothing of the session comes to the front" || fail "said by the administrator's program: $o, then $c"
o=$(user1 say sg-elevated-7 0); c=$(user1 can)
case "$o $c" in *"said=0"*"can=0") pass "nor may the session's program end it ($o)" ;; *) fail "ended by the session's: $o, then $c" ;; esac
o=$(esay 0); c=$(user1 can)
[ "$o $c" = "said=1 error=0 can=1" ] && pass "it ends it itself" || fail "ended by the administrator's program: $o, then $c"
[ $fails = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $fails
