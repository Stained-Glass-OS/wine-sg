#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Where the shell puts a Linux program's window (patches/sg/9863), as Windows a window: a real X
# program's windows, framed by the shell (sg_embed.c):
#   - two windows no one placed (X maps them in the screen's corner, GTK 4 places none) cascade as
#     Windows' CW_USEDEFAULT windows do: the second down and right of the first -- it opened
#     exactly over the first;
#   - a window its program placed (PPosition) stays where it asked;
#   - a dialog larger than the screen (GTK 4's file chooser at a remembered size) fits the work
#     area and is not maximized -- it was, a dialog filling the screen;
#   - a dialog no one placed is over the middle of its window, not in the corner.
#
#   WINE=/opt/wine-sg/bin/wine test/linuxplace-gate.sh
#   mutant: SG_MUTANT_EMBED_NO_PLACEMENT (programs/explorer/systray.c) fails the cascade, the big
#   dialog and the small dialog.
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINE="$(cd "$(dirname "$WINE")" && pwd)/$(basename "$WINE")"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
for t in Xvfb xwininfo cc "$MINGW"; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-linuxplace.XXXXXX); XP=; XC=
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "$XC" ] && kill "$XC" 2>/dev/null; [ -n "$XP" ] && kill "$XP" 2>/dev/null; [ -n "${KEEP:-}" ] || rm -rf "$T"' EXIT INT TERM
RC=0
pass() { echo "PASS  $*"; }
fail() { echo "FAIL  $*"; RC=1; }
cc -O2 -o "$T/fake-lockctl" "$HERE/fake-lockctl.c" || { echo "FAIL  stand-in did not build"; exit 1; }
cc -O2 -o "$T/xclient" "$HERE/linuxplace-xclient.c" -lX11 || { echo "FAIL  X program did not build"; exit 1; }
"$MINGW" -O2 -o "$T/probe.exe" "$HERE/linuxembed-probe.c" || { echo "FAIL  probe did not build"; exit 1; }
Xvfb -displayfd 3 -screen 0 1024x700x24 -nolisten tcp 3>"$T/display" >/dev/null 2>&1 & XP=$!
i=0; while [ ! -s "$T/display" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
export DISPLAY=":$(cat "$T/display")"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
cp "$T/probe.exe" "$WINEPREFIX/drive_c/"
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x700 /f >/dev/null 2>&1
"$WINESERVER" -w
mkdir -p "$T/run"
export SG_LOCK_CONTROL=/nonexistent SG_LOCKCTL="$T/fake-lockctl" SG_FAKE_DIR="$T" XDG_RUNTIME_DIR="$T/run"
printf 'END\n' > "$T/list"
"$WINE" explorer /desktop=shell,1024x700 > "$T/explorer.out" 2>&1 &
i=0; while ! xwininfo -root -children 2>/dev/null | grep -q '"shell - Wine Desktop"' && [ $i -lt 60 ]; do sleep 0.5; i=$((i + 1)); done
sleep 3
"$T/xclient" & XC=$!
xid() { xwininfo -root -tree 2>/dev/null | awk -v n="\"$1\"" 'index($0, n) { print $1; exit }'; }
TAB=$(printf '\t')
: > "$T/shown"
# each window into the compositor's list as it comes, as the session's compositor lists it
for w in 'Place One' 'Place Two' 'Place Given' 'Place Big' 'Place Small'; do
    i=0; while [ -z "$(xid "$w")" ] && [ $i -lt 60 ]; do sleep 0.2; i=$((i + 1)); done
    printf '%d shown - GatePlaceApp%s%s\n' "$(xid "$w")" "$TAB" "$w" >> "$T/shown"
    { cat "$T/shown"; echo END; } > "$T/list"
    sleep 1
done
sleep 4
cd "$WINEPREFIX/drive_c"
P() { "$WINE" probe.exe "$@" 2>/dev/null | tr -d '\r'; }
R1=$(P rect SgLinuxWindow 'Place One'); R2=$(P rect SgLinuxWindow 'Place Two')
RG=$(P rect SgLinuxWindow 'Place Given'); RB=$(P rect SgLinuxWindow 'Place Big'); RS=$(P rect SgLinuxWindow 'Place Small')
echo "frames: one $R1 | two $R2 | given $RG | big $RB | small $RS"
# shellcheck disable=SC2086
set -- $R1 $R2
if [ $# = 8 ]; then
    dx=$(( $5 - $1 )) dy=$(( $6 - $2 ))
    [ $dx -ge 10 ] && [ $dx -le 80 ] && [ $dy -ge 10 ] && [ $dy -le 80 ] \
        && pass "the second window no one placed opens down and right of the first ($dx,$dy), as Windows cascades" \
        || fail "the second window no one placed is at $dx,$dy from the first (not cascaded)"
else fail "windows not framed: one '$R1' two '$R2'"; fi
# shellcheck disable=SC2086
set -- $RG
[ $# = 4 ] && [ "$1" -ge 280 ] && [ "$1" -le 300 ] && [ "$2" -ge 140 ] && [ "$2" -le 180 ] \
    && pass "the window its program placed is framed where it asked (frame $RG round 300,180)" \
    || fail "the window its program placed moved: frame '$RG', asked for 300,180"
# shellcheck disable=SC2086
set -- $RB
z=$(P zoomed SgLinuxWindow 'Place Big')
[ $# = 4 ] && [ "$z" = zoomed=0 ] && [ "$1" -ge 0 ] && [ "$2" -ge 0 ] && [ "$3" -le 1024 ] && [ "$4" -le 700 ] \
    && pass "a dialog larger than the screen fits the work area, not maximized ($RB, $z)" \
    || fail "the dialog larger than the screen: '$RB' $z"
# shellcheck disable=SC2086
set -- $RS $R2
if [ $# = 8 ]; then
    cx=$(( ($1 + $3) / 2 - ($5 + $7) / 2 )) cy=$(( ($2 + $4) / 2 - ($6 + $8) / 2 ))
    [ ${cx#-} -le 4 ] && [ ${cy#-} -le 4 ] \
        && pass "a dialog no one placed is over the middle of its window ($cx,$cy off)" \
        || fail "the dialog no one placed is $cx,$cy off the middle of its window"
else fail "dialog not framed: small '$RS' two '$R2'"; fi
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
