#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# PowerShell's storage cmdlets over wine-sg's root\Microsoft\Windows\Storage
# classes (patch 8437; sg-session's Storage module; ledger i1501), in a QA VM:
#
#   - Get-Disk, Get-Partition, Get-Volume, Get-PhysicalDisk answer from the
#     machine's disks, for anyone (as on Windows): numbers, models, serials,
#     partition styles and offsets, C:'s partition and volume, bus and media;
#   - Get-StorageReliabilityCounter: an administrator gets a disk's counters
#     (the SATA disk's SMART temperature and power-on hours, the NVMe disk's
#     health log temperature); a standard user gets PermissionDenied, and
#     Get-PhysicalDisk's HealthStatus Unknown;
#   - root\wmi MSStorageDriver_FailurePredictStatus has the NVMe disk too.
#
# The VM needs wine-sg and sg-session as built here, PowerShell 7 (sg-install-apps),
# an AHCI SATA disk and an NVMe disk, each with a partition table, "bob" (made if missing).
#
#   SG_VM_SSH="ssh -i KEY -p 2717 root@127.0.0.1" test/storageps-gate.sh
#
# Mutants: SG_MUTANT_WMI_NO_STORAGE_CLASSES, SG_MUTANT_WMI_NO_NVME_SMART (wbemprox/builtin.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
[ -n "${SG_VM_SSH:-}" ] || { echo "SKIP: SG_VM_SSH not set (this gate runs in a QA VM)"; exit 77; }
vm() { $SG_VM_SSH "$@"; }
vm 'test -e "/var/lib/stained-glass/prefix/drive_c/Program Files/PowerShell/7/pwsh.exe"' || { echo "SKIP: no PowerShell 7 in the VM"; exit 77; }
vm 'id bob >/dev/null 2>&1 || { useradd -m -s /bin/bash bob; getent group sgwine >/dev/null && adduser bob sgwine >/dev/null; }; mkdir -p /srv/sg-storageps-gate; chmod 755 /srv/sg-storageps-gate'
vm 'cat > /srv/sg-storageps-gate/q.ps1; chmod 644 /srv/sg-storageps-gate/q.ps1' <<'PS'
$ErrorActionPreference = 'Continue'
foreach ($d in Get-Disk) { "disk$($d.Number)=$($d.FriendlyName)|$($d.SerialNumber)|$($d.PartitionStyle)|$($d.Size)|$($d.BusType)|$($d.HealthStatus)" }
foreach ($p in Get-Partition) { "part$($p.DiskNumber).$($p.Offset)=$($p.PartitionNumber)|$($p.Type)|$([string]$p.DriveLetter)|$($p.Size)" }
$c = Get-Partition -DriveLetter C
"cpart=$($c.DiskNumber)|$($c.Offset)"
$v = Get-Partition -DriveLetter C | Get-Volume
"cvol=$($v.DriveLetter)|$($v.DriveType)|$($v.Size)"
foreach ($p in Get-PhysicalDisk) { "phys$($p.DeviceId)=$($p.MediaType)|$($p.BusType)|$($p.HealthStatus)|$($p.SerialNumber)" }
$e = $null
foreach ($r in Get-PhysicalDisk | Get-StorageReliabilityCounter -ErrorVariable e -ErrorAction SilentlyContinue) { "rel$($r.DeviceId)=$($r.Temperature)|$($r.PowerOnHours)|$($r.Wear)" }
"relerrors=$($e.Count)|$(if ($e) { $e[0].CategoryInfo.Category })"
$l = New-Object -ComObject WbemScripting.SWbemLocator
foreach ($o in $l.ConnectServer('.', 'root\wmi').ExecQuery('SELECT * FROM MSStorageDriver_FailurePredictStatus')) { "predict=" + $o.Properties_.Item('InstanceName').Value }
"done=1"
PS
q() { vm "cd /tmp && timeout 600 runuser -u $1 -- env HOME=\$(getent passwd $1 | cut -d: -f6) /usr/bin/powershell -NoProfile -File 'Z:\\srv\\sg-storageps-gate\\q.ps1' 2>/dev/null | tr -d '\r'"; }
k() { printf '%s\n' "$1" | grep -a "^$2=" | head -1 | sed "s/^$2=//"; }
has() { printf '%s\n' "$2" | grep -q -- "$3" && pass "$1" || fail "$1: '$2'"; }

