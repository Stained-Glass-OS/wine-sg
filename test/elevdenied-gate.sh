#!/bin/bash
. "$(dirname "$0")/scratch-home.sh"
# An elevated program the SYSTEM account cannot read fails as access denied, not silently
# (wine-sg 8152, i1099).
#
# An elevated program runs as the SYSTEM account on disk; on Windows it is the person and reads
# what they read. The broker runs the person's own open file when the program is closed to it
# (sg-session's sg-imagepath.h); when it cannot, it answers '3' and sg-elevate ends with 5.
# An installer saved with chmod 600 and run as administrator asked for consent, then did nothing
# at all. Now ShellExecuteEx "runas" fails with ERROR_ACCESS_DENIED (and shows it, as for a
# program Windows cannot open); a refused consent still fails with ERROR_CANCELLED, and a launched
# program still returns at once with its process. A stand-in sg-elevate acts on the probe's
# word. ShellExecuteEx as a standard user (SG_OTHER, default sgconf, in SG_GROUP).
#   WINE=/opt/wine-sg/bin/wine test/elevdenied-gate.sh
# Mutant: SG_MUTANT_ELEVATE_DENIED_SILENT (dlls/shell32/shlexec.c).
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
WINE=${WINE:-/opt/wine-sg/bin/wine}
WINESERVER=${WINESERVER:-$(dirname "$WINE")/wineserver}
[ -x "$WINESERVER" ] || WINESERVER=$(dirname "$WINE")/server/wineserver
SG_OTHER=${SG_OTHER:-sgconf}
SG_GROUP=${SG_GROUP:-sgconfgrp}
MINGW=${MINGW:-x86_64-w64-mingw32-gcc}
fails=0
pass() { printf 'PASS %s\n' "$*"; }
fail() { printf 'FAIL %s\n' "$*"; fails=$((fails + 1)); }
id "$SG_OTHER" >/dev/null 2>&1 && sudo -n -u "$SG_OTHER" true 2>/dev/null || { echo "SKIP: no $SG_OTHER/sudo"; exit 77; }
command -v "$MINGW" >/dev/null || { echo "SKIP: no mingw"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
W=$(mktemp -d /var/tmp/sg-elevdenied.XXXXXX)
chmod 755 "$W"
PFX=$W/prefix
cleanup() {
    set +e
    WINEPREFIX=$PFX "$WINESERVER" -k 2>/dev/null
    sleep 1
    sudo -n -u "$SG_OTHER" sh -c ". '$HERE/scratch-home.sh'; sg_kill_prefix '$PFX'" 2>/dev/null
    sg_kill_prefix "$PFX"
    chmod -R u+w "$W" 2>/dev/null
    sudo -n rm -rf "$W"
}
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -o "$W/probe.exe" "$HERE/elevdenied-probe.c" -lshell32 || { echo "FAIL probe did not build"; exit 1; }
chmod 755 "$W/probe.exe"
mkdir -m 777 "$W/out"
# the stand-in broker client: the broker's answer on --ready, and sg-elevate's exit status (after a
# "3" it lingers, as a slow exit would: ShellExecuteEx must wait for its end, not take the answer as
# a launch)
cat > "$W/elevate" <<EOF2
#!/bin/sh
ready=""
while :; do case "\$1" in --ready) ready=\$2; shift 2 ;; --code) shift 2 ;; *) break ;; esac; done
[ "\$1" = --wine ] && shift
printf '%s\n' "\$*" >> "$W/out/elevate.log"
case "\$*" in
*closed-me*) sleep 1; [ -n "\$ready" ] && printf 3 > "\$ready"; sleep 2; exit 5 ;;
*decline-me*) sleep 1; [ -n "\$ready" ] && printf 1 > "\$ready"; exit 1 ;;
*fails-five*) [ -n "\$ready" ] && printf 0 > "\$ready"; sleep 1; exit 5 ;;
esac
[ -n "\$ready" ] && printf 0 > "\$ready"
sleep 1
exit 7
EOF2
printf 'ready\n' > "$W/elevate.features"
chmod 755 "$W/elevate"
mkdir "$PFX"; chgrp "$SG_GROUP" "$PFX"; chmod 2770 "$PFX"; touch "$PFX/.sg-system-prefix"
export WINEPREFIX=$PFX WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
unset DISPLAY
sg "$SG_GROUP" -c "umask 002; '$WINESERVER' -p"
sg "$SG_GROUP" -c "umask 002; timeout -s KILL 300 '$WINE' wineboot -i" >/dev/null 2>&1
chmod -R g+rwX "$PFX" 2>/dev/null
zp() { printf 'Z:%s' "${1//\//\\}"; }
run() {
    sudo -n -u "$SG_OTHER" env WINEPREFIX="$PFX" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" \
        HOME=/var/tmp SG_ELEVATE="$W/elevate" SG_ELEVATE_FEATURES="$W/elevate.features" \
        timeout 120 "$WINE" "$(zp "$W/probe.exe")" runas "$1" 2>/dev/null | tr -d '\r' | grep '^RUNAS '
}
out=$(run closed-me)
[ "${out%% inst*}" = "RUNAS failed 5" ] && pass "a program the SYSTEM account cannot read: ShellExecuteEx fails with access denied" \
    || fail "closed program: '$out' (silent before 8152)"
out=$(run decline-me)
[ "${out%% inst*}" = "RUNAS failed 1223" ] && pass "a refused consent still fails with ERROR_CANCELLED" || fail "declined: '$out'"
out=$(run fine)
[ "$out" = "RUNAS ok 7" ] && pass "a launched program still runs, its code reaching the requester" || fail "launched: '$out'"
out=$(run fails-five)
[ "$out" = "RUNAS ok 5" ] && pass "a launched program that ends with 5 is not taken for access denied" || fail "launched, exit 5: '$out'"
grep -q 'closed-me' "$W/out/elevate.log" 2>/dev/null || fail "the stand-in sg-elevate was not asked: $(cat "$W/out/elevate.log" 2>/dev/null)"
[ "$fails" = 0 ] && { echo "RESULT: PASS"; exit 0; }
echo "RESULT: FAIL ($fails)"; exit 1
