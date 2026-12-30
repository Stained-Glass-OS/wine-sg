#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Toasts with a text box, and a Windows program's toasts posted as files (patches/sg/7916).
#
# 1. A text box in a toast (<input type="text">), in the toast drawn by Wine: a click in it (down and up in
#    the same box, and not in the toast's first half second on screen) gives the toast the keyboard, what is typed is drawn and goes to the program with the activation
#    (IToastActivatedEventArgs2.UserInput, a ValueSet of strings by input id); Enter is the button beside
#    the box. A toast without a box: an empty set.
# 2. The session's toast host (rundll32 windows.ui.dll,SgLinuxNotifications): a toast it was handed with
#    a text box says what was typed on its output, INPUT <id> <input id> <value>, before its ACT line.
# 3. In a view with the session's notification files (sg-ns: sg-notifyd through sg-9pfs), and asked to
#    (SG_WINE_TOAST_FILES): Show posts instead of drawing. The server gets title, body, actions, the
#    program's application ID, the toast written anew (buttons by number: the program's own arguments
#    stay with the program; nothing the host would open itself), and the picture as PNG bytes of 128
#    pixels at most whatever file the toast named. What the host sends back for it reaches the program's
#    Activated event with the action's own arguments and what was typed, or its Dismissed event; Hide
#    withdraws it; the same tag again replaces it. Without the variable, or without the files: drawn in
#    the program as before. The toast host itself never posts what it is handed.
#
#   WINE=/opt/wine-sg/bin/wine SG_NS=/usr/bin/sg-ns SG_NS_SRC=<sg-ns sources>/src test/viewtoast-gate.sh
#   Part 3 needs sg-ns with sg-9pfs beside it, the sources of sg-notifyd (SG_NS_SRC; the server is built
#   here in its gate form, whose bridge is that sg-9pfs, not root's installed one) and /dev/fuse: without
#   them its rows are skipped and said so.
#   Mutants (dlls/windows.ui/toast.c): SG_MUTANT_TOAST_NO_INPUTS, SG_MUTANT_TOAST_NO_INPUT_FOCUS,
#   SG_MUTANT_TOAST_FILES_NO_EVENTS, SG_MUTANT_TOAST_FILES_FROM_HOST, SG_MUTANT_TOAST_NO_INPUT_GUARD,
#   SG_MUTANT_TOAST_INPUT_UP_ONLY; (dlls/windows.ui/sg_notify.c): SG_MUTANT_TOAST_FILES_ANY_DIR,
#   SG_MUTANT_TOAST_FILES_FOLLOWS
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"; WS=$(sg_wineserver)
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
TAB=$(printf '\t')
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
for need in xdotool python3 "$MINGW"; do command -v "$need" >/dev/null || { echo "SKIP: $need missing"; exit 77; }; done
sg_gate_display || exit 77
T=$(mktemp -d /var/tmp/sg-viewtoast.XXXXXX); mkdir -p "$T/m" "$T/srv" "$T/run"; chmod 700 "$T/srv" "$T/run"
export WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" SG_WINE_VIEWS=0 SG_DEFENDER_SOCKET="$T/no-defender"
P=$T/prefix; export WINEPREFIX="$P"
RC=0 SRV='' ND='' HP=''
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
is() { if [ "$1" = "$2" ]; then pass "$3"; else fail "$3: expected '$1', got '$2'"; fi; }

# --- the view with the notification files, where it can be had
FILES=1
SGNS="${SG_NS:-$(command -v sg-ns 2>/dev/null)}"; SRC="${SG_NS_SRC:-}"
if [ -z "$SGNS" ] || [ ! -x "$SGNS" ]; then FILES=0; WHY="no sg-ns (SG_NS)"
else
    BR="${SG_NS_9PFS:-$(dirname "$(readlink -f "$SGNS")")/sg-9pfs}"
    if [ ! -x "$BR" ]; then FILES=0; WHY="no sg-9pfs beside sg-ns"
    elif [ ! -f "$SRC/notifyd.c" ]; then FILES=0; WHY="no sg-notifyd sources (SG_NS_SRC)"
    elif ! grep -q F_TOAST "$SRC/notifyd.c"; then FILES=0; WHY="this sg-notifyd takes no toast (sg-ns before 0.1.0-36)"
    elif [ ! -r /dev/fuse ] || [ ! -w /dev/fuse ]; then FILES=0; WHY="no /dev/fuse"
    elif ! command -v cc >/dev/null; then FILES=0; WHY="no compiler"
    fi
