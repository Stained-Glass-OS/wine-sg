#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Renaming on the desktop (patches/sg/9031, shellfix3's walk): F2 did nothing, an icon's menu's
# Rename did nothing, and a new item made from the desktop's New menu could not be named. As
# Windows' desktop: an edit box over the icon's name with the name selected up to its
# extension; Enter or a click elsewhere renames, Esc leaves it; a character a file name cannot
# hold is refused; a new item opens the box at once. Typed and clicked on X, read back from the
# desktop's dump (SG_DESKTOP_DUMP: rename=, renametext=, renamesel=) and the Desktop folder.
#   WINE=/opt/wine-sg/bin/wine test/deskrename-gate.sh
# Mutant: explorer built with -DSG_MUTANT_DESKTOP_NO_RENAME.
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
command -v xvfb-run >/dev/null && command -v xdotool >/dev/null || { echo "SKIP: needs xvfb-run, xdotool"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-deskrename.XXXXXX)
REAL_HOME=$(getent passwd "$(id -un)" | cut -d: -f6); REAL_HOME=${REAL_HOME:-$SG_REAL_HOME}
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;winedbg.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT INT TERM
"$MINGW" -O2 -o "$T/vdesk-probe.exe" "$HERE/vdesk-probe.c" -ldwmapi -lgdi32 -lole32 || { echo "FAIL  probe did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
sg_prefix_safe "$WINEPREFIX" || exit 1
cp "$T/vdesk-probe.exe" "$WINEPREFIX/drive_c/"
"$WINE" reg add 'HKCU\Software\Wine\Explorer' /v Desktop /d shell /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\Explorer\Desktops' /v shell /d 1024x700 /f >/dev/null 2>&1
"$WINESERVER" -w
DESK=$("$WINE" winepath -u 'C:\users\'"$(id -un)"'\Desktop' 2>/dev/null | tr -d '\r')
case "$(realpath -m "$DESK")/" in "$REAL_HOME"/*) echo "FAIL  refusing: the Desktop is in the real home"; exit 1;; esac
case "$(realpath -m "$DESK")" in "$T"/*|"$SG_GATE_HOME"/*) ;; *) echo "FAIL  the Desktop is outside the gate's folder: $DESK"; exit 1;; esac
mkdir -p "$DESK"; echo x > "$DESK/report.txt"; mkdir "$DESK/old folder"

cat > "$T/session.sh" <<EOS
#!/bin/sh
case "\$DISPLAY" in :0|:0.0) echo "refusing DISPLAY :0"; exit 1;; esac
T="$T"; WINE="$WINE"; DESK="$DESK"; DUMP="$WINEPREFIX/drive_c/desk.txt"
R="\$T/results.txt"; : > "\$R"
pass() { printf 'PASS  %s\n' "\$*" >> "\$R"; }
fail() { printf 'FAIL  %s\n' "\$*" >> "\$R"; }
dump() { { tr -d '\r' < "\$DUMP"; } 2>/dev/null; }
field() { dump | head -1 | grep -o " \$1=[^ ]*" | sed "s/^ \$1=//"; }
text() { dump | head -1 | sed -n 's/.* renametext=\[\([^]]*\)\].*/\1/p'; }
at() { dump | grep " \$1\\\$" | head -1 | cut -d' ' -f3 | tr ',' ' '; }
has_item() { dump | grep -q " \$1\\\$"; }
renaming() { [ -n "\$(field rename)" ]; }
wait_for() { t=\$1; shift; i=0; while ! "\$@" && [ \$i -lt \$((t * 4)) ]; do sleep 0.25; i=\$((i + 1)); done; "\$@"; }
menu_open() { [ "\$("\$WINE" vdesk-probe.exe find '#32768' 2>/dev/null | tr -d '\r')" = "found=1" ]; }
cd "\$(dirname "\$DUMP")" || exit 1
export SG_DESKTOP_DUMP='C:\\desk.txt'
"\$WINE" explorer /desktop=shell,1024x700 > "\$T/explorer.txt" 2>&1 &
sleep 6
"\$WINE" cmd /c "ping -n 2000 127.0.0.1 >nul" >/dev/null 2>&1 &
"\$WINE" vdesk-probe.exe window Away 600 380 >/dev/null 2>&1 &
wait_for 30 has_item report.txt
# F2 on a selected file: the box, the name selected up to ".txt"
set -- \$(at report.txt); xdotool mousemove "\$1" "\$2" click 1; sleep 1
xdotool key F2
if wait_for 10 renaming && [ "\$(text)" = "report.txt" ] && [ "\$(field renamesel)" = "0,6" ]; then
    pass "F2: the rename box with report.txt, \"report\" selected"
else fail "F2: rename='\$(field rename)' text='\$(text)' sel='\$(field renamesel)'"; fi
xdotool type summary; sleep 0.5; echo "after typing: \$(dump | head -1)" > "\$T/typed.txt"; xdotool key Return
wait_for 10 has_item summary.txt
if [ -e "\$DESK/summary.txt" ] && [ ! -e "\$DESK/report.txt" ] && ! renaming; then
    pass "typed name + Enter: renamed to summary.txt (the extension kept)"
else fail "Enter: \$(ls "\$DESK" | tr '\n' '|') rename='\$(field rename)'"; fi
# Esc leaves the name
set -- \$(at summary.txt); xdotool mousemove "\$1" "\$2" click 1; sleep 1
xdotool key F2; wait_for 10 renaming; xdotool type zzz; xdotool key Escape; sleep 2
[ -e "\$DESK/summary.txt" ] && [ ! -e "\$DESK/zzz.txt" ] && ! renaming && pass "Esc: the name stays" || fail "Esc: \$(ls "\$DESK" | tr '\n' '|')"
# what a file name cannot hold is refused as it is typed
set -- \$(at summary.txt); xdotool mousemove "\$1" "\$2" click 1; sleep 1
xdotool key F2; wait_for 10 renaming; xdotool type 'a:b*c'; sleep 0.5
[ "\$(text)" = "abc.txt" ] && pass "':' and '*' are refused while typing (abc.txt)" || fail "bad characters: text='\$(text)'"
xdotool key Escape; sleep 1
# the icon's menu's Rename, then a click elsewhere keeps what was typed
set -- \$(at "old folder"); xdotool mousemove "\$1" "\$2" click 3; wait_for 10 menu_open
xdotool key r; sleep 1
if wait_for 10 renaming && [ "\$(text)" = "old folder" ]; then
    xdotool type 'new folder name'; xdotool mousemove 800 600 click 1; sleep 2
    [ -d "\$DESK/new folder name" ] && [ ! -e "\$DESK/old folder" ] && pass "the menu's Rename on a folder, a click elsewhere renames it" \
        || fail "menu rename: \$(ls "\$DESK" | tr '\n' '|')"
else fail "the menu's Rename opened no box: rename='\$(field rename)' text='\$(text)'"; xdotool key Escape; fi
# New > Text Document: named at once
xdotool mousemove 900 150 click 3; wait_for 10 menu_open
xdotool key w; sleep 0.5; xdotool key t; sleep 1
if wait_for 10 renaming && [ "\$(text)" = "New Text Document.txt" ] && [ "\$(field renamesel)" = "0,17" ]; then
    xdotool type todo; xdotool key Return; sleep 2
    [ -e "\$DESK/todo.txt" ] && pass "New > Text Document opens the rename box at once; typed todo: todo.txt" || fail "new item: \$(ls "\$DESK" | tr '\n' '|')"
else fail "New > Text Document: rename='\$(field rename)' text='\$(text)' sel='\$(field renamesel)' (\$(ls "\$DESK" | tr '\n' '|'))"; fi
EOS
chmod +x "$T/session.sh"
timeout -s KILL 400 xvfb-run -a -s '-screen 0 1024x700x24' "$T/session.sh"
cat "$T/results.txt" 2>/dev/null; [ -n "${SG_DEBUG:-}" ] && cat "$T/typed.txt"
grep -q '^FAIL' "$T/results.txt" 2>/dev/null && RC=1
[ "$(grep -c '^PASS' "$T/results.txt" 2>/dev/null)" -ge 6 ] || { echo "FAIL  not every check ran"; RC=1; }
[ $RC = 0 ] && echo "deskrename-gate: all PASS" || echo "deskrename-gate: FAIL"
exit $RC
