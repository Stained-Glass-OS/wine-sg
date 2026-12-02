#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# New > Shortcut and the Create Shortcut wizard (patches/sg/8313; ledger i1316). The New menus
# had no Shortcut. As on Windows, HKCR\.lnk\ShellNew's Command ("rundll32 appwiz.cpl,NewLinkHere
# %1") makes an empty "New Shortcut.lnk" and runs the wizard on it: the item (a program, file or
# folder, a program on the path with arguments, an Internet address), then the name; Finish
# writes the shortcut in place of the empty file; Cancel removes it; an item that is not there
# is refused with a message. Shortcut comes first after Folder. test/shellnew-probe.c lists and
# invokes the folder background menu's New; test/newshortcut-probe.c drives the wizard.
#
#   WINE=/opt/wine-sg/bin/wine test/newshortcut-gate.sh
# Mutant: SG_MUTANT_SHELLNEW_NO_COMMAND (include/wine/sgshellnew.h: shell32 rebuilt).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
command -v Xvfb >/dev/null || { echo "SKIP: needs Xvfb"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
DPY=${SG_NEWSC_DPY:-135}; XP=""
T=$(mktemp -d /var/tmp/sg-newshortcut.XXXXXX)
# before WINEPREFIX is set: sg_kill_prefix ends whatever carries it
Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER DISPLAY=":$DPY"
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "$XP" ] && kill "$XP" 2>/dev/null; rm -f "/tmp/.X$DPY-lock"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
"$MINGW" -O2 -municode -o "$T/shellnew-probe.exe" "$HERE/shellnew-probe.c" -lole32 -lshell32 -luuid -luser32 &&
"$MINGW" -O2 -municode -o "$T/newshortcut-probe.exe" "$HERE/newshortcut-probe.c" -lole32 -lshell32 -luuid -luser32 -lcomctl32 ||
    { fail "probes did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/shellnew-probe.exe" "$T/newshortcut-probe.exe" "$WINEPREFIX/drive_c/"
W="$WINEPREFIX/drive_c/work"; mkdir -p "$W" "$WINEPREFIX/drive_c/Program Files/Gate App"
cp "$T/shellnew-probe.exe" "$WINEPREFIX/drive_c/Program Files/Gate App/gate app.exe"
P() { timeout -s KILL 60 "$WINE" 'C:\shellnew-probe.exe' 'C:\work' "$@" 2>/dev/null | tr -d '\r'; }
# New > Shortcut, not through a pipe: the wizard it starts would hold the pipe open
N() { timeout -s KILL 60 "$WINE" 'C:\shellnew-probe.exe' 'C:\work' '&Shortcut' >/dev/null 2>&1 </dev/null; }
D() { timeout -s KILL 60 "$WINE" 'C:\newshortcut-probe.exe' "$@" 2>/dev/null | tr -d '\r'; }

P > "$T/list.out"
echo "      New: $(sed -n 's/^item //p' "$T/list.out" | tr '\n' '|')"
first=$(sed -n 's/^item //p' "$T/list.out" | tr -d '&' | grep -v -e '^Folder$' -e '^$' | head -1)
[ "$first" = Shortcut ] && [ "$(tr -d '&' < "$T/list.out" | grep -cx 'item Shortcut')" = 1 ] \
    && pass "New offers Shortcut, once, first after Folder" || fail "New: first item after Folder is '$first' ($(tr '\n' '|' < "$T/list.out"))"

# 1. a program with arguments, the name suggested from it
N
out=$(D finish '"C:\Program Files\Gate App\gate app.exe" /x 1' -)
echo "$out" | sed 's/^/      /'
timeout -s KILL 30 "$WINESERVER" -w 2>/dev/null
[ -f "$W/gate app.lnk" ] && [ ! -e "$W/New Shortcut.lnk" ] \
    && pass "Finish: the shortcut written under the suggested name ('gate app'), the empty file gone" \
    || fail "after Finish: $(ls "$W" | tr '\n' '|')"
r=$(D read 'C:\work\gate app.lnk')
printf '%s\n' "$r" | grep -qx 'path C:\\Program Files\\Gate App\\gate app.exe' && printf '%s\n' "$r" | grep -qx 'args /x 1' \
    && pass "...to the program, with its arguments" || fail "shortcut: $(echo "$r" | tr '\n' '|')"

# 2. a program on the path by its name, named by the person
N
D finish 'notepad' 'My Editor' >/dev/null
r=$(D read 'C:\work\My Editor.lnk')
printf '%s\n' "$r" | grep -qi 'path C:\\windows\\system32\\notepad.exe' && pass "a program's name on the path: its full path, the name typed" \
    || fail "notepad: $(ls "$W" | tr '\n' '|') $(echo "$r" | tr '\n' '|')"

# 3. an Internet address: an Internet shortcut
N
D finish 'https://example.org/' - >/dev/null
grep -q 'URL=https://example.org/' "$W/New Internet Shortcut.url" 2>/dev/null \
    && pass "an address: 'New Internet Shortcut.url'" || fail "address: $(ls "$W" | tr '\n' '|')"

# 4. not there: refused, the wizard stays; then Cancel removes the empty file
N
out=$(D missing 'C:\no\such\thing.exe')
echo "$out" | grep -qx 'message shown' && echo "$out" | grep -qx 'page target' \
    && pass "an item that is not there: a message, and the wizard stays on the item" || fail "missing: $(echo "$out" | tr '\n' '|')"
timeout -s KILL 30 "$WINESERVER" -w 2>/dev/null
[ ! -e "$W/New Shortcut.lnk" ] && pass "Cancel removes the empty New Shortcut.lnk" || fail "after Cancel: $(ls "$W" | tr '\n' '|')"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
