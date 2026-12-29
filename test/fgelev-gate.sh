#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# One foreground for the person's whole session (GitHub #36), as on Windows: an elevated program's windows are on a
# Wine desktop of their own (sg-elevated-N) on an X display of their own, and the foreground rules (9930) hold across
# them. Three X servers: the session's, with the shell's desktop, and two "elevated" ones, each with a small window manager in
# the compositor's place (fgelev-wm.c); xdotool is the person.
#   - the elevated display says that its Wine decides (_SG_WINE_DECIDES) before its first window maps
#   - an elevated window that opens while the person types in the session gets no keyboard, asks for none, and is
#     marked to flash; nor may an ordinary program in the background bring it forward
#   - the program the person works in brings it forward: it asks the compositor itself, over its own display
#   - while the person types there, the session's programs -- its foreground one too -- cannot take the keyboard; the
#     elevated program that has it hands it to a session window (_SG_YIELD), which is named on the desktop
#     (_SG_FOREGROUND)
#   - always-on-top windows are marked for the compositor (_SG_TOPMOST)
# The consent's own right (a program just consented to), the taskbar, Alt+Tab and minimizing need sg-session: QA VM.
#   WINE=/opt/wine-sg/bin/wine test/fgelev-gate.sh   (WINESERVER=... for a build tree)
#   - being in front on a desktop a program made itself (CreateDesktop) counts for nothing in the session
#   - whatever a program calls its request; and an administrator's window left alone for minutes stays so when another's,
#     which the person was working in, is minimized or closed (waits out the lock's time-out: four minutes)
# Mutants: SG_MUTANT_FG_PER_DESKTOP, SG_MUTANT_FG_TRUSTS_CALLER, SG_MUTANT_FG_ASKS_TARGET, SG_MUTANT_FG_OWN_INPUT_TIME,
# SG_MUTANT_FG_ANY_DESKTOP, SG_MUTANT_FG_GRANTS_ANYWHERE, SG_MUTANT_SHELL_NAME_CASE, SG_MUTANT_TWO_SHELLS (server), SG_MUTANT_NO_DECIDES_MARK and SG_MUTANT_MAP_ALWAYS_ACTIVE, SG_MUTANT_LATE_ACTIVE, SG_MUTANT_TWO_ACTIVE_CAPTIONS,
# SG_MUTANT_ELEVATED_CAPTION_STAYS (winex11).
set -u
unset DISPLAY XAUTHORITY SG_WINSTATION
rc=0
pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; rc=1; }
HERE=$(cd "$(dirname "$0")" && pwd)
WINE=${WINE:-/opt/wine-sg/bin/wine}
WINESERVER=${WINESERVER:-$(dirname "$WINE")/wineserver}
MINGW=${MINGW:-x86_64-w64-mingw32-gcc}
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
for t in Xvfb xdotool xprop cc "$MINGW"; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
T=$(mktemp -d /var/tmp/sg-fgelev.XXXXXX)
export WINEPREFIX="$T/pfx" WINEDEBUG=-all WINEDLLOVERRIDES="winemenubuilder.exe=d;mscoree,mshtml=" WINESERVER
XA="" XB="" XC="" WM="" WM2=""
cleanup() {
    "$WINESERVER" -k 2>/dev/null
    for p in $WM $WM2 $XA $XB $XC; do kill "$p" 2>/dev/null; done
    rm -rf "$T"
}
trap cleanup EXIT
trap 'exit 1' INT TERM
"$MINGW" -O2 -o "$T/fgelev-probe.exe" "$HERE/fgelev-probe.c" -lgdi32 || { fail "probe did not build"; exit 1; }
cc -O2 -o "$T/wm" "$HERE/fgelev-wm.c" -lX11 || { echo "SKIP: no libX11 headers"; exit 77; }
Xvfb -displayfd 3 -screen 0 1280x800x24 -nolisten tcp 3>"$T/a" >/dev/null 2>&1 & XA=$!
Xvfb -displayfd 3 -screen 0 1280x800x24 -nolisten tcp 3>"$T/b" >/dev/null 2>&1 & XB=$!
Xvfb -displayfd 3 -screen 0 1280x800x24 -nolisten tcp 3>"$T/c" >/dev/null 2>&1 & XC=$!
i=0; while { [ ! -s "$T/a" ] || [ ! -s "$T/b" ] || [ ! -s "$T/c" ]; } && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
A=":$(cat "$T/a")" B=":$(cat "$T/b")" B2=":$(cat "$T/c")"   # the session's, and one of each elevated program
export DISPLAY="$A"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
C="$WINEPREFIX/drive_c"; cp "$T/fgelev-probe.exe" "$C/"; cd "$C" || exit 1
# made by a program before the shell comes, in other letters: the shell's desktop all the same, and the only one
# (before the setting that starts every program on "shell")
"$WINE" fgelev-probe.exe hold > "$T/hold.out" 2>/dev/null &
i=0; while [ ! -s "$T/hold.out" ] && [ $i -lt 100 ]; do sleep 0.2; i=$((i + 1)); done
o=$(tr -d '\r' < "$T/hold.out"); [ "$o" = shells=1 ] && pass "one desktop for the shell, however a program writes its name" || fail "desktops named shell: [$o]"
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1280x800 /f >/dev/null 2>&1
"$WINE" explorer /desktop=shell,1280x800 > "$T/explorer.out" 2>&1 &
i=0; while ! grep -q 'desktop message loop starting' "$T/explorer.out" 2>/dev/null && [ $i -lt 60 ]; do sleep 0.5; i=$((i + 1)); done
sleep 3
DISPLAY="$B" "$T/wm" > "$T/wm.log" & WM=$!
DISPLAY="$B2" "$T/wm" > "$T/wm2.log" & WM2=$!
i=0; while ! grep -q READY "$T/wm.log" && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done

