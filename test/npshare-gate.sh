#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Notepad's last session with files on shares that do not answer (ledger i1836): the window reacts at once. It asked for
# each file before it read its first message, five seconds and more for every computer that was not there, at every start.
# test/npshare-daemon.py stands in for sg-netmountd and answers when the gate says so, in a network and mount namespace
# of the gate's own with a tmpfs on /run (the machine's /run/stained-glass-net is never touched); test/npshare-probe.c
# looks into Notepad:
#   - the window answers at once; each file has its tab in its old place, those still being opened marked; local ones and
#     the unsaved text kept for a file on a share are there; a file deleted since is left out, as before
#     (mutant SG_MUTANT_NP_RESTORE_BLOCKS)
#   - the shares are asked side by side (SG_MUTANT_NP_ONE_AFTER_ANOTHER)
#   - Ctrl+S on a tab without its text writes nothing (SG_MUTANT_NP_SAVES_OPENING), nor does typing go anywhere
#   - the text comes when the share answers; when it does not, the tab says so and choosing it tries again
#   - unsaved text is not written over by the file that comes late (SG_MUTANT_NP_LATE_OVERWRITES), and is saved in the
#     file's own encoding
#   - closed while files are still being opened: Notepad ends at once, the session and the unsaved text stay as they were,
#     also a file whose share is gone (SG_MUTANT_NP_FORGETS_GONE), or is on a drive mapped to one, or with no service for
#     shares at all; a deleted one is left out (SG_MUTANT_NP_GONE_BY_NAME)
#   - Undo in unsaved text does not lead to an empty document that would be saved over the file (SG_MUTANT_NP_UNDO_TO_EMPTY)
#   - the look at the file in front, every 1.5 s, does not stop Notepad when the share goes away, asks once at a time and
#     does not call the file deleted (SG_MUTANT_NP_CHECK_BLOCKS; ledger i1845)
# All mutants: programs/notepad/main.c.
#   WINE=... test/npshare-gate.sh       (needs sudo -n, unshare, Xvfb, python3)
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINE="$(cd "$(dirname "$WINE")" && pwd)/$(basename "$WINE")"
WINESERVER=$(sg_wineserver)
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
for t in Xvfb "$MINGW" python3 unshare setpriv; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
sudo -n true 2>/dev/null || { echo "SKIP: no sudo"; exit 77; }
W=$(mktemp -d /var/tmp/sg-npshare.XXXXXX) || exit 1
chmod 755 "$W"
cleanup() { sudo -n rm -rf "$W"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -municode -o "$W/probe.exe" "$HERE/npshare-probe.c" || { echo "FAIL  probe did not build"; exit 1; }
cp "$HERE/npshare-daemon.py" "$W/daemon.py"
mkdir -p "$W/ctl" "$W/files"
for s in one two three gone; do mkdir -p "$W/files/$s"; printf 'text of %s\r\n' "$s" > "$W/files/$s/$s.txt"; done
printf 'old line\r\n' | iconv -f UTF-8 -t UTF-16LE | { printf '\377\376'; cat; } > "$W/files/three/three.txt"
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
K='HKCU\Software\Microsoft\Notepad'
session() { me "$WINE" reg add "$K" /v sgSession /t REG_MULTI_SZ /d "$1" /f >/dev/null 2>&1; me "$WINE" reg add "$K" /v sgSessionActive /t REG_DWORD /d "$2" /f >/dev/null 2>&1; }
value() { me "$WINE" reg query "$K" /v "$1" 2>/dev/null | tr -d '\r' | sed -n "s/^ *$1 *REG_[A-Z_]* *//p"; }
P() { me timeout -s KILL 60 "$WINE" 'C:\probe.exe' "$@" 2>/dev/null | tr -d '\r'; }
np() { me "$WINE" notepad.exe >/dev/null 2>&1 & sleep "${1:-3}"; }
tab() { printf '%s\n' "$S" | sed -n "s/^tab $1 //p"; }
head1() { printf '%s\n' "$S" | head -1; }
until_open() { i=0; while S=$(P state) && ! tab "$1" | grep -q "^opening=$2 " && [ $i -lt 40 ]; do sleep 0.3; i=$((i + 1)); done; }
answer() { echo "$2" > "$W/ctl/$1.new"; mv "$W/ctl/$1.new" "$W/ctl/$1"; }
UNC='\\srv'

# --- the window is there, and so are the tabs
session "C:\\t\\a.txt\\0$UNC\\one\\one.txt\\0C:\\t\\deleted.txt\\0$UNC\\two\\two.txt\\0C:\\t\\b.txt" 1
np; S=$(P state); ms=$(head1 | sed 's/^ms=\([0-9]*\).*/\1/')
if [ "${ms:-9999}" -lt 500 ] 2>/dev/null; then pass "Notepad answers while two shares do not ($ms ms)"
else fail "Notepad does not react: $(head1)"; me "$WINESERVER" -k; kill $XP $SP; exit 1; fi
case "$(head1)" in *"tabs=4 cur=1 title=[one.txt (opening...) - "*"pane=[Opening this file."*'\one\one.txt]') pass "the tab in front says that its file is still being opened" ;; *) fail "$(head1)" ;; esac
o="$(tab 0)/$(tab 1)/$(tab 2)/$(tab 3)"
[ "$o" = "opening=0 modified=0 enc=0 text=[local a|]/opening=1 modified=0 enc=0 text=[]/opening=1 modified=0 enc=0 text=[]/opening=0 modified=0 enc=0 text=[local b|]" ] \
    && pass "each file has its place, the local ones their text, a deleted one is left out" || fail "tabs: $o"
