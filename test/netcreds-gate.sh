#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A computer that lists its shares to no guest is asked as a user (patches/sg/8332). A Windows
# 10/11 PC refuses anonymous callers, so \\PC in File Explorer was an empty folder with nothing
# said; Windows asks with the user's connection, the credentials saved for the computer, or
# "Enter network credentials". sg-netbrowse says a list was refused with exit 5 (sg-session
# 0.1.0-326) and lists as the user named in a credentials file. Here a stand-in (SG_NETBROWSE)
# refuses unless the file names winuser with the right password; test/netcreds-probe.c lists
# \\SERVER1 with no saved credential (nothing listed, no window to ask in) and after saving one
# (its share listed, the credentials file gone afterwards).
#   WINE=/opt/wine-sg/bin/wine test/netcreds-gate.sh
# Mutant: SG_MUTANT_NET_LIST_ANONYMOUS_ONLY (dlls/shell32/shfldr_netplaces.c).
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
T=$(mktemp -d /var/tmp/sg-netcreds.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
unset DISPLAY WAYLAND_DISPLAY
cleanup() { "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; rm -rf "$T"; }
trap cleanup EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -municode -o "$T/netcreds-probe.exe" "$HERE/netcreds-probe.c" -lshell32 -lole32 -lshlwapi -luuid -ladvapi32 \
    || { fail "probe did not build"; exit 1; }
cat > "$T/netbrowse" <<EOS
#!/bin/sh
: > "\$2"
case "\$1" in
computers) ;;
shares|shares2)
    [ "\$3" = SERVER1 ] || exit 0
    if [ -n "\${4:-}" ]; then
        echo "\$4" >> "$T/authfiles"
        cp "\$4" "$T/last-authfile" 2>/dev/null
        if grep -qx 'username=winuser' "\$4" && grep -qx 'password=Win pass|1!' "\$4" && grep -qx 'domain=SERVER1' "\$4"; then
            printf 'Shared\tShared folder\n' > "\$2"; exit 0
        fi
    fi
    exit 5 ;;
esac
EOS
chmod 755 "$T/netbrowse"
export SG_NETBROWSE="$T/netbrowse"
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
none=$(timeout -s KILL 120 "$WINE" "$T/netcreds-probe.exe" none 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$none" | sed 's/^/      none: /'
printf '%s\n' "$none" | grep -qx 'count 0' && pass "no saved credential, no window to ask in: nothing listed (and no prompt)" \
    || fail "with nothing saved: $(printf '%s' "$none" | tr '\n' ' ')"
saved=$(timeout -s KILL 120 "$WINE" "$T/netcreds-probe.exe" saved 2>/dev/null </dev/null | tr -d '\r')
printf '%s\n' "$saved" | sed 's/^/      saved: /'
printf '%s\n' "$saved" | grep -qx 'share \\\\SERVER1\\Shared' && printf '%s\n' "$saved" | grep -qx 'count 1' \
    && pass "the credential saved for the computer lists its shares" \
    || fail "with a saved credential: $(printf '%s' "$saved" | tr '\n' ' ')"
if [ -s "$T/authfiles" ]; then
    left=0
    while read -r f; do [ -e "$f" ] && left=1; done < "$T/authfiles"
    [ $left = 0 ] && pass "the credentials file is gone once the list is made" || fail "a credentials file was left behind"
    grep -qx 'domain=SERVER1' "$T/last-authfile" && pass "the account's domain goes with it (SERVER1\\winuser: domain=SERVER1)" \
        || fail "the credentials file: $(sed 's/^password=.*/password=.../' "$T/last-authfile" | tr '\n' ' ')"
else
    fail "sg-netbrowse was never given a credentials file"
fi
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
