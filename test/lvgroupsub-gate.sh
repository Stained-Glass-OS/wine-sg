#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A grouped report row's subitem rect (LVM_GETSUBITEMRECT) is on the row's own line
# (wine-sg 8805): it was the ungrouped row's (index * row height), so Bulk Crap
# Uninstaller's owner-drawn columns (WinForms draws each subitem in the rect
# LVM_GETSUBITEMRECT gives) were drawn off their names, higher up the list.
# test/lvgroupsub-probe.c: two groups of two rows; every row's subitem 1 must have
# the top and bottom of its item rect. On Xvfb.
#
#   WINE=/opt/wine-sg/bin/wine test/lvgroupsub-gate.sh
#   WINESERVER=... when it is not beside $WINE (a build tree)
# Mutant: SG_MUTANT_SUBITEM_RECT_UNGROUPED (comctl32/listview.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
WINDRES="${WINDRES:-x86_64-w64-mingw32-windres}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
command -v xvfb-run >/dev/null || { echo "SKIP: needs xvfb-run"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
unset DISPLAY

T=$(mktemp -d /var/tmp/sg-lvgroupsub.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
printf '1 24 "%s"\n' "$HERE/lvgroupsub-probe.manifest" > "$T/m.rc"
"$WINDRES" "$T/m.rc" -O coff -o "$T/m.o" || { echo "FAIL  manifest did not build"; exit 1; }
TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/lvgroupsub-probe.exe" "$HERE/lvgroupsub-probe.c" "$T/m.o" -lcomctl32 \
    || { echo "FAIL  probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"
timeout -s KILL 300 env DISPLAY= "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/lvgroupsub-probe.exe" "$WINEPREFIX/drive_c/"
cat > "$T/run.sh" <<EOS
#!/bin/sh
cd "$WINEPREFIX/drive_c"
timeout -s KILL 120 "$WINE" lvgroupsub-probe.exe </dev/null 2>/dev/null | tr -d '\r' > "$T/probe.out"
EOS
chmod +x "$T/run.sh"
timeout -s KILL 200 xvfb-run -a -s '-screen 0 800x600x24' "$T/run.sh" >/dev/null 2>&1
cat "$T/probe.out"
grep -q '^groupview 1' "$T/probe.out" && pass "group view is on" || fail "group view is not on"
n=0
while read -r _ row _ item _ sub; do
    n=$((n + 1))
    [ "$item" = "$sub" ] && pass "row $row: the subitem is on the row's line ($sub)" ||
        fail "row $row: the subitem is at $sub, the row at $item"
done <<EOR
$(grep '^row ' "$T/probe.out")
EOR
[ $n = 4 ] || fail "the probe reported $n rows, not 4"
# rows 2 and 3 are below group B's header: lower than four plain rows would be
r2=$(sed -n 's/^row 2 item \([0-9]*\)-.*/\1/p' "$T/probe.out"); r1=$(sed -n 's/^row 1 item [0-9]*-\([0-9]*\) .*/\1/p' "$T/probe.out")
[ -n "$r2" ] && [ -n "$r1" ] && [ "$r2" -gt "$r1" ] && pass "group B's first row is below group A's rows and its header" ||
    fail "group B's rows are not laid out below group A ($r1, $r2)"
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
