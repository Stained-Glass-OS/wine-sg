#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The MI client API (dlls/mi, patch 8438; ledger i1502): PowerShell's CIM cmdlets
# (Get-CimInstance, Get-CimClass, Invoke-CimMethod, New-CimSession) and the
# CDXML modules go through Microsoft.Management.Infrastructure, whose native
# half imports mi.dll. Ours answers local sessions from the local WMI (wbemprox):
#
#   host (test/miclient-probe.c, 64- and 32-bit, a scratch prefix):
#     - MI_Application_InitializeV1 and mi_clientFT_V1 are exported;
#     - a session to another computer is refused (NOT_SUPPORTED), a local one opens;
#     - EnumerateInstances Win32_OperatingSystem: one instance, its Caption a
#       string, LastBootUpTime a timestamp, TotalVisibleMemorySize a uint64;
#     - QueryInstances "... Win32_LogicalDisk WHERE DriveType=3": C:, DeviceID a key;
#     - a class WMI does not have: INVALID_CLASS, not an empty answer;
#     - GetInstance from keys; GetClass Win32_Process (properties, its key,
#       methods and GetOwner's parameters); Invoke StdRegProv.GetStringValue;
#     - push delivery with manual acknowledgement;
#     - a WMI object the caller holds on its own thread (as a WbemScripting
#       script does) does not deadlock an operation: wbemprox locks a table to
#       the thread holding any object of it;
#   VM (SG_VM_SSH set; PowerShell 7 and the build installed):
#     - the cmdlets themselves, as SYSTEM: Get-CimInstance Win32_OperatingSystem,
#       -Filter "DriveType=3", -Namespace root/wmi MSStorageDriver_FailurePredictStatus,
#       Get-CimClass, Invoke-CimMethod (static and on an instance), New-CimSession,
#       an unknown class's error, a remote session's refusal, a CDXML module;
#     - as a standard user (bob): what WMI answers them -- the OS -- and, as on
#       Windows, "access denied" for root\wmi's SMART classes (patches 8439/8440,
#       ledger i1504): PermissionDenied through CIM, 0x80041003 through WbemScripting.
#
#   WINE=.../wine test/miclient-gate.sh                             (host)
#   SG_VM_SSH="ssh -i KEY -p 2717 root@127.0.0.1" test/miclient-gate.sh (VM too; WINE=/nonexistent: VM only)
#
# Mutants (dlls/mi/main.c): SG_MUTANT_MI_NO_APPLICATION, SG_MUTANT_MI_REMOTE_SESSIONS,
# SG_MUTANT_MI_UNKNOWN_CLASS_EMPTY, SG_MUTANT_MI_QUERY_ON_WORKER (host);
# SG_MUTANT_MI_DENIED_AS_INVALID_CLASS (mi), SG_MUTANT_WMI_SMART_DENIED_EMPTY
# (wbemprox/builtin.c) (VM).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"; export WINESERVER
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
HOST=1
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "(host part skipped: mingw not installed)"; HOST=0; }
[ -x "$WINE" ] || { echo "(host part skipped: no wine at $WINE)"; HOST=0; }
[ $HOST = 1 ] || [ -n "${SG_VM_SSH:-}" ] || { echo "SKIP: neither a host Wine with mingw nor SG_VM_SSH"; exit 77; }

