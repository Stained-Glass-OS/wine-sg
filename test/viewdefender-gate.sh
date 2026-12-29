#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
SG_GATE_UNPRIV_MAPPED_OK=1   # root of a one-uid user namespace is the person: the case can be made as it is
. "$(dirname "$0")/view-unpriv.sh"
# SG Defender on execute and a user namespace (7910). "Wine's own files, root's, in folders that are root's
# all the way up" are not asked about. Whether a file is root's cannot be told by stat() inside a user
# namespace, so there the owner is the Wine server's answer, and an owner that cannot be learned is not root's:
#   - a program in lib/wine of a copy of Wine, run inside a user namespace in which every owner reads as
#     root's: it is asked about like any other program;
#   - the same without any namespace: asked about (the stand-in service hears the gate's Wine at all).
# A stand-in service (defender-exec-service.py) logs each request. No root, no sudo: started as root the gate
# runs as uid 65534 (view-unpriv.sh). It copies WINE's tree (links where it may, else 2 GB under /var/tmp).
#   WINE=/opt/wine-sg/bin/wine test/viewdefender-gate.sh     Mutant: SG_MUTANT_VIEW_OWNER_LOCAL (ntdll/unix/file.c)
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
for need in python3 x86_64-w64-mingw32-gcc unshare chroot; do command -v "$need" >/dev/null || { echo "SKIP: $need missing"; exit 77; }; done
SRC=$(CDPATH='' cd -- "$(dirname -- "$(readlink -f "$WINE")")/.." && pwd)
[ -d "$SRC/lib/wine/x86_64-windows" ] || { echo "SKIP: $WINE is not an installed tree (lib/wine)"; exit 77; }
unshare -r -m --propagation private sh -c 'mount -t tmpfs none /mnt' 2>/dev/null || { echo "SKIP: no user and mount namespaces here"; exit 77; }
T=$(mktemp -d /var/tmp/sg-viewdefender.XXXXXX); SP=""
trap '[ -n "$SP" ] && kill "$SP" 2>/dev/null; sg_kill_prefix "$T/home/.wine"; sg_kill_prefix "$T/home2/.wine"; chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT INT TERM
C=$T/wine
cp -al "$SRC" "$C" 2>/dev/null || { rm -rf "$C"; cp -a "$SRC" "$C" 2>/dev/null; } || { echo "SKIP: could not copy $SRC"; exit 77; }
find "$C" -type d -exec chmod u+w,go-w {} +
x86_64-w64-mingw32-gcc -O2 -w -o "$T/zzview.exe" "$HERE/viewdefender-probe.c" || { echo "FAIL  probe did not build"; exit 1; }
cp "$T/zzview.exe" "$C/lib/wine/x86_64-windows/zzview.exe"; chmod 644 "$C/lib/wine/x86_64-windows/zzview.exe"
export SG_DEFENDER_SOCKET="$T/def.sock" SG_DEFENDER_TIMEOUT_MS=5000 SG_WINE_VIEWS=0 SG_NS_SOCKET="$T/no-server"
export WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" DISPLAY=
python3 "$HERE/defender-exec-service.py" "$SG_DEFENDER_SOCKET" "$T/def.log" & SP=$!
n=0; while [ ! -S "$SG_DEFENDER_SOCKET" ] && [ $n -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
RC=0
pass() { echo "PASS  $*"; }
fail() { echo "FAIL  $*"; RC=1; }
asked() { grep -c 'zzview\.exe' "$T/def.log" 2>/dev/null; }

# --- no namespace: the person's file in their own copy
mkdir -p "$T/home2"
( export HOME="$T/home2" WINEPREFIX="$T/home2/.wine"
  timeout -s KILL 300 "$C/bin/wine" wineboot -i >/dev/null 2>&1; : > "$T/def.log"
  timeout -s KILL 60 "$C/bin/wine" "$(printf 'Z:%s' "$C/lib/wine/x86_64-windows/zzview.exe" | tr / '\\')" "$(printf 'Z:%s' "$T/ran-out.txt" | tr / '\\')" >/dev/null 2>&1
  timeout -s KILL 60 "$C/bin/wineserver" -k 2>/dev/null )
[ -s "$T/ran-out.txt" ] && pass "no namespace: the program in the copy's lib/wine runs" || fail "no namespace: the program did not run"
[ "$(asked)" -ge 1 ] && pass "no namespace: it is asked about ($(asked))" || fail "no namespace: not asked about (is the service heard at all?)"

# --- "root" in a user namespace, in a root directory of the person's own making
cat > "$T/inner.sh" <<X
export HOME=$T/home WINEPREFIX=$T/home/.wine XDG_RUNTIME_DIR=$T/home/run; mkdir -p -m 700 $T/home/run
echo "seen inside: / \$(stat -c %u:%a /) /wine \$(stat -c %u:%a /wine) lib/wine \$(stat -c %u:%a /wine/lib/wine/x86_64-windows) the program \$(stat -c %u:%a:%h /wine/lib/wine/x86_64-windows/zzview.exe)" > $T/seen.txt
timeout -s KILL 300 /wine/bin/wine wineboot -i > /dev/null 2>&1
: > $T/def.log
timeout -s KILL 60 /wine/bin/wine 'Z:\\wine\\lib\\wine\\x86_64-windows\\zzview.exe' '$(printf 'Z:%s' "$T/ran-in.txt" | tr / '\\')' > /dev/null 2>&1
cp $T/def.log $T/def-in.log
timeout -s KILL 60 /wine/bin/wineserver -k 2>/dev/null
X
cat > "$T/outer.sh" <<X
N=$T/root; mkdir -p \$N && mount -t tmpfs -o mode=755 none \$N || exit 97
for d in usr etc proc dev; do mkdir -p \$N/\$d && mount --rbind /\$d \$N/\$d || exit 97; done
for l in bin lib lib64 sbin; do [ -L /\$l ] && ln -s usr/\$l \$N/\$l || { mkdir -p \$N/\$l && mount --rbind /\$l \$N/\$l || exit 97; }; done
mkdir -p \$N/tmp \$N/wine \$N$T; chmod 1777 \$N/tmp
mount --rbind $C \$N/wine && mount --rbind $T \$N$T || exit 97
exec chroot \$N /bin/sh $T/inner.sh
X
mkdir -p "$T/home"
timeout -s KILL 500 unshare -r -m --propagation private sh "$T/outer.sh"; rc=$?
[ $rc = 97 ] && { echo "SKIP: could not make a root directory in a namespace here"; exit 77; }
cat "$T/seen.txt" 2>/dev/null
case "$(cat "$T/seen.txt" 2>/dev/null)" in
*"/ 0:755 /wine 0:755 lib/wine 0:755 the program 0:644:1") pass "inside, the program and every folder up to / read as root's, writable by root alone" ;;
*) fail "the case was not made: something does not read as root's inside" ;;
esac
[ -s "$T/ran-in.txt" ] && pass "\"root\" in a root directory of its own: the program runs" || fail "the program did not run inside"
n=$(grep -c 'zzview\.exe' "$T/def-in.log" 2>/dev/null)
[ "${n:-0}" -ge 1 ] && pass "...and is asked about: not taken for one of Wine's own, root's files ($n)" || fail "the program was NOT asked about: taken for Wine's own, root's file"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
