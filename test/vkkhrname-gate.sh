#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# vkGetDeviceBufferMemoryRequirementsKHR reaches the host's KHR function (patches/sg/win32u/8963): on a device of a
# Vulkan 1.2 instance with VK_KHR_maintenance4 only that one exists, and Wine 12 called the core-named one, a null
# pointer (Blender 5.3 ended at its start). With 1.3, where both exist, too. 64- and 32-bit, on lavapipe (software
# Vulkan), Xvfb; test/vkkhrname-probe.c.
#   WINE=/opt/wine-sg/bin/wine test/vkkhrname-gate.sh
# Mutant (dlls/win32u/vulkan.c): SG_MUTANT_VK_KHR_CALLS_CORE.
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
for t in x86_64-w64-mingw32-gcc i686-w64-mingw32-gcc; do
    command -v "$t" >/dev/null || { echo "SKIP: $t not installed"; exit 77; }
done
[ -f /usr/include/vulkan/vulkan.h ] || { echo "SKIP: no Vulkan headers (libvulkan-dev)"; exit 77; }
LVP=$(ls /usr/share/vulkan/icd.d/lvp_icd*.json 2>/dev/null | head -1)
[ -n "$LVP" ] || { echo "SKIP: no lavapipe (mesa-vulkan-drivers)"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-vkkhrname.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER TMPDIR=/var/tmp
export VK_ICD_FILENAMES="$LVP" VK_DRIVER_FILES="$LVP"
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T" "${SG_GATE_HOME:-$T}"; }
trap cleanup EXIT INT TERM
sg_gate_display || exit $?
mkdir -p "$T/inc" "$WINEPREFIX"; cp -r /usr/include/vulkan "$T/inc/"; [ ! -d /usr/include/vk_video ] || cp -r /usr/include/vk_video "$T/inc/"
for a in x86_64 i686; do
    "$a-w64-mingw32-gcc" -O1 -I"$T/inc" -o "$T/$a.exe" "$HERE/vkkhrname-probe.c" || { echo "FAIL  the probe did not build"; exit 1; }
done
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
"$WINE" reg add 'HKCU\Software\Wine\WineDbg' /v ShowCrashDialog /t REG_DWORD /d 0 /f >/dev/null 2>&1
RC=0
for a in x86_64 i686; do for minor in 2 3; do
    echo "== $a, Vulkan 1.$minor"
    out=$(timeout -s KILL 60 "$WINE" "$T/$a.exe" "$minor" 2>/dev/null </dev/null | tr -d '\r')
    printf '%s\n' "$out"
    printf '%s\n' "$out" | grep -q '^SKIP' && { echo "SKIP: no Vulkan device with VK_KHR_maintenance4"; exit 77; }
    printf '%s\n' "$out" | grep -q '^PASS size' || { echo "FAIL  no answer from the KHR function"; RC=1; }
done; done
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
