#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A file type another program registers shows its icon in an open File Explorer window
# (patches/sg/9864), as Windows' change notifications reach every Explorer window. shell32's
# SHChangeNotify(SHCNE_ASSOCCHANGED) reached only its own process's windows: a Linux app installed
# while a folder was open (sg-linuxapp registers its types so), or an installer's new type, and the
# folder kept showing those files with the blank page until F5 (linux1's QA VM: Inkscape's .svg).
# File Explorer on a folder holding a.zzgate; another process registers .zzgate (OpenWithProgids,
# Notepad's icon: its default and OpenWithProgids) and announces it: File Explorer's window must change (the item's icon) within 3 s.
#
#   WINE=/opt/wine-sg/bin/wine test/assocrefresh-gate.sh
#   mutant: SG_MUTANT_NO_ASSOC_BROADCAST (dlls/shell32/changenotify.c)
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINE="$(cd "$(dirname "$WINE")" && pwd)/$(basename "$WINE")"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
for t in import compare "$MINGW"; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-assocrefresh.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "${KEEP:-}" ] || rm -rf "$T"' EXIT INT TERM
"$MINGW" -O2 -o "$T/probe.exe" "$HERE/assocrefresh-probe.c" -lshell32 -ladvapi32 -luser32 || { echo "FAIL  probe did not build"; exit 1; }
sg_gate_display || exit $?
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
mkdir -p "$WINEPREFIX/drive_c/gate"
echo gate > "$WINEPREFIX/drive_c/gate/a.zzgate"
cp "$T/probe.exe" "$WINEPREFIX/drive_c/"
cd "$WINEPREFIX/drive_c"
"$WINE" explorer.exe 'C:\gate' >/dev/null 2>&1 </dev/null &
i=0; while [ $i -lt 60 ] && ! "$WINE" probe.exe rect 2>/dev/null | grep -q '^[0-9-]'; do sleep 0.5; i=$((i + 1)); done
sleep 4
set -- $("$WINE" probe.exe rect 2>/dev/null | tr -d '\r')
[ $# = 4 ] || { echo "FAIL  File Explorer did not open"; echo "RESULT: FAIL"; exit 1; }
crop="$(( $3 - $1 ))x$(( $4 - $2 ))+$1+$2"
import -window root -crop "$crop" "$T/before.png"
"$WINE" probe.exe register >/dev/null 2>&1
sleep 3
import -window root -crop "$crop" "$T/after.png"
diff=$(compare -metric AE "$T/before.png" "$T/after.png" null: 2>&1 | sed 's/[^0-9].*//')
RC=0
if [ "${diff:-0}" -ge 20 ]; then
    echo "PASS  a type another program registered shows its icon in the open folder ($diff pixels changed)"
else
    echo "FAIL  the open folder kept the file's old icon after another program registered its type (${diff:-0} pixels changed)"
    RC=1
fi
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
