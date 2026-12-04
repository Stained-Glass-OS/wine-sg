#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A registry verb with an ExplorerCommandHandler is that COM class's IExplorerCommand (patches/sg/8338,
# ledger i1434): Windows shows the handler's title, keeps a verb its GetState hides out of the menu
# and runs Invoke on the items; it gives the handler the verb's name and key (IInitializeCommand).
# The menu showed the key's own text ("Notepad++ Context menu", "TeraCopy.Folder" on a file) and
# choosing it did nothing. test/expcmd-handler.c is the handler, test/expcmd-probe.c a file's menu.
#   WINE=/opt/wine-sg/bin/wine test/expcmd-gate.sh
# Mutant: SG_MUTANT_NO_COMMAND_HANDLER (dlls/shell32/shlview_cmenu.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-expcmd.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
unset DISPLAY WAYLAND_DISPLAY
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -shared -o "$T/expcmd-handler.dll" "$HERE/expcmd-handler.c" -lole32 -loleaut32 -luuid \
    -Wl,--kill-at || { echo "FAIL  handler did not build"; exit 1; }
TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/expcmd-probe.exe" "$HERE/expcmd-probe.c" -lshell32 -lole32 -luuid -luser32 \
    || { echo "FAIL  probe did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
CLS='{5E1F7C2A-8D3B-4C6E-9A10-2B77415C8301}'
DLL="Z:$(printf '%s' "$T/expcmd-handler.dll" | tr / '\\')"
R='HKCU\Software\Classes'
set -f   # the keys have a "*"
for args in \
    "$R\\CLSID\\$CLS\\InprocServer32 /ve /d $DLL" \
    "$R\\CLSID\\$CLS\\InprocServer32 /v ThreadingModel /d Apartment" \
    "$R\\*\\shell\\ProbeShown /ve /d ProbeKeyText" \
    "$R\\*\\shell\\ProbeShown /v ExplorerCommandHandler /d $CLS" \
    "$R\\*\\shell\\ProbeShown /v ProbeValue /d fromthebag" \
    "$R\\*\\shell\\ProbeHidden /ve /d ProbeHiddenKeyText" \
    "$R\\*\\shell\\ProbeHidden /v ExplorerCommandHandler /d $CLS"; do
    # shellcheck disable=SC2086
    timeout -s KILL 60 "$WINE" reg add $args /f >/dev/null 2>&1
done
set +f
"$WINESERVER" -w
out=$(timeout -s KILL 120 "$WINE" "$T/expcmd-probe.exe" 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$out" | sed 's/^/      /'
if printf '%s\n' "$out" | grep -q '^item: Probe command fromthebag'; then
    echo "PASS  the verb shows its handler's title (given the verb's key as a property bag)"
else
    echo "FAIL  the verb does not show its handler's title"; RC=1
fi
if printf '%s\n' "$out" | grep -q 'ProbeKeyText\|ProbeHiddenKeyText'; then
    echo "FAIL  the menu shows a command verb's key text"; RC=1
else
    echo "PASS  no command verb shows its key text"
fi
if printf '%s\n' "$out" | grep -q '^item: Probe command $'; then
    echo "FAIL  the verb its handler hides (ECS_HIDDEN) is shown"; RC=1
else
    echo "PASS  the verb its handler hides is not shown"
fi
if printf '%s\n' "$out" | grep -q '^invoked: ProbeShown .*expcmd-item.txt'; then
    echo "PASS  choosing it runs the handler's Invoke on the item"
else
    echo "FAIL  choosing it did not run the handler's Invoke on the item"; RC=1
fi
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
