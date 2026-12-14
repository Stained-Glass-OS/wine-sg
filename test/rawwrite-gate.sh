#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Writing disks and volumes, with Windows' guards; volume reads; the MBR's
# logical partitions; the DIRECT pass-throughs (patches 8431-8434, sg-session's
# sg-diskio open rw / unmount / rescan; ledger i1490, i1491, i1492, i1495):
#
#   - an elevated program (SYSTEM) writes a disk's sectors -- not those of a
#     partition Linux has mounted (ERROR_ACCESS_DENIED, as Windows refuses a
#     mounted volume's sectors); a volume's are written once it is locked
#     (FSCTL_LOCK_VOLUME unmounts it; a busy one cannot be locked) or
#     dismounted (FSCTL_DISMOUNT_VOLUME, even busy); a system mount is never
#     unmounted; a lock keeps other handles out until it is released or closed;
#   - volumes (\\.\C:, \\?\Volume{...}) are read raw by SYSTEM and refused to
#     an unelevated administrator and a standard user; Win32_LogicalDisk still
#     has their size for a standard user;
#   - IOCTL_DISK_GET_DRIVE_LAYOUT(_EX) lists an extended partition's logical
#     ones; IOCTL_DISK_UPDATE_PROPERTIES rereads the table;
#   - IOCTL_ATA_PASS_THROUGH_DIRECT and IOCTL_SCSI_PASS_THROUGH_DIRECT put the
#     data in the caller's own buffer (64- and 32-bit).
#
# QA VM only, and it WIPES the VM's emulated SATA disk: give that disk's serial
# number to say it is a scratch disk (the gate refuses any other):
#
#   SG_VM_SSH="ssh -i KEY -p 2717 root@127.0.0.1" SG_RAWWRITE_SCRATCH=SGSATA0001 test/rawwrite-gate.sh
#
# The VM needs the build installed, an AHCI SATA disk, "alice" in sg-admins
# (the gate makes "bob"). Skips (77) without them. Mutants:
# SG_MUTANT_VOLUME_OPEN_TO_ALL, SG_MUTANT_WRITE_MOUNTED,
# SG_MUTANT_NO_LOGICAL_PARTITIONS, SG_MUTANT_NO_DIRECT_PASS_THROUGH,
# SG_MUTANT_NO_REMOUNT (mountmgr.sys/device.c), SG_MUTANT_VOLUME_FSCTL_STUB
# (ntdll/unix/file.c). A lock's or dismount's volume is mounted again as it
# was once unlocked or closed (8435).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
[ -n "${SG_VM_SSH:-}" ] || { echo "SKIP: SG_VM_SSH not set (this gate runs in a QA VM)"; exit 77; }
[ -n "${SG_RAWWRITE_SCRATCH:-}" ] || { echo "SKIP: SG_RAWWRITE_SCRATCH (the scratch SATA disk's serial) not set"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null && command -v i686-w64-mingw32-gcc >/dev/null ||
    { echo "SKIP: mingw not installed"; exit 77; }
T=$(mktemp -d /var/tmp/sg-rawwrite.XXXXXX)
trap 'rm -rf "$T"' EXIT INT TERM
vm() { $SG_VM_SSH "$@"; }
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O2 -o "$T/w64.exe" "$HERE/rawwrite-probe.c" &&
TMPDIR=/var/tmp i686-w64-mingw32-gcc -O2 -o "$T/w32.exe" "$HERE/rawwrite-probe.c" || { echo "FAIL  probe did not build"; exit 1; }
vm 'mkdir -p /srv/sg-rawwrite-gate && chmod 755 /srv/sg-rawwrite-gate' || { echo "FAIL  no ssh to the VM"; exit 1; }
vm 'cat > /srv/sg-rawwrite-gate/w64.exe' < "$T/w64.exe"
vm 'cat > /srv/sg-rawwrite-gate/w32.exe' < "$T/w32.exe"
vm 'chmod 755 /srv/sg-rawwrite-gate/*.exe; id bob >/dev/null 2>&1 || { useradd -m -s /bin/bash bob; getent group sgwine >/dev/null && adduser bob sgwine >/dev/null; }'
p() {  # p USER EXE ARGS...
    u=$1; e=$2; shift 2
    vm "cd /tmp && timeout 180 runuser -u $u -- env -i HOME=\$(getent passwd $u | cut -d: -f6) USER=$u \
PATH=/opt/wine-sg/bin:/usr/bin:/bin WINEPREFIX=/var/lib/stained-glass/prefix WINEDEBUG=-all \
WINEDLLOVERRIDES=winemenubuilder.exe=d /opt/wine-sg/bin/wine /srv/sg-rawwrite-gate/$e $* 2>/dev/null | tr -d '\r'"
}
k() { printf '%s\n' "$1" | grep -a "^$2=" | head -1 | sed "s/^$2=//"; }
has() { printf '%s\n' "$2" | grep -q -- "$3" && pass "$1" || fail "$1: '$2'"; }

D=$(vm 'for d in /sys/block/sd*; do readlink -f $d/device | grep -q /ata && basename $d && break; done')
[ -n "$D" ] || { echo "SKIP: no SATA disk in the VM"; exit 77; }
SER=$(vm "udevadm info -q property -n /dev/$D | sed -n 's/^ID_SERIAL_SHORT=//p'")
[ "$SER" = "$SG_RAWWRITE_SCRATCH" ] || { echo "SKIP: /dev/$D is '$SER', not the scratch disk $SG_RAWWRITE_SCRATCH"; exit 77; }
vm "findmnt -rn -o SOURCE | grep -q '^/dev/$D'" && { echo "SKIP: /dev/$D has something mounted"; exit 77; }
N=$(vm "for x in /sys/block/*; do n=\$(basename \$x); case \$n in sd*|vd*|hd*|xvd*|nvme*n*|mmcblk*) ;; *) continue;; esac; \
[ \"\$(cat \$x/removable)\" = 1 ] && continue; [ \"\$(cat \$x/size)\" = 0 ] && continue; readlink -f \$x/device | grep -q /usb && continue; \
echo \"\$(readlink -f \$x) \$n\"; done | sort | awk -v d=$D '\$2 == d { print NR - 1 }'")
echo "scratch disk /dev/$D ($SER) = PhysicalDrive$N"

# the scratch disk: MBR, a primary, an extended one with two logical ones, ext4 on each
vm "wipefs -q -a /dev/$D; printf 'label: dos\n,200M,83\n,,5\n,300M,83\n,300M,83\n' | sfdisk -q /dev/$D >/dev/null 2>&1; udevadm settle; \
for x in 1 5 6; do mkfs.ext4 -q -F -L sgrw\$x /dev/$D\$x; done; udevadm settle; sleep 3"
st() { vm "echo \$(( \$(cat /sys/class/block/$D$1/start) * 512 ))"; }
S1=$(st 1); S5=$(st 5); S6=$(st 6); L1=$((S1 / 512)); L5=$((S5 / 512))
direct() { vm "dd if=/dev/$1 bs=512 skip=$2 count=1 iflag=direct 2>/dev/null | head -c 2 | od -An -tx1 | tr -d ' \n'"; }

OUT=$(p sgsystem w64.exe layout $N)
printf '%s\n' "$OUT" | sed 's/^/      /'
has "IOCTL_DISK_GET_DRIVE_LAYOUT_EX: the primary, the extended one and two logical ones (3 groups of 4)" "$(k "$OUT" layout)" '^ok style=0 count=12$'
has "... three numbered partitions" "$(k "$OUT" numbered)" '^3$'
has "... the first logical one where Linux has it" "$(printf '%s\n' "$OUT" | grep -a 'number:2 type:83')" "start:$S5 "
has "... the second" "$(printf '%s\n' "$OUT" | grep -a 'number:3 type:83')" "start:$S6 "
has "IOCTL_DISK_GET_DRIVE_LAYOUT (the old form)" "$(k "$OUT" oldlayout)" '^ok count=12$'

OUT=$(p sgsystem w64.exe vread $N $S1 2)
has "SYSTEM reads a volume raw (its ext4 superblock's magic)" "$(k "$OUT" vread)" '^ok bytes56=53ef$'

OUT=$(p sgsystem w64.exe dwrite $N $((L1 + 100)) a5)
has "SYSTEM writes a disk's sectors (an unmounted partition's)" "$(k "$OUT" dwrite)" '^ok error=0$'
has "... they are on the disk" "$(direct $D $((L1 + 100)))" '^a5a5$'

vm "mkdir -p /mnt/sg-rawwrite /srv/sg-rawwrite-sys; mount -o noatime /dev/${D}1 /mnt/sg-rawwrite"
OUT=$(p sgsystem w64.exe dwrite $N $((L1 + 101)) a6)
has "not a mounted partition's: ERROR_ACCESS_DENIED" "$(k "$OUT" dwrite)" '^fail error=5$'
has "... nothing written" "$(direct $D $((L1 + 101)))" '^0000$'
OUT=$(p sgsystem w64.exe dwrite $N $((L5 + 100)) a7)
has "... another, unmounted partition of the same disk is written" "$(k "$OUT" dwrite)" '^ok error=0$'
OUT=$(p sgsystem w64.exe vwrite $N $S1 3000 b1 none)
has "a mounted volume is not written unlocked" "$(k "$OUT" vwrite)" '^fail error=5$'
OUT=$(p sgsystem w64.exe vwrite $N $S1 3000 b2 lock)
has "FSCTL_LOCK_VOLUME on a mounted (not busy) volume" "$(k "$OUT" lock)" '^ok error=0$'
has "... then it is written" "$(k "$OUT" vwrite)" '^ok error=0$'
has "... and unlocked" "$(k "$OUT" unlock)" '^ok error=0$'
has "... and once unlocked, Linux has it mounted again where it was, as it was (noatime)" \
    "$(vm "findmnt -n -o TARGET,OPTIONS /dev/${D}1")" '^/mnt/sg-rawwrite .*noatime'
has "... the sector is on the volume" "$(direct ${D}1 3000)" '^b2b2$'

vm "mount /dev/${D}5 /srv/sg-rawwrite-sys"
OUT=$(p sgsystem w64.exe vwrite $N $S5 3000 c1 lock)
has "a system mount (not under /media, /run/media, /mnt) is not locked" "$(k "$OUT" lock)" '^fail error=5$'
OUT=$(p sgsystem w64.exe vwrite $N $S5 3000 c2 dismount)
has "... nor dismounted" "$(k "$OUT" dismount)" '^fail error=5$'
has "... and stays mounted" "$(vm "findmnt -n /dev/${D}5 >/dev/null && echo mounted")" '^mounted$'
vm "umount /srv/sg-rawwrite-sys"

vm "findmnt -n /dev/${D}1 >/dev/null || mount /dev/${D}1 /mnt/sg-rawwrite; (cd /mnt/sg-rawwrite && exec sleep 300) >/dev/null 2>&1 & echo \$! > /tmp/sg-rawwrite-busy"
OUT=$(p sgsystem w64.exe vwrite $N $S1 3001 c3 lock)
has "a busy volume is not locked" "$(k "$OUT" lock)" '^fail error=5$'
has "... and stays mounted" "$(vm "findmnt -n /dev/${D}1 >/dev/null && echo mounted")" '^mounted$'
OUT=$(p sgsystem w64.exe vwrite $N $S1 3001 c4 dismount)
has "FSCTL_DISMOUNT_VOLUME takes a busy volume away" "$(k "$OUT" dismount)" '^ok error=0$'
has "... then it is written" "$(k "$OUT" vwrite)" '^ok error=0$'
has "... and once its handle is closed, it is mounted again" "$(vm "findmnt -n -o TARGET /dev/${D}1 | head -1")" '^/mnt/sg-rawwrite$'
vm 'kill $(cat /tmp/sg-rawwrite-busy) 2>/dev/null; rm -f /tmp/sg-rawwrite-busy'

OUT=$(p sgsystem w64.exe lockpair $N $S1)
has "a locked volume: its own handle reads" "$(k "$OUT" own_read)" '^ok'
has "... another handle may not read" "$(k "$OUT" other_read)" '^fail error=5$'
has "... nor lock it" "$(k "$OUT" other_lock)" '^fail error=5$'
has "... until the lock's handle is closed" "$(k "$OUT" after_close_read)" '^ok'

OUT=$(p sgsystem w64.exe update $N)
has "IOCTL_DISK_UPDATE_PROPERTIES" "$(k "$OUT" update)" '^ok'
for e in w64.exe w32.exe; do
    OUT=$(p sgsystem $e direct $N)
    has "$e: IOCTL_ATA_PASS_THROUGH_DIRECT IDENTIFY into the caller's buffer" "$(k "$OUT" ata_direct)" "^ok model=$(vm "sed 's/ *\$//' /sys/block/$D/device/model")\$"
    has "$e: IOCTL_SCSI_PASS_THROUGH_DIRECT (ATA_16)" "$(k "$OUT" scsi_direct)" '^ok model=.'
done

# (the system disk is never a target here, not even to be refused: a mutant would write it)
SYSPART=$(vm "findmnt -n -o SOURCE / | sed 's#/dev/##'")

for u in alice bob; do
    OUT=$(p $u w64.exe vopen $N $S1)
    has "$u (not elevated) may not open a volume for reading" "$(k "$OUT" vopen)" '^fail error=5$'
    OUT=$(p $u w64.exe dwrite $N $((L5 + 200)) 11)
    has "$u may not write a disk" "$(k "$OUT" dwrite)" '^fail error=5$'
done
SZ=$(vm "cd /tmp && timeout 120 runuser -u bob -- env -i HOME=/home/bob PATH=/opt/wine-sg/bin:/usr/bin:/bin \
WINEPREFIX=/var/lib/stained-glass/prefix WINEDEBUG=-all /opt/wine-sg/bin/wine wmic logicaldisk get DeviceID,Size 2>/dev/null | tr -d '\r' | grep '^C:'")
SZ=$(printf '%s' "$SZ" | awk '{ print $2 }')
REAL=$(vm "blockdev --getsize64 /dev/$SYSPART")
[ -n "$SZ" ] && [ "$SZ" -gt $((REAL / 2)) ] && pass "Win32_LogicalDisk: C:'s size for a standard user ($SZ)" || fail "Win32_LogicalDisk C: size for bob: '$SZ' (partition $REAL)"

vm '[ -f /tmp/sg-rawwrite-busy ] && kill $(cat /tmp/sg-rawwrite-busy) 2>/dev/null; rm -f /tmp/sg-rawwrite-busy; sleep 1
for m in /mnt/sg-rawwrite /srv/sg-rawwrite-sys; do while umount $m 2>/dev/null; do :; done; done
rmdir /mnt/sg-rawwrite /srv/sg-rawwrite-sys 2>/dev/null; rm -rf /srv/sg-rawwrite-gate' 
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
