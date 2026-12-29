#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# File Explorer with folders and files on a share that does not answer in Quick access (ledger i1843): its window did not
# come up before each of them had been asked for. As test/npshare-gate.sh, with test/npshare-daemon.py in sg-netmountd's
# place:
#   - the window is there at once, with the pins, frequent folders and recent files nothing is known of (mutants
#     SG_MUTANT_FE_QUICK_BLOCKS in explorer/fileexplorer.c, SG_MUTANT_NET_PARSE_ASKS in shell32/shfldr_netplaces.c); what was
#     deleted is left out
#   - it reacts while the share does not; when it answers, what was deleted from it goes, the rest stays
#   - the share is asked once
#   - an item for a path that nothing else is said of (SHSimpleIDListFromPath: change notices) still has the real names of
#     the folders on the way, also from a short path (SG_MUTANT_SIMPLE_ITEM_SPELLING in shell32/shfldr_fs.c)
#   WINE=... test/feshare-gate.sh       (needs sudo -n, unshare, Xvfb, python3)
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINE="$(cd "$(dirname "$WINE")" && pwd)/$(basename "$WINE")"
WINESERVER=$(sg_wineserver)
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
for t in Xvfb "$MINGW" python3 unshare setpriv; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
sudo -n true 2>/dev/null || { echo "SKIP: no sudo"; exit 77; }
W=$(mktemp -d /var/tmp/sg-feshare.XXXXXX) || exit 1
chmod 755 "$W"
cleanup() { sudo -n rm -rf "$W"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -municode -o "$W/probe.exe" "$HERE/feshare-probe.c" -lole32 -lshell32 -luuid || { echo "FAIL  probe did not build"; exit 1; }
cp "$HERE/npshare-daemon.py" "$W/daemon.py"
mkdir -p "$W/ctl" "$W/files"
D="$W/files/docs"; mkdir -p "$D/pinned" "$D/often" "$D/gone-pin" "$D/gone-often"; echo here > "$D/here.txt"; echo gone > "$D/gone.txt"
cat > "$W/inner.sh" <<'INNER'
# runs as root in the private network and mount namespace
set -u
W=$1; WINE=$2; WINESERVER=$3; U=$4; G=$5; N=$6; H=$7
mount -t tmpfs -o mode=1777,size=64m tmpfs /tmp || { echo "FAIL  /tmp tmpfs"; exit 1; }
mkdir -m 1777 /tmp/.X11-unix
mount -t tmpfs -o mode=755,size=8m tmpfs /run || { echo "FAIL  /run tmpfs"; exit 1; }
ip link set lo up
NET=/run/stained-glass-net; mkdir -p $NET/unc $NET/users
python3 "$W/daemon.py" $NET/netmount.sock $NET "$W" & SP=$!
i=0; while [ ! -S $NET/netmount.sock ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
me() { setpriv --reuid="$U" --regid="$G" --init-groups -- env USER="$N" LOGNAME="$N" HOME="$H" "$@"; }
me Xvfb :479 -screen 0 1024x700x24 -nolisten tcp >"$W/xvfb.log" 2>&1 & XP=$!
sleep 1
export DISPLAY=:479 WINEPREFIX="$W/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
mkdir -p "$W/prefix"; chown "$U:$G" "$W/prefix"
me timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; me "$WINESERVER" -w
C="$WINEPREFIX/drive_c"; cp "$W/probe.exe" "$C/"; mkdir -p "$C/t"
printf 'local a\r\n' > "$C/t/a.txt"; printf 'local b\r\n' > "$C/t/b.txt"; chown -R "$U:$G" "$C/probe.exe" "$C/t"
cd "$C" || exit 1
pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; }
P() { me timeout -s KILL 60 "$WINE" 'C:\probe.exe' "$@" 2>/dev/null | tr -d '\r'; }
answer() { echo "$2" > "$W/ctl/$1.new"; mv "$W/ctl/$1.new" "$W/ctl/$1"; }
UNC='\\srv\docs'
Q='Software\Stained Glass\Explorer\QuickAccess'
mkdir -p "$C/f/pin" "$C/f/often"; echo l > "$C/t/local.txt"; echo d > "$C/t/deleted.txt"; chown -R "$U:$G" "$C/f" "$C/t"
mkdir -p "$C/Long Folder Name"; echo x > "$C/Long Folder Name/a file.txt"; chown -R "$U:$G" "$C/Long Folder Name"
o=$(P same 'C:\Long Folder Name\a file.txt'); [ "$o" = "capitals=1 folder=1" ] && pass "change notices by path match, by a short path too" || fail "simple items: $o"
answer 'ipc$' refuse; answer docs ok
P recent "$UNC\\here.txt" "$UNC\\gone.txt" 'C:\t\deleted.txt' 'C:\t\local.txt'      # while everything is there
o=$(P frequent "$UNC\\often" "$UNC\\gone-often" 'C:\f\often' 'C:\f\gone')
me "$WINE" reg add "HKCU\\$Q" /v Pinned /t REG_MULTI_SZ /d "C:\\f\\pin\\0$UNC\\pinned\\0C:\\f\\gone-pin\\0$UNC\\gone-pin" /f >/dev/null 2>&1
me "$WINE" reg add 'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' /v LaunchTo /t REG_DWORD /d 2 /f >/dev/null 2>&1      # opens Quick access
rm -f "$C/t/deleted.txt" "$W/ctl/docs" "$W/ctl/ipc\$"; mv $NET/unc/srv/docs $NET/away; : > "$W/requests"
shown() { tr -d '\r' < "$W/fe.log" | awk '/quick access: .* folders, .* recent files/ { s = "" } /quick access (folder|file): /{ sub(/.*quick access /, ""); s = s $0 ";" } END { print s }' | sed 's/L"//g; s/"//g'; }
me env WINEDEBUG=trace+explorer "$WINE" explorer.exe >/dev/null 2>"$W/fe.log" & t0=$(date +%s%N)
i=0; while ! P window | grep -q '^ms=' && [ $i -lt 40 ]; do sleep 0.2; i=$((i + 1)); done; t=$((($(date +%s%N) - t0) / 1000000)); o=$(P window)
[ $t -lt 8000 ] && case "$o" in ms=?|ms=??|ms=???) true ;; *) false ;; esac && pass "File Explorer is there while a share does not answer (after $t ms, answers in $o)" \
    || { fail "File Explorer's window: after $t ms, $o"; me "$WINESERVER" -k; kill $XP $SP; exit 1; }
