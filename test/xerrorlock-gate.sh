#!/bin/sh
# (no scratch-home: no Wine runs here)
# winex11 on the X connection all threads share (8971): one thread's expected X errors are all seen by it, also when another
# thread takes them off the connection; an error that comes late ends nothing; and threads never wait for each other for good.
# The code under test is winex11's own, cut out of the patched tree and built into test/xerrorlock-harness.c; the X server is Xvfb.
#   test/xerrorlock-gate.sh      (SG_SERIES_TREE=<patched Wine tree>, else made by tools/lint-tree.sh)
# Mutants (built here): SG_MUTANT_LOCK_SHARED_CONNECTION (frozen), SG_MUTANT_HANDLER_NOT_AWAITED (errors missed).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
for t in xvfb-run cc; do command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }; done
TREE=${SG_SERIES_TREE:-$("$HERE/tools/lint-tree.sh")} || { echo "SKIP: no series tree"; exit 77; }
T=$(mktemp -d /var/tmp/sg-xerrorlock.XXXXXX); trap 'rm -rf "$T"' EXIT INT TERM
S=$TREE/dlls/winex11.drv/x11drv_main.c
{ sed -n '/^static x11drv_error_callback err_callback;/,/^static unsigned int expected_pos;/p' "$S"
  for f in 'void X11DRV_expect_error' 'int X11DRV_check_error' 'static BOOL is_late_expected_error' 'static int error_handler'; do sed -n "/^$f(/,/^}/p" "$S"; done; } > "$T/xerrorlock-cut.c"
grep -q '^static int error_handler' "$T/xerrorlock-cut.c" || { fail "x11drv_main.c no longer has these functions"; exit 1; }
b() { cc -O2 -w -I"$T" $2 -o "$T/$1" "$HERE/test/xerrorlock-harness.c" -lX11 -lpthread 2>"$T/cc.log" || { echo "SKIP: the harness did not build (libx11-dev?): $(head -1 "$T/cc.log")"; exit 77; }; }
r() { timeout -s KILL "$2" xvfb-run -a -s "-screen 0 640x480x24" "$T/$1" "$3" 2>&1 | tail -1; }
b h ""; b lock -DSG_MUTANT_LOCK_SHARED_CONNECTION; b nowait -DSG_MUTANT_HANDLER_NOT_AWAITED
for k in 1 2 3; do o=$(r h 60 20000)
case "$o" in "alive seen=20000 missed=0 "*) pass "20000 expected errors, all seen, among five other threads ($o)" ;; *) fail "round $k: ${o:-frozen, or ended}" ;; esac; done
o=$(r lock 20 20000); case "$o" in "alive seen=20000 missed=0 "*) fail "MUTANT LOCK_SHARED_CONNECTION not caught ($o)" ;; *) pass "MUTANT LOCK_SHARED_CONNECTION caught (${o:-frozen})" ;; esac
o=$(r nowait 60 60000); case "$o" in "alive "*" missed=0 "*) fail "MUTANT HANDLER_NOT_AWAITED not caught ($o)" ;; *) pass "MUTANT HANDLER_NOT_AWAITED caught (${o:-ended})" ;; esac
echo
[ "$RC" -eq 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
