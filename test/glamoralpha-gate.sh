#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Windows with alpha on an X server that draws on the graphics card (GitHub #26: Brave's menus in a black frame
# on an AMD card; our machines' X servers drew in software). Xwayland's glamor takes a 32-bit window with a
# 24-bit ancestor other than the root for a 24-bit one: an image put into it becomes opaque. Every window of the
# Wine desktop has such an ancestor. Copies from a pixmap keep the alpha, and winex11 now puts its images that way.
# glamoralpha-shim.c (LD_PRELOAD) gives Xvfb that rule; under it the glass windows' own gates must pass:
#   glass-gate.sh's framed window on a Wine desktop (a window surface), and glassvk-gate.sh (another
#   process's Vulkan frames in a glass popup), when there is a Vulkan driver for it.
#   WINE=/opt/wine-sg/bin/wine test/glamoralpha-gate.sh   (mutant SG_MUTANT_ALPHA_PUT_DIRECT, winex11.drv/bitblt.c)
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
command -v gcc >/dev/null || { echo "SKIP: no gcc"; exit 77; }
S=$(mktemp -d /var/tmp/sg-glamoralpha.XXXXXX)
trap 'rm -rf "$S"' EXIT INT TERM
TMPDIR=/var/tmp gcc -shared -fPIC -O1 -o "$S/shim.so" "$HERE/glamoralpha-shim.c" -ldl -lX11 -lXext ||
    { echo "SKIP: the X server's stand-in did not build (libx11-dev, libxext-dev)"; exit 77; }
RC=0 RAN=0
# a display number nobody has: glass-gate.sh takes one from its process number, and in a fresh process
# namespace those are all small -- where other runs' locks are
n=$((760 + $(od -An -N1 -tu1 /dev/urandom) % 60)); while [ -e "/tmp/.X$n-lock" ]; do n=$((n + 1)); done
for g in glass-gate.sh glassvk-gate.sh; do
    echo "== $g under the graphics card's rule"
    # a gate in a gate: the inner one makes its own scratch home from a clean environment
    env -i PATH="$PATH" HOME="$SG_REAL_HOME" USER="$(id -un)" ${WINE:+WINE="$WINE"} ${WINESERVER:+WINESERVER="$WINESERVER"} \
        ${DXVK:+DXVK="$DXVK"} DPY="$n" LD_PRELOAD="$S/shim.so" sh "$HERE/$g"; r=$?
    case $r in 0) RAN=$((RAN + 1)) ;; 77) ;; *) RC=1 ;; esac
done
[ "$RAN" -gt 0 ] || [ "$RC" = 1 ] || exit 77
[ "$RC" = 0 ] && echo "RESULT: PASS (both)" || echo "RESULT: FAIL (at least one)"
exit "$RC"