[ "$(sort "$W/requests" | tr '\n' ' ')" = "ask one ask two " ] && pass "both shares were asked at the same time" || fail "requests: $(tr '\n' ' ' < "$W/requests")"

# --- nothing is written over
P type xyz >/dev/null; P cmd 0x102 >/dev/null      # Save
S=$(P state); case "$(tab 1)" in "opening=1 modified=0 "*"text=[]") pass "typing and saving there do nothing" ;; *) fail "after typing and saving: $(tab 1)" ;; esac
answer one ok; until_open 1 0
[ "$(tab 1)" = "opening=0 modified=0 enc=0 text=[text of one|]" ] && pass "the text comes when the share answers" || fail "late file: $(tab 1)"
case "$(head1)" in *"title=[one.txt - "*"pane=[]") ;; *) fail "after it came: $(head1)" ;; esac
sleep 1; [ "$(cat $NET/unc/srv/one/one.txt)" = "$(cat "$W/files/one/one.txt")" ] && pass "and the file on the share is what it was" || fail "the file on the share was written: [$(cat $NET/unc/srv/one/one.txt)]"

# --- a share that is not there
answer two gone; until_open 2 2; P cmd 0x18c >/dev/null; S=$(P state)      # Next tab: chosen, so it tries again (ntdll answers at once)
sleep 1; S=$(P state)
case "$(head1)" in *"cur=2 title=[two.txt (not available) - "*"pane=[This file could not be opened."*"try once more.]") pass "a tab whose share is not there says so" ;; *) fail "share gone: $(head1)" ;; esac
rm "$W/ctl/two"; sleep 10      # ntdll does not ask for the same share again for ten seconds
P cmd 0x18d 0x18c >/dev/null; sleep 1; S=$(P state); n=$(grep -c '^ask two' "$W/requests")
case "$n $(tab 2)" in "2 opening=1 "*) pass "choosing the tab asks for it again" ;; *) fail "asked $n times, $(tab 2)" ;; esac
answer two ok; until_open 2 0; [ "$(tab 2)" = "opening=0 modified=0 enc=0 text=[text of two|]" ] && pass "and it opens when the share is back" || fail "second try: $(tab 2)"
o=$(P close); case "$o" in gone*) ;; *) fail "closing: $o" ;; esac

