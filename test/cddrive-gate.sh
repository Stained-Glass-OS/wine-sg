#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A CD drive with discs in it, and who may use it (patches/sg/drivers/9973, 3749), in a QA VM: the signed-in
# person (whom Linux lets use the drive: logind's ACL on /dev/sr0) opens it as \\.\X:, \\.\CdRomN and its volume
# name, reads its sectors, asks its table of contents and sends it SCSI commands, 64- and 32-bit; the disc
# changes and is ejected by a program; a command Linux keeps for privileged processes is refused although Wine's
# driver runs as the Windows system's account; another person and that account itself, whom Linux refuses the
# drive, are refused it under every name, also when they only ask what it is.
#
#   SG_VM_SSH="ssh -i KEY -p 2717 root@127.0.0.1" SG_VM_QMP=/path/qmp.sock SG_CD_USER=sguser test/cddrive-gate.sh
#
# The VM needs the build installed, a CD drive with the QEMU id "cd0" (-device ide-cd,...,id=cd0) and $SG_CD_USER
# signed in at the screen. The gate makes the discs and changes them over QMP. No device's permissions are changed.
# Mutant (dlls/ntdll/unix/file.c): SG_MUTANT_CD_NO_DEVICE_GIVEN. See also test/cdowner-gate.sh.
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
[ -n "${SG_VM_SSH:-}" ] && [ -n "${SG_VM_QMP:-}" ] && [ -n "${SG_CD_USER:-}" ] ||
    { echo "SKIP: SG_VM_SSH, SG_VM_QMP and SG_CD_USER (QA VM only)"; exit 77; }
for t in x86_64-w64-mingw32-gcc i686-w64-mingw32-gcc xorrisofs python3; do
    command -v "$t" >/dev/null || { echo "SKIP: $t not installed"; exit 77; }
done
vm() { $SG_VM_SSH "$@"; }
vm 'getfacl -cp /dev/sr0 2>/dev/null' | grep -q "^user:$SG_CD_USER:rw" ||
    { echo "SKIP: $SG_CD_USER is not signed in (no ACL on /dev/sr0)"; exit 77; }
T=$(mktemp -d /var/tmp/sg-cddrive.XXXXXX)
qmp() {  # qmp COMMAND JSON-ARGS
    python3 -I - "$SG_VM_QMP" "$1" "$2" <<'PY'
import json, socket, sys
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); s.settimeout(30); s.connect(sys.argv[1])
f = s.makefile("rw")
def cmd(name, args=None):
    f.write(json.dumps({"execute": name, **({"arguments": args} if args else {})}) + "\n"); f.flush()
    while True:
        m = json.loads(f.readline())
        if "event" not in m: return m
