#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The Run box (Win+R) with arguments (patches/sg/9026, ledger i1150). Wine handed the whole line to
# ShellExecuteEx as the file: "cmd /k set X" gave "Path not found.", "notepad t1.bat" "File not found.".
# As Windows' Run box: environment strings expanded; a quoted file, else the shortest leading part
# that names something to run (a file, a program on the path or in App Paths), the rest its
# parameters; run in the person's profile folder. test/rundlg-probe.c types into the real box.
#   WINE=/opt/wine-sg/bin/wine test/rundlg-gate.sh
# Mutant: shell32 built with -DSG_MUTANT_RUN_WHOLE_LINE.
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW not installed"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-rundlg.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;winedbg.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT INT TERM
"$MINGW" -O2 -municode -o "$T/rundlg-probe.exe" "$HERE/rundlg-probe.c" || { fail "probe did not build"; exit 1; }
sg_gate_display || exit $?
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
sg_prefix_safe "$WINEPREFIX" || exit 1
C="$WINEPREFIX/drive_c"
cp "$T/rundlg-probe.exe" "$C/"
mkdir -p "$C/Program Files/Arg Probe"; cp "$T/rundlg-probe.exe" "$C/Program Files/Arg Probe/argprobe.exe"
# a program known by its name through App Paths, as installers register them (Windows' Run box finds those)
"$WINE" reg add 'HKLM\Software\Microsoft\Windows\CurrentVersion\App Paths\rundlg-probe.exe' /ve /d 'C:\rundlg-probe.exe' /f >/dev/null 2>&1
# i0856: Firefox's own App Paths entry is a quoted path ("firefox C:\users\...\video.html" gave "Path not found.")
"$WINE" reg add 'HKLM\Software\Microsoft\Windows\CurrentVersion\App Paths\argfox.exe' /ve /d '"C:\Program Files\Arg Probe\argprobe.exe"' /f >/dev/null 2>&1
run() { timeout -s KILL 60 "$WINE" 'C:\rundlg-probe.exe' run "$1" 2>/dev/null | tr -d '\r'; sleep 2; }
out() { { tr -d '\r' < "$C/$1"; } 2>/dev/null | tr '\n' '|'; }
# the person's profile folder, as Windows' Run box starts what it runs
prof=$("$WINE" cmd /c echo %USERPROFILE% 2>/dev/null | tr -d '\r')

r=$(run 'cmd /c cd > C:\cwd.txt')
[ "$r" = ran ] && [ "$(out cwd.txt)" = "$prof|" ] && pass "\"cmd /c cd > C:\\cwd.txt\": cmd with its parameters, in the profile folder ($prof)" \
    || fail "cmd with parameters: $r; cwd.txt '$(out cwd.txt)' (want $prof)"
r=$(run 'rundlg-probe args C:\a1.txt one two')
[ "$r" = ran ] && [ "$(out a1.txt)" = "cwd=$prof|arg=one|arg=two|" ] && pass "a program by its App Paths name, two parameters" || fail "by name: $r; '$(out a1.txt)'"
r=$(run 'rundlg-probe args C:\a6.txt C:\users\someone\m3\video.html')
[ "$r" = ran ] && [ "$(out a6.txt)" = "cwd=$prof|arg=C:\\users\\someone\\m3\\video.html|" ] && pass "a program by its App Paths name and a file path (i0856)" || fail "App Paths + file (i0856): $r; '$(out a6.txt)'"
r=$(run 'argfox args C:\a5.txt C:\users\someone\m3\video.html')
[ "$r" = ran ] && [ "$(out a5.txt)" = "cwd=$prof|arg=C:\\users\\someone\\m3\\video.html|" ] && pass "a program by its quoted App Paths path and a file path (i0856)" || fail "quoted App Paths + file (i0856): $r; '$(out a5.txt)'"
r=$(run 'C:\Program Files\Arg Probe\argprobe.exe args C:\a2.txt x')
[ "$r" = ran ] && [ "$(out a2.txt)" = "cwd=$prof|arg=x|" ] && pass "an unquoted path with spaces, then its parameters" || fail "unquoted path: $r; '$(out a2.txt)'"
r=$(run '"C:\Program Files\Arg Probe\argprobe.exe" args C:\a3.txt "q r"')
[ "$r" = ran ] && [ "$(out a3.txt)" = "cwd=$prof|arg=q r|" ] && pass "a quoted path, a quoted parameter" || fail "quoted: $r; '$(out a3.txt)'"
r=$(run '%SystemRoot%\system32\cmd.exe /c echo env> C:\env.txt')
[ "$r" = ran ] && [ "$(out env.txt)" = "env|" ] && pass "environment strings expanded (%SystemRoot%)" || fail "env: $r; '$(out env.txt)'"
r=$(run 'cmd')
[ "$r" = ran ] && pass "a bare program still runs (cmd)" || fail "bare cmd: $r"
r=$(run 'C:\nosuch\thing.exe arg')
case "$r" in error=*) pass "a program that is not there: an error box, the Run box stays ($r)" ;; *) fail "missing program: $r" ;; esac
# i1311 (GitHub #24): where the box opens -- the bottom left of the display's work area, 20 px in
# from the left and up from the taskbar, as Windows puts it (it opened in the top left corner)
p=$(timeout -s KILL 60 "$WINE" 'C:\rundlg-probe.exe' pos 2>/dev/null | tr -d '\r')
set -- $(printf '%s\n' "$p" | sed -n 's/^box=\([-0-9]*\),\([-0-9]*\),\([-0-9]*\),\([-0-9]*\) work=\([-0-9]*\),\([-0-9]*\),\([-0-9]*\),\([-0-9]*\)$/\1 \2 \3 \4 \5 \6 \7 \8/p')
if [ $# -eq 8 ] && [ "$1" -eq $(($5 + 20)) ] && [ "$4" -eq $(($8 - 20)) ]; then
    pass "the box opens at the bottom left of the work area, 20 px in and up ($p)"
else fail "where the box opens: '$p' (want left = work left + 20, bottom = work bottom - 20)"; fi
"$WINESERVER" -k 2>/dev/null; "$WINESERVER" -w 2>/dev/null
sg_kill_prefix "$WINEPREFIX"
[ $RC = 0 ] && echo "rundlg-gate: all PASS" || echo "rundlg-gate: FAIL"
exit $RC
