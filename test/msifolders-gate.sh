#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# An uninstalled MSI leaves no empty folders (patches/sg/8555): a folder of the CreateFolder table is kept
# only while a component that creates it stays (MariaDB's bin, lib\plugin and share belong to components
# installed only with SERVICENAME: they stayed, empty, and the next install refused "Installation directory
# exists and is not empty", 1603), and the RemoveFile table's folders go after the files in them (its
# RemoveINSTALLDIR came first, found the folder full and left it).
#   WINE=/opt/wine-sg/bin/wine test/msifolders-gate.sh
# Mutant: SG_MUTANT_MSI_FOLDERS_LEFT (dlls/msi/files.c). Needs wixl and msibuild (msitools).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
for t in wixl msibuild msiinfo; do command -v "$t" >/dev/null || { echo "SKIP: $t missing (apt install wixl msitools)"; exit 77; }; done
T=$(mktemp -d /var/tmp/sg-msifolders.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
unset DISPLAY WAYLAND_DISPLAY
cleanup() { "$(sg_wineserver)" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "${KEEP:-}" ] || rm -rf "$T"; }
trap cleanup EXIT INT TERM
(cd "$T" && echo hi > a.txt && wixl -o f.msi "$HERE/msifolders.wxs" 2>/dev/null &&
 msiinfo export f.msi RemoveFile | sed 's/^RmInstall\tMain\t\t[^\t]*\t2/RmInstall\tMain\t\tINSTALLDIR\t2/' > RemoveFile.idt &&
 msibuild f.msi -i RemoveFile.idt) || { fail "the test package did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
C="$WINEPREFIX/drive_c"
cp "$T/f.msi" "$C/"
D="$C/Program Files (x86)/SGFoldersTest"; [ -d "$C/Program Files (x86)" ] || D="$C/Program Files/SGFoldersTest"
timeout -s KILL 300 "$WINE" msiexec /i 'C:\f.msi' /qn; rc=$?
{ [ "$rc" = 0 ] && [ -f "$D/bin/a.txt" ]; } && pass "the package installs (bin\\a.txt)" || { fail "install: rc $rc, $(ls -R "$D" 2>&1 | head -5)"; exit 1; }
timeout -s KILL 300 "$WINE" msiexec /x 'C:\f.msi' /qn; rc=$?
[ "$rc" = 0 ] && pass "...and uninstalls (msiexec $rc)" || fail "uninstall rc $rc"
[ ! -e "$D/bin" ] && pass "its emptied bin\\ goes, though a disabled component would have created it (CreateFolder)" \
    || fail "bin\\ stayed: $(ls -la "$D" 2>&1 | tr '\n' ' ')"
[ ! -e "$D" ] && pass "and the install folder its RemoveFile row names goes after the files in it" \
    || fail "the install folder stayed: $(ls -R "$D" 2>&1 | tr '\n' ' ')"
timeout -s KILL 300 "$WINE" msiexec /i 'C:\f.msi' /qn; rc=$?
{ [ "$rc" = 0 ] && [ -f "$D/bin/a.txt" ]; } && pass "it installs again" || fail "reinstall rc $rc"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
