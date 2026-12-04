#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A shortcut's icon (patches/sg/8334, 8335; ledger i1430, i1431). Windows' shortcut object gives
# the icon location it carries, else its target's icon (IExtractIcon); ours had no IExtractIcon,
# so a shortcut made without an icon location -- most installers' Start menu shortcuts -- was the
# blank file. And the arrow overlay was composed by mask and XOR, which dropped the icon's alpha
# under the full-size overlay: File Explorer's shortcuts were the bare arrow.
# test/lnkicon-probe.c makes a shortcut to notepad.exe with no icon location.
#   WINE=/opt/wine-sg/bin/wine test/lnkicon-gate.sh
# Mutants: SG_MUTANT_LINK_NO_EXTRACTICON (dlls/shell32/shelllink.c),
#          SG_MUTANT_SHORTCUT_MASK_OVERLAY (dlls/shell32/iconcache.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-lnkicon.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
unset DISPLAY WAYLAND_DISPLAY
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/lnkicon-probe.exe" "$HERE/lnkicon-probe.c" -lshell32 -lole32 -luuid -lgdi32 -luser32 \
    || { echo "FAIL  probe did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
out=$(timeout -s KILL 120 "$WINE" "$T/lnkicon-probe.exe" 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
val() { printf '%s\n' "$out" | sed -n "s/^$1: //p" | head -1; }
target=$(val target)
tloc=$(val "target location"); sloc=$(val "shortcut location")
tsmall=$(val "target small"); ssmall=$(val "shortcut small")
tlarge=$(val "target large"); slarge=$(val "shortcut large")
if [ -n "$target" ] && printf '%s' "$sloc" | grep -qiF "$target"; then
    echo "PASS  the shortcut's icon location is its target ($sloc)"
else
    echo "FAIL  the shortcut's icon location is not its target: '$sloc' (target $target)"; RC=1
fi
if [ -n "$tsmall" ] && [ "$ssmall" = "$tsmall" ]; then
    echo "PASS  the shortcut's small icon is its target's ($ssmall pixels)"
else
    echo "FAIL  the shortcut's small icon is not its target's: ${ssmall:-none} pixels, target ${tsmall:-none}"; RC=1
fi
# the large one has the arrow overlaid on the target's icon: at least the target's pixels
if [ -n "$tlarge" ] && [ -n "$slarge" ] && [ "$slarge" -ge "$tlarge" ]; then
    echo "PASS  the shortcut's large icon is the target's with the arrow ($slarge >= $tlarge pixels)"
else
    echo "FAIL  the shortcut's large icon lost the target's picture: ${slarge:-none} pixels, target ${tlarge:-none}"; RC=1
fi
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