f.readline(); cmd("qmp_capabilities")
r = cmd(sys.argv[2], json.loads(sys.argv[3]))
print("error" if "error" in r else "ok")
PY
}
take_out() { vm 'umount /dev/sr0 2>/dev/null'; qmp eject '{"id":"cd0","force":true}' >/dev/null; sleep 8; }
insert() {
    qmp blockdev-change-medium '{"id":"cd0","filename":"'"$1"'","format":"raw","read-only-mode":"read-only"}' >/dev/null
    vm 'for i in $(seq 20); do findmnt -n /dev/sr0 >/dev/null && exit 0; sleep 1; done'
    sleep 4
}
cleanup() { take_out; vm 'rm -rf /srv/sg-cddrive-gate'; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -o "$T/cd64.exe" "$HERE/cddrive-probe.c" &&
TMPDIR=/var/tmp i686-w64-mingw32-gcc -O1 -o "$T/cd32.exe" "$HERE/cddrive-probe.c" &&
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -o "$T/mt64.exe" "$HERE/cdmediatypes-probe.c" &&
TMPDIR=/var/tmp i686-w64-mingw32-gcc -O1 -o "$T/mt32.exe" "$HERE/cdmediatypes-probe.c" ||
    { echo "FAIL  the probes did not build"; exit 1; }
for n in 1 2; do
    mkdir "$T/d$n"; echo "disc $n" > "$T/d$n/disc.txt"
    head -c $((n * 3000000)) /dev/urandom > "$T/d$n/data.bin"
    xorrisofs -quiet -R -J -V "SGDISC$n" -o "$T/disc$n.iso" "$T/d$n" || { echo "FAIL  no disc image"; exit 1; }
done
vm 'mkdir -p /srv/sg-cddrive-gate && chmod 755 /srv/sg-cddrive-gate' || { echo "FAIL  no ssh to the VM"; exit 1; }
for f in cd64 cd32 mt64 mt32; do vm "cat > /srv/sg-cddrive-gate/$f.exe" < "$T/$f.exe"; done
vm 'chmod 755 /srv/sg-cddrive-gate/*.exe; id bob >/dev/null 2>&1 || { useradd -m -s /bin/bash bob; getent group sgwine >/dev/null && adduser bob sgwine >/dev/null; }'
L=$(vm 'for l in /var/lib/stained-glass/prefix/dosdevices/?::; do [ "$(readlink $l)" = /dev/sr0 ] && basename $l | cut -c1; done')
[ -n "$L" ] || { echo "FAIL  the CD drive has no drive letter"; exit 1; }
PERMS=$(vm 'getfacl -cp /dev/sr0; stat -c "%U %G %a" /dev/sr0; id sgsystem')
run() {  # run USER EXE ARGS...
    u=$1; e=$2; shift 2
    vm "cd /tmp && timeout 180 runuser -u $u -- env -i HOME=\$(getent passwd $u | cut -d: -f6) USER=$u \
PATH=/opt/wine-sg/bin:/usr/bin:/bin WINEPREFIX=/var/lib/stained-glass/prefix WINEDEBUG=-all \
WINEDLLOVERRIDES=winemenubuilder.exe=d /opt/wine-sg/bin/wine /srv/sg-cddrive-gate/$e.exe $* 2>/dev/null | tr -d '\r'"
}
is() { [ "$2" = "$3" ] && pass "$1" || fail "$1: '$2', not '$3'"; }
k() { printf '%s\n' "$OUT" | grep -a "^$1=" | head -1 | sed "s/^$1=//"; }
sums() { python3 -I - "$1" <<'PY'
import sys
d = open(sys.argv[1], 'rb').read(); s = 0
for b in d: s = ((((s << 5) | (s >> 27)) & 0xffffffff) + b) & 0xffffffff
print('%d sum=%08x' % (len(d), s))
PY
}
disc() {  # disc N: the person reads disc N
    want=$(sums "$T/disc$1.iso")
    for a in 64 32; do
        OUT=$(run "$SG_CD_USER" cd$a "$L"); printf '%s\n' "$OUT" | sed 's/^/      /'
        for o in open open_device open_volume open_query; do is "disc $1, $a-bit: $o" "$(k $o)" ok; done
        is "... the volume descriptor" "$(k magic)" "CD001 label=SGDISC$1 "
        is "... every sector, the disc's own" "$(k disc)" "$want"
        is "... its table of contents" "$(k tracks)" "1-1 data=1"
        is "... SCSI INQUIRY: a CD drive" "$(k vendor)" "QEMU     peripheral=5"
        is "... not through a handle without write access" "$(k inquiry_readonly)" "error 5"
        [ "$(k privileged)" != ok ] && pass "... no command Linux keeps for privileged processes ($(k privileged))" ||
            fail "... a privileged SCSI command went through"
        is "... a duplicated handle" "$(k read_duplicate)" ok
        is "... an overlapped read" "$(k read_overlapped)" ok
    done
}
refused() {  # refused USER: Linux refuses USER the drive
    for a in 64 32; do
        OUT=$(run "$1" cd$a "$L")
        for o in open open_rw open_query open_device open_volume; do is "$1, $a-bit, is refused: $o" "$(k $o)" "error 5"; done
        is "... and reads nothing" "$(k magic)$(k disc)" ""
    done
}
empty() {
    for a in 64 32; do
        OUT=$(run "$SG_CD_USER" cd$a "$L")
        is "$1, $a-bit: the empty drive opens" "$(k open)" ok
        is "... no disc (ERROR_NOT_READY)" "$(k verify)" "error 21"
        run "$SG_CD_USER" mt$a empty | grep -qx 'RESULT: PASS' && pass "... no media type" || fail "... media types of an empty drive"
    done
}
take_out
empty "at first"
insert "$T/disc1.iso"
disc 1
[ "$L" != d ] || for a in 64 32; do
    is "$a-bit: IOCTL_STORAGE_GET_MEDIA_TYPES gives the disc's geometry" \
        "$(run "$SG_CD_USER" mt$a disc | grep -a '^storage:')" "storage: 1 error 0 size 24"
done
refused bob
refused sgsystem
take_out
insert "$T/disc2.iso"
disc 2
vm 'umount /dev/sr0 2>/dev/null'
OUT=$(run "$SG_CD_USER" cd32 "$L" eject); printf '%s\n' "$OUT" | sed 's/^/      /'
is "a program ejects the disc" "$(k eject)" ok
sleep 8
empty "ejected"
is "the drive's permissions and the system account's groups are what they were" \
    "$(vm 'getfacl -cp /dev/sr0; stat -c "%U %G %a" /dev/sr0; id sgsystem')" "$PERMS"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