# set_foreground_window's number in the server's protocol, for requests made by hand
FGELEV_REQ=""
for d in ${GATE_INC:-} "$HERE"/../build/wine-*/include; do
    [ -f "$d/wine/server_protocol.h" ] || continue
    FGELEV_REQ=$(awk '/^enum request$/ { on = 1; n = -1; next } on && /REQ_/ { n++; if ($1 == "REQ_set_foreground_window,") { print n; exit } }' "$d/wine/server_protocol.h")
    break
done
export FGELEV_REQ

S() { "$WINE" fgelev-probe.exe win "$@" >/dev/null 2>&1 & sleep 3; }
E() { n=$1; d=$B; [ "$n" = 7 ] || d=$B2; shift; DISPLAY="$d" SG_WINSTATION="WinSta0\\sg-elevated-$n" "$WINE" fgelev-probe.exe win "$@" >/dev/null 2>&1 & sleep 5; }
ask() { : > "$C/$1.out"; echo "$2" > "$C/$1.new"; mv "$C/$1.new" "$C/$1.cmd"
    i=0; while [ ! -s "$C/$1.out" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done; sleep 0.8; tr -d '\r' < "$C/$1.out" | tail -1; }
row() { "$WINE" fgelev-probe.exe list 2>/dev/null | tr -d '\r' | grep " $1\$"; }
hwnd() { row "$1" | cut -d' ' -f2; }
xwin() { row "$1" | cut -d' ' -f3; }
flash() { row "$1" | cut -d' ' -f4; }
typeA() { DISPLAY="$A" xdotool type --delay 40 "$1"; sleep 0.8; }
typeB() { DISPLAY="$B" xdotool type --delay 40 "$1"; sleep 0.8; }
wmlog() { grep -c "^$1" "$T/wm.log"; }

S SesA 100 80
DISPLAY="$A" xdotool mousemove 300 200 click 1; sleep 1; typeA abc
[ "$(ask SesA text)" = abc ] && pass "the person types in a session window" || fail "SesA has [$(ask SesA text)]"

E 7 AdmA 200 150
m=$(grep -m1 '^MAP' "$T/wm.log")
case "$m" in *"decides=1 time=0") pass "the elevated display was marked before its first window, and that says it is not to have the keyboard ($m)" ;; *) fail "no mark at the first window: [$m]" ;; esac
[ "$(wmlog ACTIVE)" = 0 ] && pass "an elevated window opened in the background asks for no keyboard" || fail "it asked: $(grep ACTIVE "$T/wm.log" | tr '\n' ' ')"
[ "$(flash AdmA)" = flash=1 ] && pass "and is marked to flash in the taskbar" || fail "AdmA: $(row AdmA)"
r=$(ask AdmA setfg); [ "$r $(wmlog ACTIVE)" = "0 0" ] && pass "nor may it bring itself forward" || fail "AdmA's setfg: $r, asked $(wmlog ACTIVE)"
S SesB 500 400; H=$(hwnd AdmA)
r=$(ask SesB "setfg $H"); [ "$r $(wmlog ACTIVE)" = "0 0" ] && pass "nor may an ordinary program in the background" || fail "SesB's setfg AdmA: $r, asked $(wmlog ACTIVE)"
if [ -n "$FGELEV_REQ" ]; then
    o=""; for raw in "0 0" "1 0" "0 2" "1 4"; do o="$o$(ask SesB "raw $H $raw"),"; done
    case "$o$(wmlog ACTIVE)" in *done=1*) fail "a request made by hand got through: $o" ;;
        refused=1*,refused=1*,0) pass "nor with server requests made by hand, whatever they are called ($o)" ;; *) fail "requests by hand: $o asked $(wmlog ACTIVE)" ;; esac