# --- unsaved text for a file on a share, and closing while it is still being opened
D=$(find "$C/users" -maxdepth 4 -type d -path '*AppData/Local' | head -1); mkdir -p "$D/Stained Glass/Notepad/Unsaved"
printf 'my unsaved text\r\n' | iconv -f UTF-8 -t UTF-16LE | { printf '\377\376'; cat; } > "$D/Stained Glass/Notepad/Unsaved/tab0.txt"; chown -R "$U:$G" "$D/Stained Glass"
WD=$(me "$WINE" winepath -w "$D/Stained Glass/Notepad/Unsaved/tab0.txt" 2>/dev/null | tr -d '\r')
SESSION="C:\\t\\a.txt\\0$UNC\\three\\three.txt\\0$UNC\\gone\\gone.txt"
session "$SESSION" 0
me "$WINE" reg add "$K" /v sgUnsaved /t REG_MULTI_SZ /d "$(printf '%s\t%s' "$WD" "$UNC\\three\\three.txt")" /f >/dev/null 2>&1
np; S=$(P state)
[ "$(tab 1)" = "opening=3 modified=1 enc=0 text=[my unsaved text|]" ] && pass "unsaved text for a file on a share is there at once" || fail "unsaved text: $(tab 1)"
P cmd 0x110 0x110 >/dev/null; S=$(P state)      # Undo, once too often
case "$(tab 1)" in "opening=3 modified=1 "*"text=[my unsaved text|]") pass "Undo does not lead to an empty document that counts as saved" ;; *) fail "after Undo: $(tab 1)" ;; esac
answer gone gone; sleep 1
o=$(P close); case "$o" in "gone ms="????*) fail "closing while a file is being opened: $o" ;; gone*) pass "Notepad ends at once while a file is still being opened ($o)" ;; *) fail "closing while a file is being opened: $o" ;; esac
[ "$(value sgSession)" = "$SESSION" ] && pass "the session is as it was, with the file whose share is gone" || fail "session: $(value sgSession)"
k=$(value sgUnsaved | cut -f1); kf=$(me "$WINE" winepath -u "$k" 2>/dev/null | tr -d '\r')
[ "$(value sgUnsaved | cut -f2)" = "$UNC\\three\\three.txt" ] && [ "$(iconv -f UTF-16 -t UTF-8 "$kf" 2>/dev/null)" = "$(printf 'my unsaved text\r')" ] \
    && pass "and so is the unsaved text" || fail "unsaved: [$(value sgUnsaved)] [$(iconv -f UTF-16 -t UTF-8 "$kf" 2>/dev/null)]"
np; S=$(P state)      # that share is known to be gone by now: refused before the window comes up
case "$(head1)$(tab 2)" in *"tabs=3 "*"opening=2 "*) pass "a file whose share is refused at once keeps its tab too" ;; *) fail "refused at once: $(head1), $(tab 2)" ;; esac
answer three ok; until_open 1 0
[ "$(tab 1)" = "opening=0 modified=1 enc=2 text=[my unsaved text|]" ] && pass "it stays when the file comes, which tells its encoding" || fail "after the file came: $(tab 1)"
P cmd 0x110 0x102 >/dev/null; sleep 1; S=$(P state)
[ "$(iconv -f UTF-16 -t UTF-8 $NET/unc/srv/three/three.txt 2>/dev/null)" = "$(printf 'my unsaved text\r')" ] && case "$(head1)$(tab 1)" in *"cur=1 "*"modified=0 enc=2 "*) true ;; *) false ;; esac \
    && pass "and is saved in it" || fail "saved: $(od -c $NET/unc/srv/three/three.txt | head -2), $(tab 1)"
P close >/dev/null

