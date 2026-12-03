#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# FW_DONTCARE is the normal weight (patches/sg/8327; ledger i1423). DirectWrite's
# IDWriteGdiInterop::CreateFontFromLOGFONT matched lfWeight 0 as the lightest face of a family; GDI
# treats FW_DONTCARE as FW_NORMAL. Rainmeter asks for a skin's font that way and makes the face it
# gets bold by adding to its weight: with Inter (and Trebuchet MS, which Stained Glass maps to it)
# its Thin/ExtraLight face came back, and bold text was drawn light and narrow -- the illustro
# welcome skin's title ran into the next column. Needs the Inter fonts (fonts-inter) on the host.
#   WINE=/opt/wine-sg/bin/wine test/fontweight-gate.sh
# Mutant: SG_MUTANT_LOGFONT_DONTCARE_LIGHTEST (dlls/dwrite/gdiinterop.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
RC=0
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: x86_64-w64-mingw32-gcc not installed"; exit 77; }
fc-list 2>/dev/null | grep -q 'Inter-Thin' && fc-list | grep -q 'Inter-Regular' || { echo "SKIP: needs the Inter fonts (Thin and Regular)"; exit 77; }
T=$(mktemp -d /var/tmp/sg-fontweight.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
unset DISPLAY
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp x86_64-w64-mingw32-gcc -O1 -o "$T/fontweight-probe.exe" "$HERE/fontweight-probe.c" -ldwrite -luuid \
    || { echo "FAIL  probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
out=$(timeout -s KILL 120 "$WINE" "$T/fontweight-probe.exe" 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
v() { printf '%s\n' "$out" | sed -n "s/^$1: //p"; }
case "$(v 'Inter 0')" in *"weight 400") echo "PASS  Inter, FW_DONTCARE: the regular face" ;; *) echo "FAIL  Inter, FW_DONTCARE: $(v 'Inter 0')"; RC=1 ;; esac
case "$(v 'Inter 700')" in *"weight 700") echo "PASS  Inter, FW_BOLD: the bold face (as before)" ;; *) echo "FAIL  Inter, FW_BOLD: $(v 'Inter 700')"; RC=1 ;; esac
case "$(v 'Inter 100')" in *"weight 100") echo "PASS  Inter, FW_THIN: the thin face (as before)" ;; *) echo "FAIL  Inter, FW_THIN: $(v 'Inter 100')"; RC=1 ;; esac
case "$(v 'Trebuchet MS 0')" in
    *"weight 400") echo "PASS  Trebuchet MS (Stained Glass maps it to Inter), FW_DONTCARE: the regular face" ;;
    none) echo "SKIP  Trebuchet MS is not mapped in this prefix" ;;
    *) echo "FAIL  Trebuchet MS, FW_DONTCARE: $(v 'Trebuchet MS 0')"; RC=1 ;;
esac
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
