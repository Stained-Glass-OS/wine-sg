#!/bin/bash
. "$(dirname "$0")/scratch-home.sh"
# Gate for wine-sg 8882 (GitHub #42, "PID in Windows Task Manager and HTOP differs"): a Windows
# program's process ID is Windows' (the wineserver's); NtQueryInformationProcess(ProcessWineUnixPid)
# gives the Linux PID it runs as, for Task Manager's "Linux PID" column. Checks, for a 64-bit and
# (when i686 mingw is there) a 32-bit probe: its own Linux PID and its child's are the Linux
# processes running those programs (/proc/<pid>/cmdline); a short buffer is
# STATUS_INFO_LENGTH_MISMATCH; a handle without PROCESS_QUERY_INFORMATION is refused.
#   WINE=... test/unixpid-gate.sh
# Mutant: SG_MUTANT_NO_UNIX_PID (dlls/ntdll/unix/process.c).
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
WINE=${WINE:-/opt/wine-sg/bin/wine}
WINESERVER=$(sg_wineserver)
W=$(mktemp -d /var/tmp/sg-unixpid.XXXXXX)
fails=0
pass() { printf 'PASS %s\n' "$*"; }
fail() { printf 'FAIL %s\n' "$*"; fails=$((fails + 1)); }
cleanup() { WINEPREFIX=$W/prefix "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$W/prefix"; sleep 1; rm -rf "$W"; }
trap cleanup EXIT
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: no mingw"; exit 77; }
x86_64-w64-mingw32-gcc -O1 -o "$W/unixpid64.exe" "$HERE/unixpid-probe.c" -lntdll || { echo "FAIL build"; exit 1; }
archs=64
command -v i686-w64-mingw32-gcc >/dev/null && i686-w64-mingw32-gcc -O1 -o "$W/unixpid32.exe" "$HERE/unixpid-probe.c" -lntdll && archs="64 32"
export WINEPREFIX=$W/prefix WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;${WINEDLLOVERRIDES:-}"
unset DISPLAY WAYLAND_DISPLAY
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
for a in $archs; do
    timeout -s KILL 60 "$WINE" "$W/unixpid$a.exe" > "$W/out$a" 2>/dev/null &
    i=0; while ! grep -q '^LIMITED' "$W/out$a" 2>/dev/null && [ $i -lt 40 ]; do sleep 0.5; i=$((i + 1)); done
    out=$(tr -d '\r' < "$W/out$a")
    printf '%s\n' "$out" | sed "s/^/  [$a] /"
    for who in SELF CHILD; do
        pid=$(awk -v w=$who '$1 == w { print $2 }' <<<"$out")
        if [ "${pid:--1}" -gt 0 ] && tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null | grep -q "unixpid$a.exe"; then
            pass "$a-bit: ${who,,}'s Linux PID $pid is the Linux process running it"
        else
            fail "$a-bit: ${who,,}'s Linux PID '${pid:-none}' ($(tr '\0' ' ' < "/proc/${pid:-0}/cmdline" 2>/dev/null | cut -c1-80))"
        fi
    done
    grep -q '^SHORT c0000004' <<<"$out" && pass "$a-bit: a short buffer is STATUS_INFO_LENGTH_MISMATCH" || fail "$a-bit: short buffer: $(grep SHORT <<<"$out")"
    grep -q '^LIMITED c0000022' <<<"$out" && pass "$a-bit: a handle without PROCESS_QUERY_INFORMATION is refused" || fail "$a-bit: limited handle: $(grep LIMITED <<<"$out")"
    wait
done
"$WINESERVER" -k 2>/dev/null
if [ "$fails" -eq 0 ]; then echo "RESULT: PASS"; exit 0; fi
echo "RESULT: FAIL ($fails)"; exit 1
