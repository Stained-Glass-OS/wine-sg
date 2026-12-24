#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Signing out asks each program in turn and believes only that program's own answers, and Notepad loses nothing by it
# (patches/sg/8984 wineboot, 5931 notepad):
#   - a program that ends itself while answers of its windows are still owed does not disturb the next one: a program
#     that refuses stops the sign-out and stays (its answer was taken for given and it was ended), one that answers
#     ends at once (sign-out stopped at "Waiting for Program: Untitled - Notepad" with an empty Notepad);
#   - an empty Notepad ends at once, no dialog;
#   - two Notepad windows with unsaved text: both texts come back at the next start (the second wrote over the first);
#     a sign-out that is cancelled afterwards leaves no copy behind;
#   - with "Restore previous session" off, Notepad asks, is named as what sign-out waits for, and Cancel keeps it.
# test/signoutapps-probe.c.
#
#   WINE=/opt/wine-sg/bin/wine test/signoutapps-gate.sh
#   WINESERVER=... when it is not beside $WINE (a build tree)
# Mutants: SG_MUTANT_SIGNOUT_LATE_ANSWER (programs/wineboot/shutdown.c), SG_MUTANT_NP_LAST_WINDOW_ONLY,
# SG_MUTANT_NP_FORGETS_UNSAVED (programs/notepad/main.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER=$(sg_wineserver)
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
DPY="${DPY:-$((700 + $$ % 200))}"
RC=0 XP=
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
[ "$DPY" = 0 ] && { echo "refusing display :0"; exit 2; }
for need in Xvfb xdpyinfo "$MINGW"; do command -v "$need" >/dev/null || { echo "SKIP: $need missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-signoutapps.XXXXXX)
cleanup() {
    WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null
    sg_kill_prefix "$T/prefix" 2>/dev/null
    [ -n "$XP" ] && kill "$XP" 2>/dev/null
    rm -f "/tmp/.X${DPY}-lock"; rm -rf "$T"
}
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -municode -O2 -o "$T/probe.exe" "$HERE/signoutapps-probe.c" -luser32 || { fail "probe did not build"; exit 1; }
Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
mkdir -p "$T/prefix"
export DISPLAY=":$DPY" WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
i=0; while ! xdpyinfo >/dev/null 2>&1 && [ $i -lt 20 ]; do sleep 0.25; i=$((i + 1)); done
DISPLAY='' timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
KEY='HKCU\Software\Microsoft\Notepad'

alive() { kill -0 "$1" 2>/dev/null && ! grep -q '^State:.*Z' "/proc/$1/status" 2>/dev/null; }
P() { timeout -s KILL 90 "$WINE" "$T/probe.exe" "$@" 2>/dev/null | tr -d '\r'; }
start_probe() {   # OUT MODE [TITLE]: until it says READY; its pid in PID
    _o=$1; shift
    "$WINE" "$T/probe.exe" "$@" > "$T/$_o.out" 2>/dev/null & PID=$!
    i=0; while ! grep -q READY "$T/$_o.out" 2>/dev/null && [ $i -lt 60 ]; do sleep 0.5; i=$((i + 1)); done
}
notepad() { "$WINE" notepad >/dev/null 2>&1 & NP=$!; }
end_session() {   # wineboot --end-session, a dialog looked for meanwhile (and cancelled): took=seconds rc= dlg=
    s=$(date +%s%N)
    timeout -s KILL 60 "$WINE" wineboot --end-session >/dev/null 2>&1 & WB=$!
    P dialog "$1" CANCEL > "$T/dlg.out" & D=$!
    wait $WB; rc=$?; took=$(( ($(date +%s%N) - s) / 1000000 ))
    wait $D; dlg=$(cat "$T/dlg.out")
}

# 1. the next program refuses: it is asked, and stays (the leaver first: programs are asked in process id order)
start_probe leaver1 leaver; start_probe refuses refuses "Refusing Gate Window"; R=$PID
a=$(sed -n 's/^READY \([0-9]*\).*/\1/p' "$T/leaver1.out"); b=$(sed -n 's/^READY \([0-9]*\).*/\1/p' "$T/refuses.out")
[ "${a:-9}" -lt "${b:-0}" ] || fail "the programs are not in order ($a, $b): the round proves nothing"
end_session 3000
if alive "$R" && ! grep -q 'ENDSESSION 1' "$T/refuses.out"; then pass "a program that refuses stops the sign-out and stays, whatever ended before it"
else fail "the refusing program was ended without its answer: $(tr -d '\r' < "$T/refuses.out" | tr '\n' ' ')"; fi
alive "$R" && { kill "$R"; wait "$R" 2>/dev/null; }

# 2. the next program answers: no waiting
start_probe leaver2 leaver; start_probe answers answers "Answering Gate Window"; A=$PID
end_session 8000
[ "$dlg" = "dialog=none" ] && [ "$took" -lt 4500 ] && ! alive "$A" && pass "a program that answers is ended at once, no dialog (${took} ms)" \
    || fail "answering program: ${took} ms, $dlg, $(alive "$A" && echo still running || echo gone)"
alive "$A" && kill "$A" 2>/dev/null

# 3. an empty Notepad after a leaver
start_probe leaver3 leaver; notepad; P type '' 1 >/dev/null
end_session 8000
[ "$dlg" = "dialog=none" ] && [ "$took" -lt 4500 ] && ! alive "$NP" && pass "an empty Notepad ends at once (${took} ms)" \
    || fail "empty Notepad: ${took} ms, $dlg, $(alive "$NP" && echo still running || echo gone)"
alive "$NP" && kill "$NP" 2>/dev/null

# 4. two Notepad windows with unsaved text
notepad; N1=$NP; P type 'first window text' 1 > "$T/t1"; notepad; N2=$NP; P type 'second window text' 2 > "$T/t2"
grep -q 'typed=1' "$T/t1" && grep -q 'typed=1' "$T/t2" || fail "could not type into two Notepads: $(cat "$T/t1" "$T/t2")"
end_session 3000
alive "$N1" || alive "$N2" && fail "Notepad with unsaved text kept for the next start did not end ($dlg)"
notepad; P type '' 1 >/dev/null; sleep 2
P notepads > "$T/back"
if grep -q '^modified=1 text=first window text$' "$T/back" && grep -q '^modified=1 text=second window text$' "$T/back"; then
    pass "the unsaved text of two Notepad windows comes back at the next start, still unsaved"
else fail "after the sign-out Notepad has: $(tr '\n' '|' < "$T/back")"; fi
"$WINE" reg query "$KEY" /v sgUnsaved >/dev/null 2>&1 && fail "the kept text is still recorded after it came back"

# 5. asked, and then told the session goes on: the copies it made are gone again, its text is not
P asked > "$T/asked"
grep -q '^answer=1$' "$T/asked" && ! "$WINE" reg query "$KEY" /v sgUnsaved 2>/dev/null | grep -q 'tab[0-9]' \
    && [ "$(P notepads | grep -c '^modified=1')" = 2 ] && pass "a sign-out that is cancelled leaves no copy behind" \
    || fail "after a cancelled sign-out: $(tr '\n' '|' < "$T/asked") $("$WINE" reg query "$KEY" /v sgUnsaved 2>/dev/null | tr -d '\r' | tr '\n' ' ')"
kill "$NP" 2>/dev/null; wait "$NP" 2>/dev/null

# 6. "Restore previous session" off: it asks, sign-out names it, Cancel keeps it and its text
"$WINE" reg add "$KEY" /v sgRestoreSession /t REG_DWORD /d 0 /f >/dev/null 2>&1
notepad; P type 'not saved' 1 >/dev/null
end_session 12000
case "$dlg" in *Notepad*"isn't responding"*) pass "Notepad with unsaved text is named as what sign-out waits for" ;; *) fail "blocking Notepad: $dlg" ;; esac
P notepads > "$T/kept"
alive "$NP" && grep -q '^modified=1 text=not saved$' "$T/kept" && pass "Cancel: Notepad and its text stay" \
    || fail "after Cancel: $(alive "$NP" && echo running || echo gone) $(tr '\n' '|' < "$T/kept")"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
