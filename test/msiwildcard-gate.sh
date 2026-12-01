#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A RemoveFile row's wildcards remove the files they match, as Windows Installer does (patches/sg/8623;
# ledger i1213): Python 3.13's MSIs remove each Lib\...\__pycache__'s "*" at uninstall (CPython's
# Tools/msi/csv_to_wxs.py), and Wine took "*" as a file name -- 180 .pyc files and their folders stayed
# under Local\Programs\Python after the uninstall. The package (test/msiwildcard.wxs, rows added with
# msibuild) installs Lib\mod.py and creates Lib\__pycache__; the gate then puts two .pyc files there
# (what Python's compileall leaves), a scratch.tmp and the person's own keep.dat in Lib, and uninstalls:
#  - __pycache__'s files ("*") and the folder go
#  - Lib\scratch.tmp ("*.tmp") goes, Lib\keep.dat (no match) stays
#   WINE=/opt/wine-sg/bin/wine test/msiwildcard-gate.sh
# Mutant: SG_MUTANT_MSI_WILDCARD_LITERAL (dlls/msi/files.c). Needs wixl and msibuild (msitools).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
for t in wixl msibuild msiinfo; do command -v "$t" >/dev/null || { echo "SKIP: $t missing (apt install wixl msitools)"; exit 77; }; done
T=$(mktemp -d /var/tmp/sg-msiwildcard.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
unset DISPLAY WAYLAND_DISPLAY
cleanup() { "$(sg_wineserver)" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "${KEEP:-}" ] || rm -rf "$T"; }
trap cleanup EXIT INT TERM
(cd "$T" && echo 'print(1)' > mod.py && wixl -o w.msi "$HERE/msiwildcard.wxs" 2>/dev/null &&
 msiinfo export w.msi RemoveFile > RemoveFile.idt &&
 printf 'RmCacheFiles\tCache\t*\tD.cache\t2\nRmTmp\tMain\t*.tmp\tD.lib\t2\n' >> RemoveFile.idt &&
 msibuild w.msi -i RemoveFile.idt) || { fail "the test package did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
C="$WINEPREFIX/drive_c"
cp "$T/w.msi" "$C/"
D="$C/Program Files (x86)/SGWildcardTest"; [ -d "$C/Program Files (x86)" ] || D="$C/Program Files/SGWildcardTest"
timeout -s KILL 300 "$WINE" msiexec /i 'C:\w.msi' /qn; rc=$?
{ [ "$rc" = 0 ] && [ -f "$D/Lib/mod.py" ] && [ -d "$D/Lib/__pycache__" ]; } && pass "the package installs (Lib\\mod.py, Lib\\__pycache__)" \
    || { fail "install: rc $rc, $(ls -R "$D" 2>&1 | head -5)"; exit 1; }
echo x > "$D/Lib/__pycache__/mod.cpython-313.pyc"; echo x > "$D/Lib/__pycache__/mod.cpython-313.opt-1.pyc"
echo x > "$D/Lib/scratch.tmp"; echo mine > "$D/Lib/keep.dat"
timeout -s KILL 300 "$WINE" msiexec /x 'C:\w.msi' /qn; rc=$?
[ "$rc" = 0 ] && pass "...and uninstalls (msiexec $rc)" || fail "uninstall rc $rc"
[ ! -e "$D/Lib/__pycache__" ] && pass "__pycache__'s .pyc files (RemoveFile \"*\") and the folder are gone" \
    || fail "__pycache__ stayed: $(ls -A "$D/Lib/__pycache__" 2>&1 | tr '\n' ' ')"
[ ! -e "$D/Lib/scratch.tmp" ] && pass "Lib\\scratch.tmp (\"*.tmp\") is gone" || fail "scratch.tmp stayed"
[ -f "$D/Lib/keep.dat" ] && pass "...and Lib\\keep.dat, which no pattern matches, stays" || fail "keep.dat was removed"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