else echo "SKIP  requests made by hand (GATE_INC=<Wine source>/include)"; fi
# from a desktop of its own making: in front there, it is not where the person works
askown() { ask SesB "own $H" >/dev/null; i=0; while [ ! -s "$C/SesB.out" ] && [ $i -lt 60 ]; do sleep 1; i=$((i + 1)); done; tr -d '\r' < "$C/SesB.out" | tail -1; }
OWN="adm=10 allow=10 win=10 child=10"
o=$(askown); [ "$o $(flash AdmA) $(wmlog ACTIVE)" = "$OWN flash=1 0" ] \
    && pass "nor from a desktop it made itself, where it is in front ($o)" || fail "from its own desktop: $o, $(flash AdmA), asked $(wmlog ACTIVE)"
typeA def; [ "$(ask SesA text)" = abcdef ] && pass "what the person types stays where it was" || fail "SesA has [$(ask SesA text)]"

r=$(ask SesA "setfg $H"); w=$(xwin AdmA)
[ "$r" = 1 ] && grep -q "^ACTIVE $w\$" "$T/wm.log" && pass "the program the person works in brings it forward: it asks the compositor itself" \
    || fail "SesA's setfg AdmA: $r; wm: $(tail -3 "$T/wm.log" | tr '\n' ' ')"
[ "$(flash AdmA)" = flash=0 ] && pass "and the mark is gone" || fail "still $(row AdmA)"
typeB ghi; [ "$(ask AdmA text)" = ghi ] && pass "the person types there" || fail "AdmA has [$(ask AdmA text)]"
o=$(ask AdmA caption); DISPLAY="$B" "$T/wm" lost; sleep 1; o="$o$(ask AdmA caption)"; DISPLAY="$B" "$T/wm" to "$w"; sleep 1; o="$o$(ask AdmA caption)"
[ "$o" = 101 ] && pass "it looks inactive while the compositor gives the keyboard to another display" || fail "AdmA's title bar: $o"

o=$(askown); r=$(ask SesB setfg); case "$o" in adm=1*) ;; *) r="$r [$o]" ;; esac
[ "$r $(wmlog YIELD)" = "0 0" ] && pass "a session program does not take the keyboard from it from a desktop of its own either" \
    || fail "from its own desktop, AdmA in front: $r, yields $(wmlog YIELD)"
typeB j; [ "$(ask AdmA text)" = ghij ] && pass "what the person types stays with it" || fail "AdmA has [$(ask AdmA text)]"

r=$(ask AdmA new); m=$(grep '^MAP' "$T/wm.log" | tail -1)
case "$m" in *time=-1) pass "a new window of it, the person working there, may have the keyboard at once ($m)" ;; *) fail "AdmA's second window: $m" ;; esac
ask AdmA setfg >/dev/null
sleep 1; M=$(wmlog MAP); ask AdmA slow > "$T/slow" & slow=$!
i=0; while [ "$(wmlog MAP)" = "$M" ] && [ $i -lt 40 ]; do sleep 0.1; i=$((i + 1)); done
DISPLAY="$A" xdotool mousemove 300 200 click 1; a=$(wmlog ACTIVE)
DISPLAY="$B" "$T/wm" lost; sleep 8; wait $slow
case "$(grep '^MAP' "$T/wm.log" | tail -1) $(($(wmlog ACTIVE) - a))" in *"time=-1 0") pass "one that is slow to read its messages does not ask again when the person has gone elsewhere" ;;
    *) fail "a slow program's window: $(tail -3 "$T/wm.log" | tr '\n' ' ')" ;; esac
