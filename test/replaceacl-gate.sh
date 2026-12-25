#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# ReplaceFileW and a file another account made (GitHub #38: ShareX, first started as
# administrator, left settings of SYSTEM's in the user's Documents; the user's own ShareX then lost them at
# every save: "Moving the replacement file failed", then "access denied" for ever). The merge gave the user's
# new file the old one's DACL, which names its owner only (the folder's ACL that lets the user in is not in it),
# and shut the user out of their own file. In a user namespace with two users on a shared (system) prefix, the
# second user saves over:
#  1. a file of its own; 2. the server account's file, the user let in by the folder's inherited ACL;
#  3. the server account's file that everyone may read.
# Each save must work twice, the file be readable and writable after, and no .temp be left. The new file must
# be no wider than the old one's audience: 4. in case 2 "other" still gets nothing, in case 3 it reads.
#   WINE=/opt/wine-sg/bin/wine test/replaceacl-gate.sh   (mutant SG_MUTANT_REPLACE_LOCKS_CALLER_OUT,
#   kernelbase/file.c)
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(sg_wineserver)}"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
for t in "$MINGW" setpriv setfacl; do command -v "$t" >/dev/null || { echo "SKIP: $t not installed"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
if [ "$(id -u)" = 0 ] && setpriv --reuid=1001 --regid=1001 --clear-groups true 2>/dev/null; then
    MAP=    # really root (a build container): both users are there
else
    SUB=$(awk -F: -v u="$(id -un)" '$1 == u { print $2; exit }' /etc/subuid)
    SUBG=$(awk -F: -v u="$(id -un)" '$1 == u { print $2; exit }' /etc/subgid)
    [ -n "$SUB" ] && [ -n "$SUBG" ] || { echo "SKIP: no subordinate ids for $(id -un), so no second user"; exit 77; }
    MAP="--map-users=0:$(id -u):1 --map-users=1000:$SUB:100 --map-groups=0:$(id -g):1 --map-groups=1000:$SUBG:100"
fi
unshare $MAP -m true 2>/dev/null || { echo "SKIP: no two-user namespaces (newuidmap)"; exit 77; }
T=$(mktemp -d /var/tmp/sg-replaceacl.XXXXXX)
chmod 755 "$T"
cleanup() { rm -rf "$T" 2>/dev/null || unshare $MAP rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -municode -O1 -o "$T/probe.exe" "$HERE/replaceacl-probe.c" || { echo "FAIL  probe did not build"; exit 1; }
export T WINE WINESERVER
cat > "$T/inner.sh" <<'EOS'
#!/bin/sh
set -u
fails=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; fails=$((fails + 1)); }
export WINEDEBUG=${GATE_DEBUG:--all} WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" DISPLAY= WAYLAND_DISPLAY=sg-no-wayland
P="$T/prefix"; C="$P/drive_c"
mkdir -p "$P" "$T/h0" "$T/h1" "$T/xdg0" "$T/xdg1"
chown 0:1050 "$P"; chmod 2770 "$P"; touch "$P/.sg-system-prefix"
chown 1001:1001 "$T/h1" "$T/xdg1"
export WINEPREFIX="$P"
HOME="$T/h0" XDG_RUNTIME_DIR="$T/xdg0" timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
HOME="$T/h0" XDG_RUNTIME_DIR="$T/xdg0" "$WINESERVER" -p 120 &
sleep 1
# the user's folder as sg-session makes it: the user's, the server's account let in by its default ACL
D="$C/docs"; mkdir -p "$D"; chown 1001:1001 "$D"; chmod 700 "$D"
setfacl -m u:0:rwx,u:1001:rwx,d:u::rwx,d:u:0:rwx,d:u:1001:rwx,d:g::---,d:o::--- "$D" || { echo "SKIP: no POSIX ACLs here"; exit 77; }
as_user() { setpriv --reuid=1001 --regid=1001 --groups=1050 env HOME="$T/h1" XDG_RUNTIME_DIR="$T/xdg1" "$@"; }
for n in own acl world; do as_user mkdir -p "$D/$n/Backup"; done
as_user sh -c "echo old > '$D/own/a.json'"
echo old > "$D/acl/a.json"
echo old > "$D/world/a.json"; setfacl -b "$D/world/a.json"; chmod 644 "$D/world/a.json"
[ "$(stat -c %u "$D/acl/a.json")" = 0 ] && as_user sh -c ": >> '$D/acl/a.json'" ||
    fail "the test's own set-up: the user cannot write the server account's file through the ACL"
cp "$T/probe.exe" "$C/"; chmod 755 "$C/probe.exe"
out=$(cd "$C" && as_user timeout -s KILL 120 "$WINE" 'C:\probe.exe' 'C:\docs\own' 'C:\docs\acl' 'C:\docs\world' 2>/dev/null | tr -d '\r')
i=0
for n in own acl world; do
    i=$((i + 1)); l=$(printf '%s\n' "$out" | sed -n "${i}p")
    [ "$l" = 'save1=0 save2=0 read=0 write=0 temp=gone' ] && pass "$n: saved twice, open to the user after ($l)" ||
        fail "$n: ${l:-no answer} -- there: $(cd "$D/$n" && stat -c '%n %a %u' a.json* 2>/dev/null | tr '\n' ' ')"
    m=$(stat -c %a "$D/$n/a.json" 2>/dev/null)
    case "$n:${m#"${m%?}"}" in
        world:[4567]) pass "$n: everyone still reads it ($m)";;
        own:0 | acl:0) pass "$n: nobody else got in ($m)";;
        *) fail "$n: mode ${m:-none}";;
    esac
done
"$WINESERVER" -k 2>/dev/null
[ "$fails" = 0 ] && { echo "RESULT: PASS"; exit 0; }
echo "RESULT: FAIL ($fails)"; exit 1
EOS
unshare $MAP -m sh "$T/inner.sh"
rc=$?
exit $rc