# what Linux says
idx() {  # PhysicalDrive number of a disk (the machine's disks, sysfs order)
    vm "for x in /sys/block/*; do n=\$(basename \$x); case \$n in sd*|vd*|hd*|xvd*|nvme*n*|mmcblk*) ;; *) continue;; esac; \
[ \"\$(cat \$x/size)\" = 0 ] && continue; e=0; [ \"\$(cat \$x/removable)\" = 1 ] && e=1; readlink -f \$x/device | grep -q /usb && e=1; \
echo \"\$e \$(readlink -f \$x) \$n\"; done | sort | awk -v d=$1 '\$3 == d { print NR - 1 }'"
}
SATA=$(vm 'for d in /sys/block/sd*; do readlink -f $d/device | grep -q /ata && basename $d && break; done')
NVME=$(vm 'ls -d /sys/block/nvme*n1 2>/dev/null | head -1 | xargs -r basename')
[ -n "$SATA" ] && [ -n "$NVME" ] || { echo "SKIP: the VM needs a SATA (AHCI) and an NVMe disk"; exit 77; }
S=$(idx $SATA); N=$(idx $NVME)
SMODEL=$(vm "sed 's/ *\$//' /sys/block/$SATA/device/model"); NMODEL=$(vm "sed 's/ *\$//' /sys/block/$NVME/device/model")
SLABEL=$(vm "sfdisk -d /dev/$SATA 2>/dev/null | sed -n 's/^label: //p'" | tr 'a-z' 'A-Z' | sed 's/DOS/MBR/')
S1=$(vm "echo \$(( \$(cat /sys/class/block/${SATA}1/start) * 512 ))")
SYSPART=$(vm "findmnt -n -o SOURCE / | sed 's#/dev/##'"); SYSDISK=$(vm "basename \$(readlink -f /sys/class/block/$SYSPART/..)")
SYSN=$(idx $SYSDISK); SYSOFF=$(vm "echo \$(( \$(cat /sys/class/block/$SYSPART/start) * 512 ))")
echo "VM: SATA $SATA = Disk $S ($SMODEL, $SLABEL); NVMe $NVME = Disk $N; C: on Disk $SYSN at $SYSOFF"

OUT=$(q sgsystem)
printf '%s\n' "$OUT" | sed 's/^/      /'
has "PowerShell ran the cmdlets (SYSTEM)" "$(k "$OUT" done)" '^1$'
has "Get-Disk: the SATA disk, its model, serial and partition style" "$(k "$OUT" disk$S)" "^$SMODEL|.\+|$SLABEL|$(vm "blockdev --getsize64 /dev/$SATA")|SATA|Healthy\$"
has "Get-Disk: the NVMe disk" "$(k "$OUT" disk$N)" "^$NMODEL|.*|NVMe|"
has "Get-Partition: the SATA disk's first partition, where Linux has it" "$(k "$OUT" "part$S.$S1")" '^1|'
has "Get-Partition -DriveLetter C: its disk and offset" "$(k "$OUT" cpart)" "^$SYSN|$SYSOFF\$"
has "... and its row has the letter" "$(k "$OUT" "part$SYSN.$SYSOFF")" '|C|'
has "Get-Partition | Get-Volume: C:, a fixed volume with a size" "$(k "$OUT" cvol)" '^C|Fixed|[1-9]'
has "Get-PhysicalDisk: the SATA disk, a spinning (QEMU) disk, healthy" "$(k "$OUT" phys$S)" '^HDD|SATA|Healthy|'
has "Get-PhysicalDisk: the NVMe disk, an SSD" "$(k "$OUT" phys$N)" '^SSD|NVMe|Healthy|'
has "Get-StorageReliabilityCounter: the SATA disk's SMART temperature and power-on hours" "$(k "$OUT" rel$S)" '^[1-9][0-9]*|[0-9]\+|'
has "Get-StorageReliabilityCounter: the NVMe disk's health log temperature" "$(k "$OUT" rel$N)" '^[1-9][0-9]*|'
has "... no access errors for SYSTEM" "$(k "$OUT" relerrors)" '^0|'
has "MSStorageDriver_FailurePredictStatus: the NVMe disk too" "$(printf '%s\n' "$OUT" | grep -a -c '^predict=.*Ven_NVMe')" '^1$'

OUT=$(q bob)
printf '%s\n' "$OUT" | grep -a -E '^(disk|phys|rel|cpart)' | sed 's/^/      /'
has "a standard user: Get-Disk answers" "$(k "$OUT" disk$S)" "^$SMODEL|"
has "... Get-Partition -DriveLetter C" "$(k "$OUT" cpart)" "^$SYSN|$SYSOFF\$"
has "... Get-PhysicalDisk's health is Unknown (SMART is an administrator's)" "$(k "$OUT" phys$S)" '^HDD|SATA|Unknown|'
has "... no reliability counters" "$(printf '%s\n' "$OUT" | grep -a -c '^rel[0-9]')" '^0$'
has "... but PermissionDenied for each disk" "$(k "$OUT" relerrors)" '^[1-9][0-9]*|PermissionDenied$'
has "... nor MSStorageDriver_FailurePredictStatus" "$(printf '%s\n' "$OUT" | grep -a -c '^predict=')" '^0$'

vm 'rm -rf /srv/sg-storageps-gate'
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
