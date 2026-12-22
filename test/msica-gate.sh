#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A custom action that raises an exception (patches/sg/0304, dropped on Wine 12).
#
# Foxit PDF Reader's silent install never returned: a C++ exception escaped
# one of its DLL custom actions, Wine's custom action server caught only page
# faults, and the unhandled exception started the debugger, whose crash
# dialog waited for a click nobody could give. Wine 12 catches any exception
# (msi custom.c __EXCEPT_ALL) and fails the action, as Windows does: upstream's
# Windows-tested msi tests/action.c test_custom_action_exception wants
# ERROR_INSTALL_FAILURE for a type 1 action that raises and ERROR_SUCCESS for the
# same action with msidbCustomActionTypeContinue (type 65).
#
# The gate builds a package (test/msica/) with ThrowCA (type 1, condition THROW)
# and ThrowIgnoreCA (type 65, condition THROW_IGNORE), both raising 0xe06d7363,
# and MarkCA after them writing C:\ca-marker.txt. `msiexec /i /qn THROW=1` must
# return 1603 (not hang) without the marker; `msiexec /i /qn THROW_IGNORE=1` must
# return 0 with the marker written. Under xvfb, with the crash dialog allowed, as
# a user's session has it. Mutant (by hand in dlls/msi/custom.c): __EXCEPT_ALL ->
# __EXCEPT_PAGE_FAULT (Wine 10's catch) makes both runs fail.
#
#   WINE=/opt/wine-sg/bin/wine test/msica-gate.sh
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
export WINESERVER
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
for t in xvfb-run "$MINGW"; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }

T=$(mktemp -d /var/tmp/sg-msica.XXXXXX)
trap 'WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$T/prefix"; rm -rf "$T"' EXIT INT TERM
export HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" XDG_DATA_HOME="$T/home/.local/share" \
    XDG_DESKTOP_DIR="$T/home/Desktop"
mkdir -p "$HOME/Desktop"
export WINEDLLOVERRIDES="winemenubuilder.exe=d${WINEDLLOVERRIDES:+;$WINEDLLOVERRIDES}"

"$MINGW" -O2 -shared -o "$T/ca.dll" "$HERE/msica/ca.c" "$HERE/msica/ca.def" -lmsi &&
    "$MINGW" -O2 -o "$T/build.exe" "$HERE/msica/build.c" -lmsi || { echo "FAIL  probes did not build"; exit 1; }

export WINEPREFIX="$T/prefix" WINEDEBUG=-all
"$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
cp "$T/ca.dll" "$T/build.exe" "$WINEPREFIX/drive_c/"

cat > "$T/session.sh" <<EOF
#!/bin/sh
case "\$DISPLAY" in :0|:0.*) echo "refusing DISPLAY :0"; exit 1 ;; esac
cd "$WINEPREFIX/drive_c"
"$WINE" build.exe 'C:\\ca.msi' 'C:\\ca.dll' > "$T/build.out" 2>&1
timeout -s KILL 180 "$WINE" msiexec /i 'C:\\ca.msi' /qn THROW=1 > "$T/msi1.out" 2>&1
echo "\$?" > "$T/rc1"
[ -e ca-marker.txt ] && echo yes > "$T/marker1"
timeout -s KILL 180 "$WINE" msiexec /i 'C:\\ca.msi' /qn THROW_IGNORE=1 > "$T/msi2.out" 2>&1
echo "\$?" > "$T/rc2"
EOF
chmod +x "$T/session.sh"
timeout -s KILL 400 xvfb-run -a -s '-screen 0 1024x768x24' "$T/session.sh" >/dev/null 2>&1

grep -q built "$T/build.out" 2>/dev/null && pass "the package builds" || fail "package: $(cat "$T/build.out" 2>/dev/null)"
rc=$(cat "$T/rc1" 2>/dev/null)
# ERROR_INSTALL_FAILURE 1603 = 0x643 reaches the shell as its low byte, 67
[ "$rc" = 67 ] && pass "type 1: msiexec /qn returns 1603 (exit status 67) for a custom action that raised an exception" ||
    fail "type 1: msiexec rc=${rc:-none}, want 1603 (exit status 67; 137: killed after 180 s -- the install hung)"
[ -e "$T/marker1" ] && fail "type 1: the install went on past the failed custom action" ||
    pass "type 1: the install stopped at the failed custom action"
rc=$(cat "$T/rc2" 2>/dev/null)
[ "$rc" = 0 ] && pass "type 65: msiexec /qn finishes (rc 0) past a custom action that raised an exception" ||
    fail "type 65: msiexec rc=${rc:-none}, want 0 (137: killed after 180 s -- the install hung)"
[ "$(cat "$WINEPREFIX/drive_c/ca-marker.txt" 2>/dev/null)" = marked ] &&
    pass "type 65: the custom action after it ran" || fail "type 65: the custom action after the exception never ran"

[ $RC = 0 ] && echo "msica-gate: all passed" || echo "msica-gate: FAILURES"
exit $RC
