#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# USB and removable disks as PhysicalDriveN (patch 8434; ledger i1493), and
# the WMI storage classes (8436; i1494), in a QA VM:
#
#   - a USB disk plugged in is \\.\PhysicalDriveN, the whole disk (USB bus,
#     removable media), with the disk descriptor: SYSTEM (elevated programs)
#     reads it; an unelevated administrator and a standard user may not open
#     it for reading, nor ask its health; its volume (drive letter) is not
#     read raw through these paths by anyone (unchanged); unplugged, it is
#     gone; plugged in again, it is back;
#   - SMART through the bridge: ATA PASS-THROUGH in IOCTL_SCSI_PASS_THROUGH
#     reaches the device (QEMU's USB storage has no SAT: ERROR_IO_DEVICE; a
#     SAT bridge answers);
#   - Win32_DiskDrive (USB, Removable Media), Win32_DiskPartition per disk,
#     Win32_DiskDriveToDiskPartition, Win32_LogicalDiskToPartition (C: on its
#     partition), root\wmi MSStorageDriver_FailurePredictStatus/Data (SYSTEM:
#     the SATA disk; a standard user: none), root\Microsoft\Windows\Storage
#     MSFT_PhysicalDisk (health for SYSTEM, Unknown for a standard user).
#
# The VM needs the build installed, an AHCI SATA disk with a partition table,
# a QEMU block node "usb0" with no device (-blockdev ...,node-name=usb0: the gate
# plugs and unplugs it over QMP), "alice" in sg-admins. The gate WIPES the USB
# disk: give its serial to say it is a scratch disk.
#
#   SG_VM_SSH="ssh -i KEY -p 2717 root@127.0.0.1" SG_VM_QMP=/path/qmp.sock \
#   SG_USBDISK_SCRATCH=SGUSB0001 test/usbdisk-gate.sh
#
# Mutants: SG_MUTANT_NO_USB_DISKS (mountmgr.sys/unixlib.c),
# SG_MUTANT_REMOVABLE_VOLUME_PHYSICALDRIVE (mountmgr.sys/device.c),
# SG_MUTANT_WMI_PARTITION_PER_LETTER (wbemprox/builtin.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
[ -n "${SG_VM_SSH:-}" ] && [ -n "${SG_VM_QMP:-}" ] || { echo "SKIP: SG_VM_SSH and SG_VM_QMP (QA VM only)"; exit 77; }
[ -n "${SG_USBDISK_SCRATCH:-}" ] || { echo "SKIP: SG_USBDISK_SCRATCH (the scratch USB disk's serial) not set"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: mingw not installed"; exit 77; }
T=$(mktemp -d /var/tmp/sg-usbdisk.XXXXXX)
vm() { $SG_VM_SSH "$@"; }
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
unplug() { qmp device_del '{"id":"sgusbgate"}' >/dev/null; vm 'for i in $(seq 30); do ls /dev/disk/by-id/ | grep -q "usb-.*'"$SG_USBDISK_SCRATCH"'" || exit 0; sleep 1; done'; }
plug() {
    for i in 1 2 3 4 5 6 7 8 9 10; do  # QEMU lets the ID go a moment after device_del
        [ "$(qmp device_add '{"driver":"usb-storage","drive":"usb0","id":"sgusbgate","removable":true,"serial":"'"$SG_USBDISK_SCRATCH"'"}')" = ok ] && break
        sleep 1
    done
    vm 'for i in $(seq 30); do d=$(ls /dev/disk/by-id/ | grep "^usb-.*'"$SG_USBDISK_SCRATCH"'.*-0:0$" | head -1); [ -n "$d" ] && basename $(readlink -f /dev/disk/by-id/$d) && exit 0; sleep 1; done'
}
cleanup() { unplug; vm 'rm -rf /srv/sg-usbdisk-gate'; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O2 -o "$T/p.exe" "$HERE/rawdisk-probe.c" &&
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O2 -o "$T/w.exe" "$HERE/rawwrite-probe.c" || { echo "FAIL  probes did not build"; exit 1; }
vm 'mkdir -p /srv/sg-usbdisk-gate && chmod 755 /srv/sg-usbdisk-gate' || { echo "FAIL  no ssh to the VM"; exit 1; }
vm 'cat > /srv/sg-usbdisk-gate/p.exe' < "$T/p.exe"
vm 'cat > /srv/sg-usbdisk-gate/w.exe' < "$T/w.exe"
vm 'chmod 755 /srv/sg-usbdisk-gate/*.exe; id bob >/dev/null 2>&1 || { useradd -m -s /bin/bash bob; getent group sgwine >/dev/null && adduser bob sgwine >/dev/null; }'
run() {  # run USER EXE ARGS...
    u=$1; e=$2; shift 2
    vm "cd /tmp && timeout 180 runuser -u $u -- env -i HOME=\$(getent passwd $u | cut -d: -f6) USER=$u \
PATH=/opt/wine-sg/bin:/usr/bin:/bin WINEPREFIX=/var/lib/stained-glass/prefix WINEDEBUG=-all \
WINEDLLOVERRIDES=winemenubuilder.exe=d /opt/wine-sg/bin/wine $e $* 2>/dev/null | tr -d '\r'"
}
k() { printf '%s\n' "$1" | grep -a "^$2=" | head -1 | sed "s/^$2=//"; }
has() { printf '%s\n' "$2" | grep -q -- "$3" && pass "$1" || fail "$1: '$2'"; }
usbline() { printf '%s\n' "$1" | grep -a '\.descriptor=ok bus=7 ' | head -1 | sed 's/^drive\([0-9]*\)\..*/\1/'; }

# the scratch USB disk: a FAT partition, then plugged in again so it is mounted as a person's stick would be
unplug
D=$(plug)
[ -n "$D" ] || { echo "SKIP: the USB disk did not appear (is -drive id=usb0 there?)"; exit 77; }
vm "wipefs -q -a /dev/$D; printf 'label: dos\n,,c\n' | sfdisk -q /dev/$D >/dev/null 2>&1; udevadm settle; mkfs.vfat -n SGUSBGATE /dev/${D}1 >/dev/null; sync"
unplug
D=$(plug)
vm 'udevadm settle; for i in $(seq 20); do findmnt -n -S LABEL=SGUSBGATE >/dev/null && exit 0; sleep 1; done'; sleep 3
echo "scratch USB disk /dev/$D ($SG_USBDISK_SCRATCH), mounted at $(vm "findmnt -n -o TARGET /dev/${D}1")"

OUT=$(run sgsystem /srv/sg-usbdisk-gate/p.exe "")
printf '%s\n' "$OUT" | sed 's/^/      /'
N=$(usbline "$OUT")
[ -n "$N" ] && pass "the USB disk is PhysicalDrive$N" || fail "no PhysicalDrive on the USB bus"
NDRIVES=$(k "$OUT" drives)
g() { printf '%s\n' "$OUT" | grep -a "^drive$N\.$1=" | head -1 | sed "s/^drive$N\.$1=//"; }
has "... a removable disk, its serial number" "$(g descriptor)" "^ok bus=7 removable=1 product=.* serial=$SG_USBDISK_SCRATCH\$"
has "... the whole disk, its size" "$(g geometry)" "size=$(vm "blockdev --getsize64 /dev/$D") media=removable"
has "SYSTEM opens it" "$(g open)" '^ok'
has "... reads its sectors (the MBR's signature)" "$(g read_lba0)" '^ok signature=55aa'
has "... its partition table" "$(g layout)" '^ok style=mbr count=4'
has "no SMART_GET_VERSION on USB (as Windows' USB storage)" "$(g smart_version)" '^fail'
has "ATA PASS-THROUGH reaches the USB device (QEMU's bridge: no SAT, ERROR_IO_DEVICE)" "$(g sat_identify)" '^\(ok model=.\|fail error=1117\)'
OFF=$(vm "echo \$(( \$(cat /sys/class/block/${D}1/start) * 512 ))")
for u in alice bob; do
    OUT=$(run $u /srv/sg-usbdisk-gate/p.exe "")
    has "$u (not elevated) may not open the USB disk for reading" "$(g open)" '^fail error=5$'
    has "$u may not have its health" "$(g query_health)" '^refused error=5$'
    OUT=$(run $u /srv/sg-usbdisk-gate/w.exe vread $N $OFF 0)
    has "$u: the stick's volume is on PhysicalDrive$N (its extents)" "$(k "$OUT" volume)" '^\\\\?\\Volume'
    has "$u may not read the stick's volume raw" "$(printf '%s\n' "$OUT" | grep -a -E '^(vread|open)=')" '^\(vread\|open\)=fail'
done
WMI=$(vm "cd /tmp && timeout 120 runuser -u bob -- env -i HOME=/home/bob PATH=/opt/wine-sg/bin:/usr/bin:/bin \
WINEPREFIX=/var/lib/stained-glass/prefix WINEDEBUG=-all /opt/wine-sg/bin/wine wmic diskdrive get DeviceID,InterfaceType,MediaType 2>/dev/null | tr -d '\r'")
has "Win32_DiskDrive: the USB disk (USB, Removable Media)" "$(printf '%s\n' "$WMI" | grep -a "PHYSICALDRIVE$N ")" 'USB .*Removable Media'

unplug
OUT=$(run sgsystem /srv/sg-usbdisk-gate/p.exe "")
has "unplugged, PhysicalDrive$N is gone" "$(printf '%s\n' "$OUT" | grep -a -c '\.descriptor=ok bus=7 ')" '^0$'
has "... one disk fewer" "$(k "$OUT" drives)" "^$((NDRIVES - 1))\$"
D=$(plug)
vm 'udevadm settle'; sleep 3
OUT=$(run sgsystem /srv/sg-usbdisk-gate/p.exe "")
has "plugged in again, it is back" "$(printf '%s\n' "$OUT" | grep -a -c '\.descriptor=ok bus=7 ')" '^1$'

# the WMI storage classes
wmic_as() {  # wmic_as USER ARGS...
    u=$1; shift
    vm "cd /tmp && timeout 120 runuser -u $u -- env -i HOME=\$(getent passwd $u | cut -d: -f6) PATH=/opt/wine-sg/bin:/usr/bin:/bin \
WINEPREFIX=/var/lib/stained-glass/prefix WINEDEBUG=-all /opt/wine-sg/bin/wine wmic $* 2>/dev/null | tr -d '\r'"
}
SATA=$(vm 'for d in /sys/block/sd*; do readlink -f $d/device | grep -q /ata && basename $d && break; done')
OUT=$(run sgsystem /srv/sg-usbdisk-gate/p.exe "")
S=$(printf '%s\n' "$OUT" | grep -a '\.descriptor=ok bus=11 ' | head -1 | sed 's/^drive\([0-9]*\)\..*/\1/')
S1=$(vm "echo \$(( \$(cat /sys/class/block/${SATA}1/start) * 512 ))")
W=$(wmic_as bob partition get DeviceID,DiskIndex,StartingOffset)
printf '%s\n' "$W" | sed 's/^/      /'
has "Win32_DiskPartition: the SATA disk's first partition, where Linux has it" "$(printf '%s\n' "$W" | grep -a "^Disk #$S, Partition #0 ")" " $S1"
W=$(wmic_as bob path Win32_DiskDriveToDiskPartition get Antecedent,Dependent)
has "Win32_DiskDriveToDiskPartition: the SATA disk with its partition" "$(printf '%s\n' "$W" | grep -a "PHYSICALDRIVE$S")" "Disk #$S, Partition #0"
SYSPART=$(vm "findmnt -n -o SOURCE / | sed 's#/dev/##'")
SYSDISK=$(vm "basename \$(readlink -f /sys/class/block/$SYSPART/..)")
SYSOFF=$(vm "echo \$(( \$(cat /sys/class/block/$SYSPART/start) * 512 ))")
W=$(wmic_as bob path Win32_LogicalDiskToPartition get Antecedent,Dependent)
CPART=$(wmic_as bob partition get DeviceID,StartingOffset | grep -a " $SYSOFF" | sed 's/  .*//' | head -1)
has "Win32_LogicalDiskToPartition: C: on its partition ($CPART)" "$(printf '%s\n' "$W" | grep -a 'DeviceID="C:"')" "$CPART"
W=$(wmic_as sgsystem '/namespace:\\\\root\\wmi' path MSStorageDriver_FailurePredictStatus get InstanceName,PredictFailure)
printf '%s\n' "$W" | sed 's/^/      /'
has "MSStorageDriver_FailurePredictStatus for SYSTEM: the SATA disk, not failing" "$(printf '%s\n' "$W" | grep -a 'SCSI')" 'FALSE'
W=$(wmic_as sgsystem '/namespace:\\\\root\\wmi' path MSStorageDriver_FailurePredictData get Length)
has "MSStorageDriver_FailurePredictData for SYSTEM: 512 bytes of SMART data" "$(printf '%s\n' "$W" | grep -a -c '^512')" '^[1-9]'
W=$(wmic_as bob '/namespace:\\\\root\\wmi' path MSStorageDriver_FailurePredictStatus get InstanceName)
has "... none for a standard user" "$(printf '%s\n' "$W" | grep -a -c 'SCSI')" '^0$'
W=$(wmic_as sgsystem '/namespace:\\\\root\\Microsoft\\Windows\\Storage' path MSFT_PhysicalDisk get DeviceId,BusType,HealthStatus,MediaType)
printf '%s\n' "$W" | sed 's/^/      /'
has "MSFT_PhysicalDisk for SYSTEM: the SATA disk, SATA bus, healthy" "$(printf '%s\n' "$W" | awk -v s=$S '$2 == s')" '^11 *'"$S"' *0 '
has "... the USB disk, USB bus" "$(printf '%s\n' "$W" | awk -v s=$N '$2 == s')" '^7 '
W=$(wmic_as bob '/namespace:\\\\root\\Microsoft\\Windows\\Storage' path MSFT_PhysicalDisk get DeviceId,BusType,HealthStatus)
has "... for a standard user: the disks, health Unknown" "$(printf '%s\n' "$W" | awk -v s=$S '$2 == s')" '^11 *'"$S"' *5'
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
