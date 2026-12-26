#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A destroyed Vulkan surface leaves its window's list (patches/sg/8330; ledger i1425). A second
# surface for a window makes the first invalid (its hwnd set to 0); destroying the first then did not
# take it off the window's list, and the window's next walk of the list handed the driver freed memory
# -- in ScreenToGif's editor a live surface's client window was detached and its swapchain never gave
# back an image (vkAcquireNextImageKHR waited for ever, the editor hung at "Preparing frames"). The
# gate reads the driver's trace: no surface the driver destroyed is detached afterwards.
# test/vksurflist-probe.c under Xvfb on lavapipe.
#   WINE=/opt/wine-sg/bin/wine test/vksurflist-gate.sh
# Mutant: SG_MUTANT_VK_SURFACE_LEFT_LINKED (dlls/win32u/vulkan.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
RC=0
LVP=/usr/share/vulkan/icd.d/lvp_icd.json
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
[ -r "$LVP" ] || { echo "SKIP: needs lavapipe ($LVP)"; exit 77; }
command -v Xvfb >/dev/null || { echo "SKIP: needs Xvfb"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: x86_64-w64-mingw32-gcc not installed"; exit 77; }
DPY=${SG_VKSURF_DPY:-154}; XP=""
T=$(mktemp -d /var/tmp/sg-vksurflist.XXXXXX)
# before WINEPREFIX is set: sg_kill_prefix ends whatever carries it
Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER DISPLAY=":$DPY"
export VK_DRIVER_FILES="$LVP" VK_ICD_FILENAMES="$LVP"
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -f "/tmp/.X$DPY-lock"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -o "$T/vksurflist-probe.exe" "$HERE/vksurflist-probe.c" -luser32 \
    || { echo "FAIL  probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
WINEDEBUG=+vulkan timeout -s KILL 120 "$WINE" "$T/vksurflist-probe.exe" > "$T/out.txt" 2> "$T/trace.txt" </dev/null
out=$(tr -d '\r' < "$T/out.txt")
printf '%s\n' "$out" | sed 's/^/      /'
case "$out" in
    *"no instance"*|*"no vulkan-1"*|*"no surface"*) echo "SKIP: no Vulkan instance or surface here"; exit 77 ;;
esac
printf '%s\n' "$out" | grep -qx ok && echo "PASS  two surfaces made, the first destroyed, the window destroyed" || { echo "FAIL  the probe did not finish: $out"; RC=1; }
# the driver's surface_destroy / surface_detach lines: "X11DRV_vulkan_surface_destroy HWND PRIVATE"
bad=$(awk '/X11DRV_vulkan_surface_destroy/ { gone[$NF] = 1 }
           /X11DRV_vulkan_surface_detach/ { if ($NF in gone) print }' "$T/trace.txt")
n_destroy=$(grep -c 'X11DRV_vulkan_surface_destroy' "$T/trace.txt")
if [ "$n_destroy" = 0 ] && ! grep -q 'vulkan_surface_detach' "$T/trace.txt"; then
    # Wine 12: win32u keeps no per-window list of Vulkan surfaces (a surface holds a reference to a
    # client surface, released when it is destroyed), so there is no list to leave linked; the probe
    # finishing is the check there (the mutant belongs to the 10.0 code)
    echo "PASS  (Wine 12 design: no per-window surface list; the driver has no surface destroy/detach to trace)"
elif [ "$n_destroy" -lt 2 ]; then echo "FAIL  the driver destroyed $n_destroy surfaces (2 expected)"; RC=1
elif [ -n "$bad" ]; then echo "FAIL  a surface the driver had destroyed was detached afterwards (freed, still on the window's list): $(printf '%s' "$bad" | head -1 | sed 's/^[0-9a-f]*://')"; RC=1
else echo "PASS  no destroyed surface was detached afterwards"; fi
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
