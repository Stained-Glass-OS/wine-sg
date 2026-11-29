#!/bin/bash
. "$(dirname "$0")/scratch-home.sh"
# Gate for wine-sg 8562: cscript and wscript run a script without writing the machine's classes.
# They loaded their type library with LoadTypeLib, which registers it again (HKCR\TypeLib,
# HKCR\Interface) at every start and fails when that cannot be written -- as for every standard
# user, whose token may not write HKLM\Software\Classes: "Script initialization failed", and the
# Qt Installer Framework's self-delete script (MSYS2's uninstaller) never ran and left
# uninstall.exe behind. Here: the registration is taken away; a script still runs under cscript
# and wscript, and neither writes it back (which a standard user could not do).
#   WINE=... test/wscriptreg-gate.sh
# Mutant: SG_MUTANT_WSCRIPT_REGISTER_TYPELIB (programs/wscript).
set -u
WINE=${WINE:-/opt/wine-sg/bin/wine}
WINESERVER=${WINESERVER:-$(dirname "$WINE")/wineserver}
[ -x "$WINESERVER" ] || WINESERVER=$(dirname "$WINE")/server/wineserver
W=$(mktemp -d /var/tmp/sg-wscriptreg.XXXXXX)
fails=0
pass() { printf 'PASS %s\n' "$*"; }
fail() { printf 'FAIL %s\n' "$*"; fails=$((fails + 1)); }
cleanup() { set +e; WINEPREFIX=$W/prefix "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$W/prefix"; rm -rf "$W"; }
trap cleanup EXIT
export WINEPREFIX=$W/prefix WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
unset DISPLAY WAYLAND_DISPLAY
"$WINE" wineboot -i >/dev/null 2>&1
mkdir -p "$W/prefix/drive_c/work"
printf 'WScript.Echo "script ran " & WScript.Arguments.Count\r\n' > "$W/prefix/drive_c/work/t.vbs"
printf 'Set fso = WScript.CreateObject("Scripting.FileSystemObject")\r\nfso.CreateTextFile("C:\\work\\w.txt").WriteLine "wscript ran"\r\n' > "$W/prefix/drive_c/work/w.vbs"
TL='HKLM\Software\Classes\TypeLib\{60254CA0-953B-11CF-8C96-00AA00B8708C}'
IH='HKLM\Software\Classes\Interface\{91AFBD1B-5FEB-43F5-B028-E2CA960617EC}'
"$WINE" reg delete "$TL" /f >/dev/null 2>&1; "$WINE" reg delete "$IH" /f >/dev/null 2>&1
"$WINE" reg query "$TL" >/dev/null 2>&1 && fail "the registration could not be taken away" || pass "the registration is taken away"
o=$(cd "$W/prefix/drive_c/work" && timeout 60 "$WINE" cscript //Nologo 'C:\work\t.vbs' a b 2>&1 | tr -d '\r')
grep -q 'script ran 2' <<<"$o" && pass "cscript runs a script, with its arguments" || fail "cscript: $o"
(cd "$W/prefix/drive_c/work" && timeout 60 "$WINE" wscript 'C:\work\w.vbs' >/dev/null 2>&1)
grep -q 'wscript ran' "$W/prefix/drive_c/work/w.txt" 2>/dev/null && pass "wscript runs a script" || fail "wscript: no w.txt"
"$WINE" reg query "$TL" >/dev/null 2>&1 && fail "cscript/wscript wrote the type library registration (a standard user cannot)" \
    || pass "the machine's classes were not written"
"$WINE" reg query "$IH" >/dev/null 2>&1 && fail "cscript/wscript wrote the IHost interface registration" || pass "nor the interface keys"
echo "wscriptreg-gate: $fails failure(s)"
[ "$fails" = 0 ]