sleep 1; o=$(shown)
[ "$o" = "folder: pin (pinned);folder: pinned (pinned);folder: gone-pin (pinned);folder: often;folder: gone-often;folder: often;file: local.txt;file: gone.txt;file: here.txt;" ] \
    && pass "with everything nothing is known of, and without what is deleted here" || fail "shown first: $o"
[ "$(grep -c '^ask' "$W/requests")" = 1 ] && pass "the share was asked once" || fail "asked: $(tr '\n' ' ' < "$W/requests")"
rm -rf "$W"/files/docs/gone*; answer 'ipc$' refuse; answer docs ok; sleep 3; o=$(shown)
[ "$o" = "folder: pin (pinned);folder: pinned (pinned);folder: often;folder: often;file: local.txt;file: here.txt;" ] \
    && pass "when it answers, what is not on it goes" || fail "shown then: $o"
me "$WINESERVER" -k 2>/dev/null; kill $XP $SP 2>/dev/null; wait $XP 2>/dev/null
INNER
out=$(sudo -n -E unshare -n -m --propagation private -- sh "$W/inner.sh" "$W" "$WINE" "$WINESERVER" "$(id -u)" "$(id -g)" "$(id -un)" "$HOME")
printf '%s\n' "$out"
if printf '%s\n' "$out" | grep -q '^FAIL' || [ "$(printf '%s\n' "$out" | grep -c '^PASS')" != 5 ]; then echo "RESULT: FAIL"; exit 1; fi
echo "RESULT: PASS"