# --- a file that is gone, and one whose place is gone: only the first is left out
R='HKCU\Network'
drive() { me "$WINE" reg add "$R\\$1" /v RemotePath /t REG_SZ /d "$UNC\\$2" /f >/dev/null 2>&1; }
drive H away; drive I here; drive J empty      # mapped; H: and I: have no letter now, J: is an empty folder where the share was
mkdir -p "$W/files/here" $NET/drives/"$U" $NET/unmounted; echo x > "$W/files/here/there.txt"; ln -s ../../unmounted "$NET/drives/$U/j:"
answer away gone; answer empty gone; answer here ok
session "H:\\one.txt\\0I:\\deleted.txt\\0I:\\there.txt\\0J:\\three.txt\\0Q:\\stick.txt\\0$UNC\\here\\deleted.txt" 0
np; S=$(P state); o=$(printf '%s\n' "$S" | sed -n 's/^tab [0-9] opening=\([0-9]\).*/\1/p' | tr '\n' ' '); P close >/dev/null
[ "$(value sgSession)" = 'H:\one.txt\0I:\there.txt\0J:\three.txt\0Q:\stick.txt' ] && [ "$o" = "2 2 2 2 " ] \
    && pass "files on mapped drives whose share is not connected stay, deleted ones are left out" || fail "mapped drives: [$(value sgSession)] $o"

# --- the look at the file in front while it is open
session "$UNC\\one\\one.txt" 0; np; until_open 0 0; sleep 3; S=$(P state)
case "$(head1)" in *"title=[one.txt - "*) ;; *) fail "the file in front: $(head1)" ;; esac
rm "$W/ctl/one"; mv $NET/unc/srv/one $NET/one.away; n=$(grep -c '^ask one' "$W/requests"); sleep 6; S=$(P state); m=$(grep -c '^ask one' "$W/requests")
ms=$(head1 | sed 's/^ms=\([0-9]*\).*/\1/')
[ $((m - n)) = 1 ] && [ "${ms:-9999}" -lt 500 ] && pass "Notepad reacts while its file's share does not, and asks once ($ms ms)" || fail "share went away: asked $((m - n)) times, $(head1)"
answer one gone; sleep 3; S=$(P state)
case "$(head1)$(tab 0)" in *"title=[one.txt - "*"opening=0 modified=0 "*) pass "and does not call the file deleted" ;; *) fail "share gone: $(head1) $(tab 0)" ;; esac
mv $NET/one.away $NET/unc/srv/one; rm $NET/unc/srv/one/one.txt; answer one ok; sleep 13; S=$(P state)
case "$(head1)$(tab 0)" in *"title=[*one.txt - "*"opening=0 modified=1 "*) pass "one that was deleted from the share it does" ;; *) fail "deleted: $(head1) $(tab 0)" ;; esac
me "$WINE" taskkill /F /IM notepad.exe >/dev/null 2>&1

# --- no sg-netmountd at all
kill $SP; rm -rf $NET/netmount.sock $NET/unc/srv
session "$UNC\\none\\file.txt\\0C:\\t\\a.txt" 0; np; S=$(P state); P close >/dev/null
case "$(tab 0) $(value sgSession)" in "opening=2 "*" $UNC\none\file.txt\0C:\t\a.txt") pass "with no service for shares the file stays too" ;; *) fail "no service: $(tab 0), $(value sgSession)" ;; esac
me "$WINESERVER" -k 2>/dev/null; kill $XP $SP 2>/dev/null; wait $XP 2>/dev/null
INNER
out=$(sudo -n -E unshare -n -m --propagation private -- sh "$W/inner.sh" "$W" "$WINE" "$WINESERVER" "$(id -u)" "$(id -g)" "$(id -un)" "$HOME")
printf '%s\n' "$out"
if printf '%s\n' "$out" | grep -q '^FAIL' || [ "$(printf '%s\n' "$out" | grep -c '^PASS')" != 23 ]; then echo "RESULT: FAIL"; exit 1; fi
echo "RESULT: PASS"
