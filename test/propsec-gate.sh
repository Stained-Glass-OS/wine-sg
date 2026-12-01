#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A file's and a folder's Security page (patches/sg/9034, shellfix3's walk): Properties had only
# the General page (and a folder's Sharing). As Windows (rshx32 over aclui): a Security page after
# them listing the groups and users of the object's ACL -- shown, not changed (SI_READONLY).
#   WINE=/opt/wine-sg/bin/wine test/propsec-gate.sh
# The General page's big icon was blank: destroyed right after it was set (9035).
# Mutants: shell32 built with -DSG_MUTANT_NO_SECURITY_PAGE, -DSG_MUTANT_PROPS_ICON_DESTROYED.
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
T=$(mktemp -d /var/tmp/sg-propsec.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;winedbg.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT INT TERM
"$MINGW" -O2 -municode -o "$T/propsec-probe.exe" "$HERE/propsec-probe.c" -lshell32 -lole32 -lcomctl32 -luser32 -lgdi32 || { fail "probe did not build"; exit 1; }
sg_gate_display || exit $?
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
sg_prefix_safe "$WINEPREFIX" || exit 1
C="$WINEPREFIX/drive_c"
cp "$T/propsec-probe.exe" "$C/"; echo hello > "$C/sec.txt"; mkdir -p "$C/secdir"
probe() { timeout -s KILL 90 "$WINE" 'C:\propsec-probe.exe' "$1" 2>/dev/null | tr -d '\r'; }
list() { printf '%s\n' "$1" | sed -n "s/^$2=//p" | tr '\n' '|'; }
me=$(id -un)
o=$(probe 'C:\sec.txt')
[ "$(list "$o" tab)" = "General|Security|" ] && pass "a file's Properties: General, then Security" || fail "file tabs: '$(list "$o" tab)'"
case "|$(list "$o" user)" in *"|$me|"*"Everyone|"*|*"|Everyone|"*"$me|"*) pass "its Security page lists the file's owner ($me) and Everyone: $(list "$o" user)" ;;
    *) fail "file users: '$(list "$o" user)'" ;; esac
[ "$(list "$o" icon)" = "1|" ] && pass "the General page shows the file's icon (9035: it was destroyed after being set)" || fail "General icon: '$(list "$o" icon)'"
o=$(probe 'C:\secdir')
case "$(list "$o" tab)" in "General|Sharing|Security|") pass "a folder's Properties: General, Sharing, Security" ;; *) fail "folder tabs: '$(list "$o" tab)'" ;; esac
[ -n "$(list "$o" user)" ] && pass "...its Security page lists who has rights: $(list "$o" user)" || fail "folder users empty"
"$WINESERVER" -k 2>/dev/null; "$WINESERVER" -w 2>/dev/null
sg_kill_prefix "$WINEPREFIX"
[ $RC = 0 ] && echo "propsec-gate: all PASS" || echo "propsec-gate: FAIL"
exit $RC