typeB ''; ask SesA "setfg $H" >/dev/null; sleep 1
r=$(ask SesB setfg); [ "$r $(wmlog YIELD)" = "0 0" ] && pass "a session program cannot take the keyboard from it" || fail "SesB's setfg: $r, yields $(wmlog YIELD)"
r=$(ask SesA setfg); [ "$r $(wmlog YIELD)" = "0 0" ] && pass "nor can the session's own foreground program" || fail "SesA's setfg: $r, yields $(wmlog YIELD)"
r=$(ask AdmA "setfg $(hwnd SesA)")
[ "$r $(wmlog YIELD)" = "1 1" ] && pass "the elevated program hands it to a session window: it yields the keyboard" || fail "AdmA's setfg SesA: $r, yields $(wmlog YIELD)"
D=$(DISPLAY="$A" xdotool search --name 'shell - Wine Desktop' 2>/dev/null | head -1)
n=$(DISPLAY="$A" xprop -id "$D" _SG_FOREGROUND 2>/dev/null | sed 's/.*# //'); [ "$((n))" = "$(xwin SesA)" ] 2>/dev/null \
    && pass "which is named on the desktop ($n)" || fail "_SG_FOREGROUND is [$n], SesA $(xwin SesA)"

r=$(ask AdmA new); m=$(grep '^MAP' "$T/wm.log" | tail -1)
case "$m" in *time=0) pass "a new window of the elevated program is held back then ($m)" ;; *) fail "AdmA's window from behind: $m" ;; esac

# the session's desktop loses the X focus to an administrator window or a Linux one, and has it again
DISPLAY="$A" "$T/wm" lost; sleep 1; o=$(ask SesA caption)
DISPLAY="$A" "$T/wm" to "$D"; sleep 1; o="$o$(ask SesA caption)"
[ "$o" = 01 ] && pass "the session's window looks inactive while the keyboard is elsewhere, and active again after" || fail "SesA's title bar: $o"

# a full-screen window that draws its own title bar: told once for each time the keyboard really left or came back,
# not for a grab, and nothing else changes
S SesF 40 40; DISPLAY="$A" xdotool mousemove 60 150 click 1; sleep 1; ask SesF full >/dev/null; sleep 1; ask SesF told >/dev/null
same="sized=0 mode=0 iconic=0 1280x800 front=1"
DISPLAY="$A" "$T/wm" grab; sleep 1; o=$(ask SesF told); [ "$o" = "told=0 active=1 $same" ] || fail "a keyboard grab: $o"
DISPLAY="$A" "$T/wm" lost; sleep 1; o=$(ask SesF told); DISPLAY="$A" "$T/wm" lost; sleep 1; p=$(ask SesF told)
DISPLAY="$A" "$T/wm" to "$D"; sleep 1; q=$(ask SesF told)
[ "$o|$p|$q" = "told=1 active=0 $same|told=0 active=0 $same|told=1 active=1 $same" ] \
    && pass "a full-screen window with its own title bar is told once when the keyboard leaves and once when it is back, and stays as it is" \
    || fail "full screen: [$o] [$p] [$q]"
ask SesF close >/dev/null; sleep 2

S SesT 700 80 topmost
p=$(DISPLAY="$A" xprop -id "$(xwin SesT)" _SG_TOPMOST 2>/dev/null); q=$(DISPLAY="$A" xprop -id "$(xwin SesA)" _SG_TOPMOST 2>/dev/null)
case "$p|$q" in *"= 1|"*"not found"*) pass "an always-on-top window is marked, another is not" ;; *) fail "topmost: [$p] [$q]" ;; esac

# --- another administrator program's window goes while the person works in it ---
E 8 AdmB 260 260
DISPLAY="$A" xdotool mousemove 300 200 click 1; sleep 1; ask SesA "setfg $(hwnd AdmB)" >/dev/null
c=$(wmlog ACTIVE)
sleep 205   # past the lock's time-out for all but AdmB
DISPLAY="$B2" xdotool type --delay 40 jkl; sleep 0.8; [ "$(ask AdmB text)" = jkl ] || fail "AdmB has [$(ask AdmB text)]"
gone() {
    r=$(ask SesB "setfg $H"); a=$(ask AdmA setfg)
    [ "$r $a $(flash AdmA) $(($(wmlog ACTIVE) - c))" = "0 0 flash=1 0" ] \
        && pass "AdmB $1: a background program may not bring AdmA forward, left alone for minutes, nor AdmA itself" \
        || fail "AdmB $1: SesB's setfg AdmA $r, AdmA's own $a, $(flash AdmA), asked $(($(wmlog ACTIVE) - c)) times"
}
ask AdmB minimize >/dev/null; sleep 1; c=$(wmlog ACTIVE); gone minimized
ask AdmB close >/dev/null; sleep 6; gone closed
exit $rc
