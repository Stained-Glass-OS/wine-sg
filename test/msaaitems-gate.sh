#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# What a screen reader in another process reads of standard controls through
# oleacc's proxies (patches/sg/9356, 9357), on Xvfb: test/msaaitems-probe.c
# serves a window (list box, report list view, labelled combo box and track
# bar, tree view) from a second process and reads it -- the desktop's focus down to the
# list box's focused item, the list box's and list view's items (names, roles,
# states, locations, the description from the other columns), the combo box's
# and track bar's names and values, and EVENT_OBJECT_FOCUS for the item the
# keyboard moves to (list box) and a list view's focused item.
#
#   WINE=/opt/wine-sg/bin/wine test/msaaitems-gate.sh
#   WINESERVER=... when it is not beside $WINE (a build tree)
# Mutants: SG_MUTANT_DESKTOP_NO_FOCUS, SG_MUTANT_NO_LIST_PROXY (oleacc/client.c),
# SG_MUTANT_LB_NO_CARET_EVENT (user32/listbox.c), SG_MUTANT_LV_NO_FOCUS_EVENT
# (comctl32/listview.c), SG_MUTANT_TV_NO_FOCUS_EVENT (comctl32/treeview.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER=$(sg_wineserver)
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
command -v xvfb-run >/dev/null || { echo "SKIP: needs xvfb-run"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-msaaitems.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX" 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/msaaitems-probe.exe" "$HERE/msaaitems-probe.c" -luser32 -lgdi32 -lcomctl32 -lole32 -loleaut32 -luuid -loleacc -Wl,--allow-multiple-definition \
    || { echo "FAIL  probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
"$WINE" reg add 'HKCU\Software\Wine\X11 Driver' /v Decorated /d N /f >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/msaaitems-probe.exe" "$WINEPREFIX/drive_c/"
cat > "$T/run.sh" <<EOS
#!/bin/sh
cd "$WINEPREFIX/drive_c"
timeout -s KILL 180 "$WINE" msaaitems-probe.exe 2>/dev/null </dev/null | tr -d '\r' > "$T/probe.out"
EOS
chmod +x "$T/run.sh"
timeout -s KILL 300 xvfb-run -a -s '-screen 0 1024x768x24' "$T/run.sh"
cat "$T/probe.out"
grep -qx 'RESULT: PASS' "$T/probe.out" && exit 0
exit 1