T=$(mktemp -d /var/tmp/sg-miclient.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=${GATE_DEBUG:--all} WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
cleanup() { "$WINESERVER" -k 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT INT TERM
LIBS="-lole32 -loleaut32 -luuid -lwbemuuid"
[ $HOST = 1 ] && {
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O2 -o "$T/probe.exe" "$HERE/miclient-probe.c" $LIBS 2>"$T/cc.log" ||
    { cat "$T/cc.log"; echo "FAIL  the probe did not build"; exit 1; }
command -v i686-w64-mingw32-gcc >/dev/null &&
    TMPDIR=/var/tmp i686-w64-mingw32-gcc -O2 -o "$T/probe32.exe" "$HERE/miclient-probe.c" $LIBS 2>>"$T/cc.log"
mkdir -p "$WINEPREFIX"
unset WAYLAND_DISPLAY DISPLAY
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
for p in probe probe32; do
    [ -f "$T/$p.exe" ] || continue
    echo "== host $p"
    timeout -s KILL 120 "$WINE" "$T/$p.exe" 2>"$T/$p.err" </dev/null | tr -d '\r' > "$T/$p.out"
    sed 's/^/      /' "$T/$p.out"
    for c in load export export_ft application remote_refused session os_enumerate os_caption os_boottime \
             os_memory_uint64 fixed_disks deviceid_key invalid_class get_instance get_class class_shape class_key \
             class_method invoke push held_wmi_object; do
        grep -q "^$c=ok" "$T/$p.out" && pass "$p: $c" || fail "$p: $c"
    done
    grep -qx 'RESULT: PASS' "$T/$p.out" || fail "$p: RESULT"
done
}

if [ -z "${SG_VM_SSH:-}" ]; then
    echo "(VM part skipped: SG_VM_SSH not set)"
else
    vm() { $SG_VM_SSH "$@"; }
    if ! vm 'test -e "/var/lib/stained-glass/prefix/drive_c/Program Files/PowerShell/7/pwsh.exe"'; then
        echo "(VM part skipped: no PowerShell 7 in the VM)"
    else
        vm 'id bob >/dev/null 2>&1 || { useradd -m -s /bin/bash bob; getent group sgwine >/dev/null && adduser bob sgwine >/dev/null; }; mkdir -p /srv/sg-miclient-gate; chmod 755 /srv/sg-miclient-gate'
        vm 'cat > /srv/sg-miclient-gate/q.ps1; chmod 644 /srv/sg-miclient-gate/q.ps1' <<'PS'
$ErrorActionPreference = 'Continue'
$o = Get-CimInstance Win32_OperatingSystem
"os=$($o.Caption)|$($o.LastBootUpTime.GetType().Name)|$($o.TotalVisibleMemorySize.GetType().Name)"
$d = @(Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DriveType=3")
"fixed=$(($d | ForEach-Object DeviceID) -join ',')|$(@($d | Where-Object DriveType -ne 3).Count)"
$e = $null; $f = @(Get-CimInstance -Namespace root/wmi MSStorageDriver_FailurePredictStatus -ErrorVariable e -ErrorAction SilentlyContinue)
"predict=$($f.Count)|$(($f | ForEach-Object { $_.PredictFailure }) -join ',')|$(if ($e) { $e[0].CategoryInfo.Category })"
try {
    $n = 0; foreach ($x in (New-Object -ComObject WbemScripting.SWbemLocator).ConnectServer('.', 'root\wmi').ExecQuery('SELECT * FROM MSStorageDriver_FailurePredictData')) { $n++ }
    "wbemsmart=$n"
} catch { "wbemsmart=error|$('{0:x}' -f $_.Exception.HResult)|$($_.Exception.InnerException.ErrorCode)|$($_.Exception.Message)" }
$c = Get-CimClass Win32_Process
"class=$($c.CimClassName)|$(($c.CimClassMethods | ForEach-Object Name) -join ',')|$($c.CimClassProperties['Handle'].Flags)"
$r = Invoke-CimMethod -ClassName StdRegProv -MethodName GetStringValue -Arguments @{hDefKey=[uint32]2147483650; sSubKeyName='SOFTWARE\Microsoft\Windows NT\CurrentVersion'; sValueName='CurrentBuildNumber'}
"invoke=$($r.ReturnValue)|$($r.sValue)"
$p = Get-CimInstance Win32_Process -Filter "ProcessId=$PID"
$w = $p | Invoke-CimMethod -MethodName GetOwner
"owner=$($w.ReturnValue)|$($w.User)"
$s = New-CimSession
"session=$((Get-CimInstance -CimSession $s Win32_ComputerSystem).Name -eq $env:COMPUTERNAME)"
Remove-CimSession $s
$e = $null; $null = Get-CimInstance Win32_NoSuchClass -ErrorVariable e -ErrorAction SilentlyContinue
"badclass=$(@($e).Count)|$(if ($e) { $e[0].CategoryInfo.Category })"
$e = $null; $null = New-CimSession -ComputerName otherhost.example -ErrorVariable e -ErrorAction SilentlyContinue
"remote=$(@($e).Count)"
$dir = Join-Path $env:TEMP "sgcdxml"; New-Item -ItemType Directory -Force $dir | Out-Null
@'
<?xml version="1.0" encoding="utf-8"?>
<PowerShellMetadata xmlns="http://schemas.microsoft.com/cmdlets-over-objects/2009/11">
  <Class ClassName="root/cimv2/Win32_LogicalDisk">
    <Version>1.0</Version>
    <DefaultNoun>SGLogicalDisk</DefaultNoun>
    <InstanceCmdlets>
      <GetCmdletParameters>
        <QueryableProperties>
          <Property PropertyName="DriveType">
            <Type PSType="System.UInt32" />
            <RegularQuery><CmdletParameterMetadata PSName="DriveType" /></RegularQuery>
          </Property>
        </QueryableProperties>
      </GetCmdletParameters>
    </InstanceCmdlets>
  </Class>
</PowerShellMetadata>
'@ | Set-Content -Path (Join-Path $dir "SGLogicalDisk.cdxml") -Encoding utf8
Import-Module (Join-Path $dir "SGLogicalDisk.cdxml")
$d = @(Get-SGLogicalDisk -DriveType 3)
"cdxml=$(($d | ForEach-Object DeviceID) -join ',')"
"done=1"
PS
        q() { vm "cd /tmp && timeout 600 runuser -u $1 -- env HOME=\$(getent passwd $1 | cut -d: -f6) /usr/bin/powershell -NoProfile -File 'Z:\\srv\\sg-miclient-gate\\q.ps1' 2>/dev/null | tr -d '\r'"; }
        k() { printf '%s\n' "$1" | grep -a "^$2=" | head -1 | sed "s/^$2=//"; }
        has() { printf '%s\n' "$2" | grep -q -- "$3" && pass "$1" || fail "$1: '$2'"; }
        SATA=$(vm 'for d in /sys/block/sd*; do readlink -f $d/device | grep -q /ata && basename $d && break; done')
        BUILD=$(vm "grep -a -o 'CurrentBuildNumber\"=\"[0-9]*' /var/lib/stained-glass/prefix/system.reg | head -1 | sed 's/.*\"//'")
        for u in sgsystem bob; do
            OUT=$(q $u)
            echo "== VM, as $u"
            printf '%s\n' "$OUT" | sed 's/^/      /'
            has "$u: PowerShell ran the CIM cmdlets" "$(k "$OUT" done)" '^1$'
            has "$u: Get-CimInstance Win32_OperatingSystem (a DateTime, a UInt64)" "$(k "$OUT" os)" '^.\+|DateTime|UInt64$'
            has "$u: Get-CimInstance Win32_LogicalDisk -Filter \"DriveType=3\": C:, fixed disks only" "$(k "$OUT" fixed)" '^\(.*,\)\?C:\(,.*\)\?|0$'
            has "$u: Get-CimClass Win32_Process: methods, Handle a key" "$(k "$OUT" class)" '^Win32_Process|.*GetOwner.*|.*Key'
            has "$u: Invoke-CimMethod StdRegProv GetStringValue" "$(k "$OUT" invoke)" "^0|${BUILD:-[0-9]}"
            has "$u: New-CimSession (local) answers" "$(k "$OUT" session)" '^True$'
            has "$u: an unknown class is an error (MetadataError)" "$(k "$OUT" badclass)" '^1|MetadataError$'
            has "$u: a session to another computer is refused" "$(k "$OUT" remote)" '^1$'
            has "$u: a CDXML module's cmdlet (Win32_LogicalDisk -DriveType 3)" "$(k "$OUT" cdxml)" '^\(.*,\)\?C:\(,.*\)\?$'
            if [ $u = sgsystem ]; then
                has "SYSTEM: Invoke-CimMethod on an instance (GetOwner)" "$(k "$OUT" owner)" '^0|SYSTEM$'
                [ -n "$SATA" ] && has "SYSTEM: root/wmi MSStorageDriver_FailurePredictStatus (SMART, elevated)" "$(k "$OUT" predict)" '^[1-9][0-9]*|False.*|$'
                [ -n "$SATA" ] && has "SYSTEM: WbemScripting MSStorageDriver_FailurePredictData" "$(k "$OUT" wbemsmart)" '^[1-9][0-9]*$'
            else
                has "bob: Invoke-CimMethod on an instance (GetOwner): his own process" "$(k "$OUT" owner)" '^0|bob$'
                has "bob: SMART status through CIM: PermissionDenied, as on Windows (i1504)" "$(k "$OUT" predict)" '^0||PermissionDenied$'
                has "bob: SMART data through WbemScripting: access denied (0x80041003)" "$(k "$OUT" wbemsmart)" '^error|.*\(80041003\|[Aa]ccess [Dd]enied\)'
            fi
        done
    fi
fi
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
