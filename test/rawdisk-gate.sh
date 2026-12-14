#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Raw disks and SMART for elevated programs, as on Windows (David 2026-12-13,
# ledger i1439; patches 8426-8429, sg-session's sg-diskio):
#
#   - the machine's disks are \\.\PhysicalDrive0, 1, ... (sysfs order);
#   - SYSTEM (elevated programs run as SYSTEM) opens them for reading and
#     writing, reads raw sectors at the file position, the geometry, the
#     partition table, SMART (SMART_GET_VERSION, SMART_RCV_DRIVE_DATA,
#     SMART_SEND_DRIVE_COMMAND, IOCTL_ATA_PASS_THROUGH, ATA_16 through
#     IOCTL_SCSI_PASS_THROUGH), an NVMe disk's Identify and SMART / health log
#     (IOCTL_STORAGE_QUERY_PROPERTY protocol-specific), IOCTL_STORAGE_PREDICT_FAILURE
#     -- from a 64-bit and a 32-bit program;
#   - unaligned reads are refused (writes: test/rawwrite-gate.sh, scratch disk only);
#   - an administrator who has not elevated (alice) and a standard user (bob)
#     get ERROR_ACCESS_DENIED opening a disk for reading; they may still ask
#     it what it is (descriptor), not for its health;
#   - Win32_DiskDrive lists the disks themselves, for everyone;
#   - sg-diskio itself refuses everyone but SYSTEM.
#
# It runs in a QA VM, not on the host: the VM needs the build installed
# (wine-sg and sg-session), an emulated SATA disk on an AHCI controller and an
# NVMe disk (QEMU: -device ahci,id=ahci0 -device ide-hd,bus=ahci0.0,drive=...
# -device nvme,drive=...,serial=...), each with a partition table, and an
# account "alice" in sg-admins (the gate makes "bob" if missing).
#
#   SG_VM_SSH="ssh -i KEY -p 2717 root@127.0.0.1" test/rawdisk-gate.sh
#
# Skips (77) without SG_VM_SSH or mingw. Mutants: SG_MUTANT_DEVICE_SD_IGNORED
# and SG_MUTANT_DEVICE_POSITION_IGNORED (server/device.c, server/fd.c),
# SG_MUTANT_RAW_DISK_OPEN_TO_ALL and SG_MUTANT_SMART_WITHOUT_READ_ACCESS
# (mountmgr.sys/device.c), SG_MUTANT_WMI_DISK_PER_LETTER (wbemprox/builtin.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
[ -n "${SG_VM_SSH:-}" ] || { echo "SKIP: SG_VM_SSH not set (this gate runs in a QA VM)"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null && command -v i686-w64-mingw32-gcc >/dev/null ||
    { echo "SKIP: mingw not installed"; exit 77; }
T=$(mktemp -d /var/tmp/sg-rawdisk.XXXXXX)
trap 'rm -rf "$T"' EXIT INT TERM
vm() { $SG_VM_SSH "$@"; }
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O2 -o "$T/p64.exe" "$HERE/rawdisk-probe.c" &&
TMPDIR=/var/tmp i686-w64-mingw32-gcc -O2 -o "$T/p32.exe" "$HERE/rawdisk-probe.c" || { echo "FAIL  probe did not build"; exit 1; }
vm 'mkdir -p /srv/sg-rawdisk-gate && chmod 755 /srv/sg-rawdisk-gate' || { echo "FAIL  no ssh to the VM"; exit 1; }
vm 'cat > /srv/sg-rawdisk-gate/p64.exe' < "$T/p64.exe"
vm 'cat > /srv/sg-rawdisk-gate/p32.exe' < "$T/p32.exe"
vm 'chmod 755 /srv/sg-rawdisk-gate/*.exe; id bob >/dev/null 2>&1 || { useradd -m -s /bin/bash bob; getent group sgwine >/dev/null && adduser bob sgwine >/dev/null; }'

# run a probe as an account, in the machine's prefix
probe() {
    vm "cd /tmp && timeout 180 runuser -u $1 -- env -i HOME=\$(getent passwd $1 | cut -d: -f6) USER=$1 \
PATH=/opt/wine-sg/bin:/usr/bin:/bin WINEPREFIX=/var/lib/stained-glass/prefix WINEDEBUG=-all \
WINEDLLOVERRIDES=winemenubuilder.exe=d /opt/wine-sg/bin/wine /srv/sg-rawdisk-gate/$2 $3 2>/dev/null | tr -d '\r'"
}
# what Linux says of the test disks
SATA=$(vm 'for d in /sys/block/sd*; do readlink -f $d/device | grep -q /ata && basename $d && break; done')
NVME=$(vm 'ls -d /sys/block/nvme*n1 2>/dev/null | head -1 | xargs -r basename')
[ -n "$SATA" ] && [ -n "$NVME" ] || { echo "SKIP: the VM needs a SATA (AHCI) and an NVMe disk"; exit 77; }
facts() {
    vm "d=$1; echo index=\$(for x in /sys/block/*; do n=\$(basename \$x); case \$n in sd*|vd*|hd*|xvd*|nvme*n*|mmcblk*) ;; *) continue;; esac; \
[ \"\$(cat \$x/removable)\" = 1 ] && continue; [ \"\$(cat \$x/size)\" = 0 ] && continue; readlink -f \$x/device | grep -q /usb && continue; \
echo \"\$(readlink -f \$x) \$n\"; done | sort | awk -v d=\$d '\$2 == d { print NR - 1 }'); \
echo size=\$(blockdev --getsize64 /dev/\$d); echo model=\$(cat /sys/block/\$d/device/model | sed 's/ *\$//'); \
echo lba1=\$(dd if=/dev/\$d bs=512 skip=1 count=1 2>/dev/null | head -c 8 | od -An -tx1 | tr -d ' \n'); \
echo lba2=\$(dd if=/dev/\$d bs=512 skip=2 count=1 2>/dev/null | head -c 8 | od -An -tx1 | tr -d ' \n'); \
echo parts=\$(for x in /sys/block/\$d/\${d}*[0-9]; do [ -e \$x/size ] && [ \$(cat \$x/size) -gt 2 ] && echo \$x; done | wc -l); \
echo serial=\$(cat /sys/block/\$d/device/serial 2>/dev/null | sed 's/ *\$//')"
}
F_SATA=$(facts "$SATA"); F_NVME=$(facts "$NVME")
f() { printf '%s\n' "$1" | sed -n "s/^$2=//p"; }
S=$(f "$F_SATA" index); N=$(f "$F_NVME" index)
echo "VM: SATA $SATA = PhysicalDrive$S ($(f "$F_SATA" model), $(f "$F_SATA" size) bytes); NVMe $NVME = PhysicalDrive$N ($(f "$F_NVME" model))"

OUT=$(probe sgsystem p64.exe "")
printf '%s\n' "$OUT" | sed 's/^/      /'
g() { printf '%s\n' "$OUT" | grep -a "^drive$1\.$2=" | head -1 | sed "s/^drive$1\.$2=//"; }
has() { printf '%s\n' "$2" | grep -q -- "$3" && pass "$1" || fail "$1: '$2'"; }

has "SYSTEM opens the SATA disk for reading and writing" "$(g "$S" open)" '^ok'
has "... its geometry: its size" "$(g "$S" geometry)" "sector=512 size=$(f "$F_SATA" size) media=fixed"
has "... SMART_GET_VERSION: IDENTIFY and SMART" "$(g "$S" smart_version)" '^ok caps=5'
has "... IOCTL_ATA_PASS_THROUGH IDENTIFY: the model" "$(g "$S" ata_identify)" "^ok model=$(f "$F_SATA" model) "
has "... SMART_RCV_DRIVE_DATA: the attributes, checksum valid" "$(g "$S" smart_data)" '^ok checksum=valid first_attr=[1-9]'
has "... the thresholds" "$(g "$S" smart_thresholds)" '^ok checksum=valid'
has "... SMART_SEND_DRIVE_COMMAND RETURN STATUS: healthy" "$(g "$S" smart_status)" '^healthy regs=4fc2'
has "... ATA PASS-THROUGH (16) through IOCTL_SCSI_PASS_THROUGH" "$(g "$S" sat_identify)" "^ok model=$(f "$F_SATA" model)\$"
has "... IOCTL_STORAGE_PREDICT_FAILURE: not failing" "$(g "$S" predict)" '^ok failing=0'
has "... the descriptor: SATA, model, serial" "$(g "$S" descriptor)" "^ok bus=11 removable=0 product=$(f "$F_SATA" model) serial=."
for d in "$S" "$N"; do
    F=$F_SATA; [ "$d" = "$N" ] && F=$F_NVME
    has "PhysicalDrive$d: a raw read at the file position (LBA 1)" "$(g "$d" read_lba1)" "^ok bytes=512 head=$(f "$F" lba1)\$"
    has "PhysicalDrive$d: the next read goes on from there (LBA 2, position 1536)" "$(g "$d" read_next)" "^ok head=$(f "$F" lba2) position=1536\$"
    has "PhysicalDrive$d: a read at an offset (LBA 0, the MBR's signature)" "$(g "$d" read_lba0)" '^ok signature=55aa'
    has "PhysicalDrive$d: an unaligned read is refused (ERROR_INVALID_PARAMETER)" "$(g "$d" read_unaligned)" '^refused error=87'
    has "PhysicalDrive$d: IOCTL_DISK_GET_DRIVE_LAYOUT_EX" "$(g "$d" layout)" "^ok style=[gm][pb][tr] count="
    has "PhysicalDrive$d: ... its partitions (an extended one's container not counted)" \
        "$(printf '%s\n' "$OUT" | grep -a -c "^drive$d\.partition[0-9]*=")" "^$(f "$F" parts)\$"
    has "PhysicalDrive$d: a standard handle may not ask for the health log" "$(g "$d" query_health)" '^refused error=5'
    has "PhysicalDrive$d: ... nor IOCTL_STORAGE_PREDICT_FAILURE" "$(g "$d" query_predict)" '^refused error=5'
done
has "NVMe: the descriptor (NVMe bus)" "$(g "$N" descriptor)" "^ok bus=17 removable=0 product=$(f "$F_NVME" model) serial=$(f "$F_NVME" serial)\$"
has "NVMe: Identify Controller (protocol-specific query): model and serial" "$(g "$N" nvme_identify)" "^ok model=$(f "$F_NVME" model) serial=$(f "$F_NVME" serial) "
has "NVMe: the SMART / health log: a temperature" "$(g "$N" nvme_health)" '^ok critical=0 temperature_c=[1-9][0-9]* '
has "NVMe: IOCTL_STORAGE_PREDICT_FAILURE" "$(g "$N" predict)" '^ok failing=0'

OUT=$(probe sgsystem p32.exe "")
has "a 32-bit program: ATA PASS-THROUGH" "$(g "$S" ata_identify)" "^ok model=$(f "$F_SATA" model) "
has "a 32-bit program: SMART data" "$(g "$S" smart_data)" '^ok checksum=valid'
has "a 32-bit program: ATA_16 through SCSI PASS-THROUGH" "$(g "$S" sat_identify)" "^ok model=$(f "$F_SATA" model)\$"
has "a 32-bit program: the NVMe health log" "$(g "$N" nvme_health)" '^ok critical=0'

for u in alice bob; do
    OUT=$(probe $u p64.exe "")
    printf '%s\n' "$OUT" | grep -a -E "^drive($S|$N)\." | sed 's/^/      /'
    has "$u (not elevated) may not open the SATA disk: ERROR_ACCESS_DENIED" "$(g "$S" open)" '^fail error=5'
    has "$u may not open the NVMe disk: ERROR_ACCESS_DENIED" "$(g "$N" open)" '^fail error=5'
    has "$u may ask a disk what it is" "$(g "$S" descriptor)" "^ok bus=11 removable=0 product=$(f "$F_SATA" model)"
    has "$u may not have its health" "$(g "$N" query_health)" '^refused error=5'
done

WMI=$(vm "cd /tmp && timeout 120 runuser -u bob -- env -i HOME=/home/bob PATH=/opt/wine-sg/bin:/usr/bin:/bin \
WINEPREFIX=/var/lib/stained-glass/prefix WINEDEBUG=-all /opt/wine-sg/bin/wine wmic diskdrive get DeviceID,Model,InterfaceType,PNPDeviceID 2>/dev/null | tr -d '\r'")
printf '%s\n' "$WMI" | sed 's/^/      /'
has "Win32_DiskDrive: the SATA disk, as itself" "$(printf '%s\n' "$WMI" | grep -a "PHYSICALDRIVE$S ")" "IDE .*$(f "$F_SATA" model)"
has "Win32_DiskDrive: the NVMe disk (VEN_NVME)" "$(printf '%s\n' "$WMI" | grep -a "PHYSICALDRIVE$N ")" 'VEN_NVME'

D=/usr/libexec/stained-glass/sg-diskio
r=$(vm "runuser -u bob -- $D ata $SATA 0001000000a0ec 512 >/dev/null 2>&1; echo \$?")
[ "$r" = 2 ] && pass "sg-diskio refuses a standard user" || fail "sg-diskio as bob: exit $r"
r=$(vm "runuser -u sgsystem -- $D ata $SATA 0001000000a0ec 512 2>/dev/null | wc -c")
[ "$r" = 520 ] && pass "sg-diskio answers SYSTEM (IDENTIFY: 8 registers + 512 bytes)" || fail "sg-diskio as SYSTEM: $r bytes"
r=$(vm "runuser -u sgsystem -- $D ata $SATA 0001000000a0ca 512 >/dev/null 2>&1; echo \$?")
[ "$r" = 2 ] && pass "sg-diskio refuses a write command (WRITE DMA)" || fail "sg-diskio WRITE DMA: exit $r"

vm 'rm -rf /srv/sg-rawdisk-gate'
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