fi
V() { "$@"; }
cleanup() {
    exec 3>&- 9>&- 2>/dev/null
    V "$WS" -k 2>/dev/null; "$WS" -k 2>/dev/null
    [ -n "$HP" ] && kill "$HP" 2>/dev/null
    [ -n "$SRV" ] && kill "$SRV" 2>/dev/null
    [ -n "$ND" ] && kill "$ND" 2>/dev/null
    sg_kill_prefix "$P"
    [ -n "${KEEP:-}" ] || rm -rf --one-file-system "$T"
}
trap cleanup EXIT INT TERM
if [ "$FILES" = 1 ]; then
    BR=$(readlink -f "$BR"); export SG_NS_9PFS="$BR"
    cc -std=c11 -O2 -DSG_NOTIFY_GATE -DSG_NOTIFY_BRIDGE="\"$BR\"" -o "$T/sg-notifyd" "$SRC/notifyd.c" 2> "$T/cc.err" || { FILES=0; WHY="sg-notifyd does not build: $(head -1 "$T/cc.err")"; }
fi
if [ "$FILES" = 1 ]; then
    mkfifo "$T/host"; exec 9<> "$T/host"
    timeout 800 "$T/sg-notifyd" "$T/srv/notify" < "$T/host" > "$T/sink" 2> "$T/nd.err" & ND=$!
    export SG_NS_SOCKET="$T/run/spawn" SG_WINE_SERVER_MOVED=1
    printf 'mount 9p %s %s callers\n' "$T/srv/notify" "$T/m" > "$T/win"
    "$SGNS" -s & SRV=$!
    n=0; while { [ ! -S "$SG_NS_SOCKET" ] || [ ! -S "$T/srv/notify" ]; } && [ $n -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
    V() { "$SGNS" "$T/win" "$@"; }
    out=$(V ls "$T/m" 2> "$T/verr" | tr '\n' ' ')
    case "$out" in *new*) ;; *) grep -q "not permitted" "$T/verr" && WHY="FUSE mounts are not permitted here" || WHY="the view has no notification files: $(head -1 "$T/verr")"
        FILES=0; kill "$SRV" "$ND" 2>/dev/null; SRV='' ND=''; unset SG_NS_SOCKET SG_WINE_SERVER_MOVED; V() { "$@"; } ;; esac
fi

