#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Jump Lists with documents on a share that does not answer (ledger i1844): the list opens in the taskbar's thread (and in
# Start's), which asked for every document first and stood still until each computer that was not there had failed. As
# test/npshare-gate.sh, with test/npshare-daemon.py in sg-netmountd's place; test/jumpshare-probe.c reads the list as the
# taskbar does:
#   - it is there at once, with the documents nothing is known of (mutants SG_MUTANT_JUMP_BLOCKS,
#     SG_MUTANT_JUMP_HIDES_UNKNOWN); one that was deleted is left out, on a disk and on a share that answers
#   - the share is asked once, not again for each time the list is opened meanwhile (SG_MUTANT_JUMP_ASKS_AGAIN)
#   - opening a document on it does not stop the caller either (SG_MUTANT_JUMP_OPENS_HERE), and one that is there opens
# All mutants: dlls/shell32/jumplist.c.
#   WINE=... test/jumpshare-gate.sh       (needs sudo -n, unshare, Xvfb, python3)
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINE="$(cd "$(dirname "$WINE")" && pwd)/$(basename "$WINE")"
WINESERVER=$(sg_wineserver)
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
for t in Xvfb "$MINGW" python3 unshare setpriv; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
sudo -n true 2>/dev/null || { echo "SKIP: no sudo"; exit 77; }
W=$(mktemp -d /var/tmp/sg-jumpshare.XXXXXX) || exit 1
chmod 755 "$W"
cleanup() { sudo -n rm -rf "$W"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -municode -o "$W/probe.exe" "$HERE/jumpshare-probe.c" -lole32 -lshell32 -luuid || { echo "FAIL  probe did not build"; exit 1; }
cp "$HERE/npshare-daemon.py" "$W/daemon.py"
mkdir -p "$W/ctl" "$W/files"
mkdir -p "$W/files/docs"; for d in here gone; do echo "$d" > "$W/files/docs/$d.sgj"; done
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
quick() { m=$(printf '%s' "$1" | sed 's/^ms=\([0-9]*\).*/\1/'); [ "${m:-9999}" -lt 400 ] 2>/dev/null; }
UNC='\\srv\docs'
me "$WINE" reg add 'HKLM\Software\Classes\.sgj' /ve /d SgJump /f >/dev/null 2>&1
me "$WINE" reg add 'HKLM\Software\Classes\SgJump\shell\open\command' /ve /d '"C:\probe.exe" opened "%1"' /f >/dev/null 2>&1
echo a > "$C/t/local.sgj"; echo b > "$C/t/deleted.sgj"; chown -R "$U:$G" "$C/t"
answer 'ipc$' refuse; answer docs ok
P add Test.App 'C:\t\deleted.sgj' "$UNC\\gone.sgj" "$UNC\\here.sgj" 'C:\t\local.sgj'
rm "$C/t/deleted.sgj" $NET/unc/srv/docs/gone.sgj
o=$(P list Test.App); case "$o" in *" Recent:[local.sgj][here.sgj]") pass "the documents that are there, the last one first ($o)" ;; *) fail "all answers: $o" ;; esac
P open Test.App 2 >/dev/null; case "$(cat "$C/opened.txt" 2>/dev/null | tr -d '\r')" in "$UNC\\here.sgj") pass "one on the share opens" ;; *) fail "opened: $(cat "$C/opened.txt" 2>/dev/null)" ;; esac

rm "$W/ctl/docs" "$W/ctl/ipc\$"; mv $NET/unc/srv/docs $NET/away; : > "$W/requests"
o=$(P list Test.App 4); n=$(grep -c '^ask docs' "$W/requests"); quick "$o" && case "$o" in *" Recent:[local.sgj][here.sgj][gone.sgj]") true ;; *) false ;; esac \
    && pass "the list is there at once while the share does not answer, with what is on it ($o)" || fail "share silent: $o"
[ "$n" = 1 ] && pass "opened four times, it asks the share once" || fail "asked $n times"
o=$(P open Test.App 2); quick "$o" && pass "nor does opening a document there keep the caller waiting ($o)" || fail "opening from a silent share: $o"
answer 'ipc$' gone; answer docs gone; sleep 1
o=$(P list Test.App); quick "$o" && case "$o" in *"[here.sgj][gone.sgj]") true ;; *) false ;; esac \
    && pass "with the share gone the documents are listed still" || fail "share gone: $o"
me "$WINESERVER" -k 2>/dev/null; kill $XP $SP 2>/dev/null; wait $XP 2>/dev/null
INNER
out=$(sudo -n -E unshare -n -m --propagation private -- sh "$W/inner.sh" "$W" "$WINE" "$WINESERVER" "$(id -u)" "$(id -g)" "$(id -un)" "$HOME")
printf '%s\n' "$out"
if printf '%s\n' "$out" | grep -q '^FAIL' || [ "$(printf '%s\n' "$out" | grep -c '^PASS')" != 6 ]; then echo "RESULT: FAIL"; exit 1; fi
echo "RESULT: PASS"