TMPDIR=/var/tmp "$MINGW" -municode -O2 -w -o "$T/probe.exe" "$HERE/viewtoast-probe.c" -lole32 -lruntimeobject -luser32 -luuid 2> "$T/mingw.err" || { fail "probe did not build: $(head -3 "$T/mingw.err")"; exit 1; }
d() { printf 'Z:%s' "$1" | tr / '\\'; }
mkdir -p "$P"; V timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
V "$WS" -w 2>/dev/null
probe() { V timeout -s KILL 60 "$WINE" "$(d "$T/probe.exe")" "$@" 2>/dev/null | tr -d '\r'; }
# post NAME [ENV=VAL] -- AUMID XML SECONDS...: in the background, output to $T/NAME.out; waits for its "show=" line
post() {
    name=$1; shift; envs=''
    while [ "$1" != -- ]; do envs="$envs $1"; shift; done; shift
    # shellcheck disable=SC2086
    V env ${VT_DEBUG:+WINEDEBUG=$VT_DEBUG} $envs timeout -s KILL 90 "$WINE" "$(d "$T/probe.exe")" post "$@" 2> "$T/$name.err" > "$T/$name.out" &   # (no pipe: its first line is waited for)
    n=0; while ! grep -q '^show=' "$T/$name.out" 2>/dev/null && [ $n -lt 120 ]; do sleep 0.25; n=$((n + 1)); done
}
result() { n=0; while [ "$(wc -l < "$T/$1.out")" -lt 2 ] && [ $n -lt "${2:-80}" ]; do sleep 0.25; n=$((n + 1)); done; sed -n 2p "$T/$1.out" | tr -d '\r'; }
line1() { sed -n 1p "$T/$1.out" | tr -d '\r'; }
# the one toast on screen: X Y W H
rect() { probe rects | sed -n 's/^toast //p' | head -1; }
# click_box / click_button N of M: in a toast with one text box and one row of buttons (96 dpi: pad 16, button 32, gap 8, box 30)
click_at() { xdotool mousemove "$1" "$2"; sleep 0.3; xdotool click 1; sleep 0.5; }
# (a box takes no click in the toast's first half second on screen: wait that out, as a person's click would
# come; the probe that finds the toast can be quicker than that on an idle machine)
click_box() { sleep 0.6; set -- $(rect); [ $# = 4 ] || return 1; click_at $(($1 + $3 / 2)) $(($2 + $4 - 71)); }
click_button() { i=$1 m=$2; set -- $(rect); [ $# = 4 ] || return 1; click_at $(($1 + (2 * i - 1) * $3 / (2 * m))) $(($2 + $4 - 32)); }

cat > "$T/in.xml" <<'EOF'
<toast launch="open"><visual><binding template="ToastGeneric"><text>Message from Ann</text><text>Lunch?</text></binding></visual><actions><input id="reply" type="text" placeHolderContent="Type a reply"/><action content="Send" arguments="action=send&amp;to=ann" hint-inputId="reply"/><action content="Later" arguments="later"/></actions></toast>
EOF
cat > "$T/plain.xml" <<'EOF'
<toast launch="open" scenario="reminder"><visual><binding template="ToastGeneric"><text>Plain</text><text>No box here</text></binding></visual><actions><action content="Fine" arguments="fine"/></actions></toast>
EOF

# (the toasts that are clicked and typed into stay until they are answered, scenario="reminder": a toast is on
# screen for 7 s, and on a busy machine the probe that finds where it is can take longer than that)
sed 's/<toast launch="open">/<toast launch="open" scenario="reminder">/' "$T/in.xml" > "$T/long.xml"
# --- 1. a text box in a toast drawn in the program
post a -- SG.Gate.Toast "$(d "$T/long.xml")" 30
is "show=00000000 drawn=1" "$(line1 a)" "a toast with a text box is shown (drawn in the program)"
R1=$(rect)
click_box; xdotool type --delay 40 'see you at 5'; sleep 0.5; xdotool key Return
is "activated args=action=send&to=ann inputs=1 reply=see you at 5" "$(result a)" "a click in the box, typing, Enter: the button beside the box, with what was typed (UserInput, by the input's id)"
post b -- SG.Gate.Toast "$(d "$T/long.xml")" 30
click_box; xdotool type --delay 40 'not nowx'; xdotool key BackSpace; sleep 0.5; click_button 2 2
is "activated args=later inputs=1 reply=not now" "$(result b)" "typed, a character taken back, then the other button: its arguments, and what was typed"
post c -- SG.Gate.Toast "$(d "$T/long.xml")" 30
click_button 1 2
is "activated args=action=send&to=ann inputs=1 reply=" "$(result c)" "a button with nothing typed: the input is there, empty"
post e -- SG.Gate.Toast "$(d "$T/plain.xml")" 30
set -- $(rect); [ $# = 4 ] && click_at $(($1 + $3 / 2)) $(($2 + $4 - 32))
is "activated args=fine inputs=0 reply=(none)" "$(result e)" "a toast without a text box: UserInput is an empty set"
# a toast comes unasked: a click that was meant for what was under it must not give it the keyboard
post u SG_TOAST_INPUT_GUARD_MS=20000 -- SG.Gate.Toast "$(d "$T/long.xml")" 30
click_box; xdotool type --delay 40 'a password'; sleep 0.3; xdotool key Return; sleep 0.5; click_button 1 2
is "activated args=action=send&to=ann inputs=1 reply=" "$(result u)" "a click in a text box in the toast's first moments (here made long) does not give it the keyboard: nothing typed after it, Enter included, reaches the toast"
post w -- SG.Gate.Toast "$(d "$T/long.xml")" 30
set -- $(rect)
if [ $# = 4 ]; then
    xdotool mousemove $(($1 + $3 / 2)) $(($2 + 60)); sleep 0.3; xdotool mousedown 1; sleep 0.2
    xdotool mousemove $(($1 + $3 / 2)) $(($2 + $4 - 71)); sleep 0.2; xdotool mouseup 1; sleep 0.4
    xdotool type --delay 40 'dragged in'; sleep 0.3; xdotool key Return; sleep 0.5
fi
click_button 2 2
is "activated args=later inputs=1 reply=" "$(result w)" "a click that went down elsewhere and came up in a text box does not give it the keyboard either (and does not activate the toast)"
post v -- SG.Gate.Toast "$(d "$T/long.xml")" 30
sleep 0.6; set -- $(rect)
if [ $# = 4 ]; then
    xdotool mousemove $(($1 + $3 / 2)) $(($2 + $4 - 71)); sleep 0.3; xdotool mousedown 1; sleep 0.2
    xdotool mousemove $(($1 + $3 / 2)) $(($2 + 60)); sleep 0.2; xdotool mouseup 1; sleep 0.4
    xdotool type --delay 40 'dragged out'; sleep 0.3; xdotool key Return; sleep 0.5
fi
click_button 2 2
is "activated args=later inputs=1 reply=" "$(result v)" "...nor one that went down in a text box and came up elsewhere"
set -- $R1; set -- "$@" $(V "$WS" -w 2>/dev/null; post f -- SG.Gate.Toast "$(d "$T/plain.xml")" 30; rect)
[ $# = 8 ] && [ "$4" -gt "$8" ] && pass "the box has its row: the toast with one is taller ($4 against $8)" || fail "heights: $*"
set -- $(rect); [ $# = 4 ] && click_at $(($1 + $3 - 24)) $(($2 + 20)); result f > /dev/null

# --- 2. the session's toast host says what was typed
mkfifo "$T/in"
V timeout -s KILL 400 "$WINE" rundll32.exe windows.ui.dll,SgLinuxNotifications < "$T/in" > "$T/hostout" 2>/dev/null & HP=$!
exec 3<> "$T/in"
n=0; while ! grep -q READY "$T/hostout" 2>/dev/null && [ $n -lt 120 ]; do sleep 0.5; n=$((n + 1)); done
grep -q READY "$T/hostout" && pass "the toast host starts" || fail "no READY from the host"
printf 'SHOW 5\tSG.LinuxApp.org.gate.Mail\tGate Mail\t%s\n' "$(tr -d '\n' < "$T/long.xml")" >&3
n=0; while [ -z "$(rect)" ] && [ $n -lt 20 ]; do sleep 0.5; n=$((n + 1)); done
click_box; xdotool type --delay 40 'from the host'; sleep 0.5; xdotool key Return; sleep 1.5
is "INPUT 5${TAB}reply${TAB}from the host|ACT 5${TAB}action=send&to=ann" "$(tr -d '\r' < "$T/hostout" | grep -e '^INPUT' -e '^ACT' | tr '\n' '|' | sed 's/|$//')" "the host: what was typed (INPUT), then the action (ACT)"
grep -q '^ACT' "$T/hostout" || echo "  (the host's toast: '$(rect)'; the host said: $(tr -d '\r' < "$T/hostout" | tr '\n' '|' | cut -c1-300))"

# --- 3. posted as files
if [ "$FILES" = 0 ]; then
    echo "SKIP  the rows of toasts posted as files: $WHY"
else
    sinkline() { grep "^post${TAB}" "$T/sink" | tail -1; }
    posts() { grep -c "^post${TAB}" "$T/sink"; }
    f() { printf '%s' "$L" | cut -f"$1"; }
    python3 - "$T/logo.bmp" <<'EOF'
import struct, sys
w, h = 300, 200
row = b''.join(bytes((x % 256, (x * 7) % 256, 200)) for x in range(w)) + b'\0' * ((4 - w * 3 % 4) % 4)
data = row * h
open(sys.argv[1], 'wb').write(b'BM' + struct.pack('<IHHI', 54 + len(data), 0, 0, 54) + struct.pack('<IiiHHIIiiII', 40, w, h, 1, 24, 0, len(data), 2835, 2835, 0, 0) + data)
EOF
    sed "s|<text>Message from Ann</text>|<text>Message from Ann</text><image placement=\"appLogoOverride\" src=\"$(d "$T/logo.bmp" | sed 's/\\/\\\\/g')\"/>|" "$T/in.xml" > "$T/logo.xml"
    n0=$(posts)
    post g "SG_WINE_TOAST_FILES=$T/m" -- Gate.Mail.App "$(d "$T/logo.xml")" 30
    is "show=00000000 drawn=0" "$(line1 g)" "in the view, asked to: Show succeeds and draws nothing in the program"
    [ -n "${VT_DEBUG:-}" ] && grep -v "^wine: \|fixme" "$T/g.err" | head -20
    is "$((n0 + 1))" "$(posts)" "...the notification server has it"
    L=$(sinkline); KEY=$(f 2); ID=$(f 3)
    case "$KEY" in windows:*probe.exe*) pass "...as the Windows program's own (the server's finding: $KEY)" ;; *) fail "poster key: $KEY" ;; esac
    is "Message from Ann|Lunch?|a0\\tSend\\na1\\tLater" "$(f 6)|$(f 7)|$(f 8)" "...title, body and its buttons by number"
    is "Gate.Mail.App" "$(f 9)" "...the notifier's application ID"
    X=$(f 10)
    case "$X" in '<toast launch="default"><visual><binding template="ToastGeneric"><text>Message from Ann</text><text>Lunch?</text></binding></visual><actions><input type="text" id="reply" placeHolderContent="Type a reply"/><action content="Send" arguments="a0" hint-inputId="reply"/><action content="Later" arguments="a1"/></actions></toast>')
        pass "...the toast written anew: texts, the text box, buttons by number" ;; *) fail "toast: $X" ;; esac
    case "$X" in *action=send*|*logo.bmp*|*'<image'*) fail "the program's arguments or its picture's path went to the server: $X" ;; *) pass "...the program's arguments and the picture's path stay with the program" ;; esac
    IC=$(f 11)
    is "PNG 128x85" "$(python3 -c "
import struct, sys
b = open(sys.argv[1], 'rb').read()
print('PNG %dx%d' % struct.unpack('>II', b[16:24]) if b[:8] == b'\x89PNG\r\n\x1a\n' else 'not a PNG')" "$IC" 2>&1)" "...its picture (a BMP file of 300x200) as PNG bytes of 128 pixels at most, in the server's file"
    printf 'input\t%s\t%s\treply\tsee you there\naction\t%s\t%s\ta0\n' "$KEY" "$ID" "$KEY" "$ID" >&9
    is "activated args=action=send&to=ann inputs=1 reply=see you there" "$(result g)" "what the host sends back: Activated with the action's own arguments and what was typed"

    post h "SG_WINE_TOAST_FILES=$T/m" -- Gate.Mail.App "$(d "$T/in.xml")" 30
    [ -n "${VT_DEBUG:-}" ] && { line1 h; grep -v "^wine: \|fixme" "$T/h.err" | head; cat "$T/nd.err"; tail -3 "$T/sink" | cut -c1-200; }
    L=$(sinkline); printf 'action\t%s\t%s\tdefault\n' "$KEY" "$(f 3)" >&9
    is "activated args=open inputs=0 reply=(none)" "$(result h)" "a click on the toast itself: the toast's launch arguments"
    post i "SG_WINE_TOAST_FILES=$T/m" -- Gate.Mail.App "$(d "$T/in.xml")" 30
    L=$(sinkline); printf 'closed\t%s\t%s\tdismissed\n' "$KEY" "$(f 3)" >&9
    is "dismissed reason=0" "$(result i)" "dismissed at the host: Dismissed, by the person"
    post j "SG_WINE_TOAST_FILES=$T/m" -- Gate.Mail.App "$(d "$T/in.xml")" 30 hide 1500
    L=$(sinkline)
    is "dismissed reason=1" "$(result j)" "Hide: Dismissed, hidden by the program"
    grep -q "^close${TAB}.*${TAB}$(f 3)${TAB}withdrawn" "$T/sink" && pass "...and the server was told to withdraw it" || fail "no close line for $(f 3)"

    cat > "$T/proto.xml" <<'EOF'
<toast launch="https://example.invalid/launch" activationType="protocol"><visual><binding template="ToastGeneric"><text>Open it</text></binding></visual><actions><action content="Open" arguments="https://example.invalid/x" activationType="protocol"/></actions></toast>
EOF
    post k "SG_WINE_TOAST_FILES=$T/m" -- Gate.Mail.App "$(d "$T/proto.xml")" 4
    L=$(sinkline)
    case "$(f 10)" in *example.invalid*|*activationType*|*protocol*) fail "an address to open went to the host: $(f 10)" ;; *'arguments="a0"'*) pass "an action that opens an address: the address stays with the program (the host is given nothing to open)" ;; *) fail "protocol toast: $(f 10)" ;; esac
    result k 40 > /dev/null

    n0=$(posts)
    post r "SG_WINE_TOAST_FILES=$T/m" -- Gate.Mail.App "$(d "$T/in.xml")" 8 hide 0 news "$(d "$T/plain.xml")"
    FIRST=$(grep "^post${TAB}" "$T/sink" | tail -2 | head -1 | cut -f3); L=$(sinkline)
    [ "$(posts)" = "$((n0 + 2))" ] && [ "$(f 6)" = Plain ] && grep -q "^close${TAB}.*${TAB}$FIRST${TAB}replaced" "$T/sink" && pass "a second toast with the first's tag: posted as its replacement (the server closes the first as replaced)" || fail "tag replacement: posts $n0 -> $(posts), last '$(f 6)', $(grep -c "replaced" "$T/sink") replaced"
    printf 'action\t%s\t%s\ta0\n' "$KEY" "$(f 3)" >&9
    [ -n "${VT_DEBUG:-}" ] && { cat "$T/r.out"; grep -e "sg_files" -e "raise_event" -e "notifier_Show" -e err: "$T/r.err" | cut -c1-200 | head -30; tail -4 "$T/sink" | cut -c1-120; }
    is "activated args=fine inputs=0 reply=(none)" "$(result r)" "...and what comes back for the second is the second's"

    # without the variable, and with files that are not there: as before
    n0=$(posts)
    post l -- Gate.Mail.App "$(d "$T/plain.xml")" 30
    is "show=00000000 drawn=1 $n0" "$(line1 l) $(posts)" "in the view without SG_WINE_TOAST_FILES: drawn in the program, nothing posted"
    set -- $(rect); [ $# = 4 ] && click_at $(($1 + $3 - 24)) $(($2 + 20)); result l > /dev/null
    post o "SG_WINE_TOAST_FILES=$T/nowhere" -- Gate.Mail.App "$(d "$T/plain.xml")" 30
    is "show=00000000 drawn=1" "$(line1 o)" "asked to, and no notification files there: drawn in the program"
    set -- $(rect); [ $# = 4 ] && click_at $(($1 + $3 - 24)) $(($2 + 20)); result o > /dev/null

    # two instances of one program post at the same moment: each gets its own ID (from the open it committed
    # through), so what the host sends back for one reaches that one
    sed 's/Message from Ann/Instance one/; s/action=send&amp;to=ann/one/' "$T/in.xml" > "$T/one.xml"
    sed 's/Message from Ann/Instance two/; s/action=send&amp;to=ann/two/' "$T/in.xml" > "$T/two.xml"
    V env "SG_WINE_TOAST_FILES=$T/m" timeout -s KILL 90 "$WINE" "$(d "$T/probe.exe")" post Gate.Mail.App "$(d "$T/one.xml")" 30 2>/dev/null > "$T/i1.out" &
    V env "SG_WINE_TOAST_FILES=$T/m" timeout -s KILL 90 "$WINE" "$(d "$T/probe.exe")" post Gate.Mail.App "$(d "$T/two.xml")" 30 2>/dev/null > "$T/i2.out" &
    n=0; while { ! grep -q '^show=' "$T/i1.out" 2>/dev/null || ! grep -q '^show=' "$T/i2.out" 2>/dev/null; } && [ $n -lt 120 ]; do sleep 0.25; n=$((n + 1)); done
    I1=$(grep "^post${TAB}.*${TAB}Instance one${TAB}" "$T/sink" | tail -1 | cut -f3); I2=$(grep "^post${TAB}.*${TAB}Instance two${TAB}" "$T/sink" | tail -1 | cut -f3)
    printf 'action\t%s\t%s\ta0\n' "$KEY" "$I2" >&9; sleep 1; printf 'action\t%s\t%s\ta0\n' "$KEY" "$I1" >&9
    is "activated args=one inputs=0 reply=(none)|activated args=two inputs=0 reply=(none)" "$(result i1)|$(result i2)" "two instances of one program posting at once: each is answered for its own toast"

    # where the files are is not the program's to say: the directory form outside a gate's harness is not
    # honoured, and nothing is written through a link planted where a file of the server's should be
    n0=$(posts)
    post x "SG_WINE_TOAST_FILES=$T/m" SG_GATE_HOME= -- Gate.Mail.App "$(d "$T/plain.xml")" 30
    is "show=00000000 drawn=1 $n0" "$(line1 x) $(posts)" "a directory named in SG_WINE_TOAST_FILES outside a gate's harness is not used: drawn in the program, nothing posted"
    set -- $(rect); [ $# = 4 ] && click_at $(($1 + $3 - 24)) $(($2 + 20)); result x > /dev/null
    mkdir -p "$T/fake/post"; : > "$T/fake/new"; : > "$T/fake/event"; echo untouched > "$T/victim"; ln -s "$T/victim" "$T/fake/ctl"
    post y "SG_WINE_TOAST_FILES=$T/fake" -- Gate.Mail.App "$(d "$T/plain.xml")" 30
    is "show=00000000 drawn=1|untouched|" "$(line1 y)|$(cat "$T/victim")|$(ls "$T/fake/post" | tr '\n' ' ')" "a directory with a link planted as its ctl, and no files of a server: nothing is written through the link, no file is created, the toast is drawn in the program"
    set -- $(rect); [ $# = 4 ] && click_at $(($1 + $3 - 24)) $(($2 + 20)); result y > /dev/null

    # the toast host never posts what it is handed (it would be handed it again)
    exec 3>&-; sleep 1; kill "$HP" 2>/dev/null; HP=''
    rm -f "$T/in"; mkfifo "$T/in"
    V env "SG_WINE_TOAST_FILES=$T/m" timeout -s KILL 200 "$WINE" rundll32.exe windows.ui.dll,SgLinuxNotifications < "$T/in" > "$T/hostout2" 2>/dev/null & HP=$!
    exec 3<> "$T/in"
    n=0; while ! grep -q READY "$T/hostout2" 2>/dev/null && [ $n -lt 120 ]; do sleep 0.5; n=$((n + 1)); done
    n0=$(posts)
    printf 'SHOW 6\tSG.LinuxApp.org.gate.Mail\tGate Mail\t%s\n' "$(tr -d '\n' < "$T/plain.xml")" >&3
    n=0; while [ -z "$(rect)" ] && [ $n -lt 16 ]; do sleep 0.5; n=$((n + 1)); done
    [ -n "$(rect)" ] && [ "$(posts)" = "$n0" ] && pass "the toast host, with the variable in its environment: draws what it is handed, posts nothing" || fail "the host posted what it was handed (toast on screen: '$(rect)', posts $n0 -> $(posts))"
fi
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
