#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# comp, replace, label, waitfor, query, print and w32tm, as Windows ships them (patches/sg/8161).
#
# Batch files call them and Wine had none (console1 2026-11-28's list of missing console programs):
#   comp     two files (or sets) byte by byte: "Files compare OK", "Compare error at OFFSET x"
#            with the bytes in hex (/D decimal, /A characters, /L line numbers), different sizes;
#   replace  files of the same name in a folder ("1 file(s) replaced"), /A adds the missing ones,
#            /U only older ones, /S subfolders, a read-only one only with /R (else exit 5);
#   label    sets a drive's label (an administrator's, as on Windows), or shows it and asks;
#   waitfor  one waits for a signal another sends (a mailslot per signal), /T times out (exit 1);
#   query    user / session / process for this one machine, ">" on the caller's session;
#   print    text files to the default printer (PRN) through the spooler -- a private cupsd here,
#            the job caught on Wine's side, its text read back with Ghostscript;
#   w32tm    /query /source, /status, /peers, /configuration from timesyncd's files (a stand-in
#            root, SG_W32TM_ROOT), and /tz.
# Mutants: SG_MUTANT_COMP_DECIMAL_OFFSET, SG_MUTANT_REPLACE_ADDS, SG_MUTANT_LABEL_CACHED (dlls/mountmgr.sys),
# SG_MUTANT_WAITFOR_NO_TIMEOUT, SG_MUTANT_QUERY_NO_MARKER, SG_MUTANT_PRINT_PRN_NOT_DEFAULT,
# SG_MUTANT_W32TM_FALLBACK_FIRST (programs/<name>). ONLY=name runs one program's part.
#   WINE=/opt/wine-sg/bin/wine test/contools-gate.sh
set -u
WINE="${WINE:-/opt/wine-sg/bin/wine}"
RC=0; CP=""
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-contools.XXXXXX); chmod 755 "$T"
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
# no printer of the machine's: a cupsd of the gate's own, or none at all
export CUPS_SERVER="$T/nocups.sock"
cleanup() {
    [ -n "$CP" ] && kill "$CP" 2>/dev/null
    "$(sg_wineserver)" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; [ -n "${KEEP:-}" ] || rm -rf "$T"
}
trap cleanup EXIT INT TERM
part() { [ -z "${ONLY:-}" ] || [ "$ONLY" = "$1" ]; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
w() { timeout 60 "$WINE" "$@" 2>/dev/null | tr -d '\r'; }
D="$WINEPREFIX/drive_c/gate"
mkdir -p "$D"

if part comp; then
    printf 'abcdefghijklmnopqrstuvwxyz0\n' > "$D/a.txt"; printf 'abcdefghijklmnopqrstuvwxyz9\n' > "$D/b.txt"; printf 'abcdefghijklmnopqrstuvwxyz0\n' > "$D/same.txt"; printf 'abc\n' > "$D/short.txt"
    printf 'one\ntwo\nthree\n' > "$D/l1.txt"; printf 'one\ntwo\nthrEe\n' > "$D/l2.txt"
    mkdir -p "$D/set1" "$D/set2"; printf 'x' > "$D/set1/p.dat"; printf 'x' > "$D/set2/p.dat"; printf 'y' > "$D/set1/q.dat"; printf 'z' > "$D/set2/q.dat"
    o=$(cd "$D" && w comp a.txt same.txt /M)
    printf '%s\n' "$o" | grep -qx 'Files compare OK' && printf '%s\n' "$o" | grep -qx 'Comparing a.txt and same.txt...' \
        && pass "comp: equal files, \"Files compare OK\"" || fail "comp equal: $o"
    o=$(cd "$D" && w comp a.txt b.txt /M)
    printf '%s\n' "$o" | tr '\n' '|' | grep -qF 'Compare error at OFFSET 1A|file1 = 30|file2 = 39|' \
        && pass "comp: a difference at its offset, the bytes in hex" || fail "comp differ: $o"
    o=$(cd "$D" && w comp a.txt b.txt /M /A /D)
    printf '%s\n' "$o" | tr '\n' '|' | grep -qF 'Compare error at OFFSET 26|file1 = 0|file2 = 9|' \
        && pass "comp /A /D: characters, decimal offset" || fail "comp /A /D: $o"
    o=$(cd "$D" && w comp l1.txt l2.txt /M /L /C)
    printf '%s\n' "$o" | grep -qx 'Files compare OK' && pass "comp /C: case ignored" || fail "comp /C: $o"
    o=$(cd "$D" && w comp l1.txt l2.txt /M /L)
    printf '%s\n' "$o" | grep -qx 'Compare error at LINE 3' && pass "comp /L: the line number" || fail "comp /L: $o"
    o=$(cd "$D" && w comp a.txt short.txt /M)
    printf '%s\n' "$o" | grep -qx 'Files are different sizes.' && pass "comp: files of different sizes are not compared" || fail "comp sizes: $o"
    o=$(cd "$D" && w comp 'set1\*.dat' set2 /M)
    printf '%s\n' "$o" | grep -q 'Comparing set1\\p.dat and set2\\p.dat' && printf '%s\n' "$o" | grep -qx 'file2 = 7A' \
        && pass "comp: a wildcard against a folder, each by its name" || fail "comp wildcard: $o"
    o=$(cd "$D" && printf 'n\n' | w comp a.txt same.txt)
    printf '%s\n' "$o" | grep -q 'Compare more files (Y/N) ?' && pass "comp: asks to compare more files without /M" || fail "comp prompt: $o"
fi

if part replace; then
    mkdir -p "$D/src" "$D/dst/sub"
    printf 'new' > "$D/src/a.txt"; printf 'new' > "$D/src/b.txt"; printf 'new' > "$D/src/ro.txt"
    printf 'old' > "$D/dst/a.txt"; printf 'old' > "$D/dst/sub/a.txt"; printf 'old' > "$D/dst/ro.txt"
    w attrib +r 'C:\gate\dst\ro.txt' >/dev/null
    o=$(w replace 'C:\gate\src\a.txt' 'C:\gate\dst')
    [ "$(cat "$D/dst/a.txt")" = new ] && [ ! -e "$D/dst/b.txt" ] && printf '%s\n' "$o" | grep -qx 'Replacing C:\\gate\\dst\\a.txt' \
        && printf '%s\n' "$o" | grep -qx '1 file(s) replaced' && [ "$(cat "$D/dst/sub/a.txt")" = old ] \
        && pass "replace: the file of the same name, \"1 file(s) replaced\", nothing added" || fail "replace: $o"
    o=$(w replace 'C:\gate\src\*.txt' 'C:\gate\dst' /S)
    [ "$(cat "$D/dst/sub/a.txt")" = new ] && [ ! -e "$D/dst/b.txt" ] && pass "replace /S: in the subfolders too" || fail "replace /S: $o"
    timeout 60 "$WINE" replace 'C:\gate\src\ro.txt' 'C:\gate\dst' >/dev/null 2>&1; rc=$?
    [ "$(cat "$D/dst/ro.txt")" = old ] && [ "$rc" = 5 ] && pass "replace: a read-only file only with /R (else access denied, 5)" \
        || fail "replace read-only: rc $rc, $(cat "$D/dst/ro.txt")"
    w replace 'C:\gate\src\ro.txt' 'C:\gate\dst' /R >/dev/null
    [ "$(cat "$D/dst/ro.txt")" = new ] && pass "replace /R: replaced" || fail "replace /R"
    o=$(w replace 'C:\gate\src\*.txt' 'C:\gate\dst' /A)
    [ "$(cat "$D/dst/b.txt" 2>/dev/null)" = new ] && printf '%s\n' "$o" | grep -qx '1 file(s) added' \
        && pass "replace /A: adds the one the folder lacks" || fail "replace /A: $o"
    printf 'newer' > "$D/dst/a.txt"; touch -d '2030-01-01' "$D/dst/a.txt"
    o=$(w replace 'C:\gate\src\a.txt' 'C:\gate\dst' /U)
    [ "$(cat "$D/dst/a.txt")" = newer ] && printf '%s\n' "$o" | grep -qx 'No files replaced' \
        && pass "replace /U: a newer file stays" || fail "replace /U: $o"
    timeout 60 "$WINE" replace 'C:\gate\src\none.txt' 'C:\gate\dst' >/dev/null 2>&1; rc=$?
    [ "$rc" = 2 ] && pass "replace: no source file, exit 2" || fail "replace no source: rc $rc"
fi

if part label; then
    mkdir -p "$T/ddrive"; ln -s "$T/ddrive" "$WINEPREFIX/dosdevices/d:"
    # the mount manager learns its drives when it starts: a new prefix session for the new D:
    "$(sg_wineserver)" -k 2>/dev/null; "$(sg_wineserver)" -w 2>/dev/null
    # a standard user: the gate's own prefix runs programs with Administrators enabled, so label runs
    # with that group deny-only (contools-std-probe.c: CreateRestrictedToken + CreateProcessAsUser)
    x86_64-w64-mingw32-gcc -O1 -municode -o "$T/std.exe" "$(dirname "$0")/contools-std-probe.c" -ladvapi32 ||
        fail "contools-std-probe did not build"
    timeout 60 "$WINE" "$T/std.exe" label D: GATEDISK > "$T/label.out" 2>/dev/null; rc=$?
    [ "$rc" = 1 ] && [ "$(tr -d '\r' < "$T/label.out")" = "Access is denied." ] && [ ! -e "$T/ddrive/.windows-label" ] \
        && pass "label: a fixed disk's label needs an administrator (\"Access is denied.\", 1), as on Windows" \
        || fail "label as a standard user: rc $rc, $(cat "$T/label.out")"
    o=$(printf '\n' | w label D:)
    printf '%s\n' "$o" | grep -qx 'Volume in drive D: has no label' && printf '%s\n' "$o" | grep -q '^Volume Serial Number is [0-9A-F]\{4\}-[0-9A-F]\{4\}$' \
        && printf '%s\n' "$o" | grep -q 'Volume label (32 characters, ENTER for none)?' \
        && pass "label: shows the drive's label and serial number and asks for one" || fail "label show: $o"
    # set the way the volume keeps it, after the mount manager has read the drive once
    printf 'GATEDISK\n' > "$T/ddrive/.windows-label"
    o=$(printf '\n' | w label D:)
    printf '%s\n' "$o" | grep -qx 'Volume in drive D: is GATEDISK' && pass "label: a label just set shows at once (mountmgr reads it again)" \
        || fail "label after setting: $o"
    o=$(printf '\nn\n' | w label D:)
    printf '%s\n' "$o" | grep -q 'Delete current volume label (Y/N)?' && [ -e "$T/ddrive/.windows-label" ] \
        && pass "label: ENTER asks whether to delete it; N keeps it" || fail "label delete prompt: $o"
fi

if part waitfor; then
    ( w waitfor /t 30 SgGateSig > "$T/waiter.out" ) &
    WP=$!
    i=0; while [ $i -lt 20 ]; do python3 -c 'import time; time.sleep(0.5)'; i=$((i + 1)); w waitfor /t 1 SgGateSig 2>/dev/null | grep -q 'already being waited' && break; done
    o=$(w waitfor /si SgGateSig)
    wait $WP
    [ "$o" = "SUCCESS: Signal sent." ] && [ "$(cat "$T/waiter.out")" = "SUCCESS: Signal received." ] \
        && pass "waitfor: one waits, another sends: received" || fail "waitfor: sent '$o', waiter '$(cat "$T/waiter.out")'"
    [ $i -lt 20 ] && pass "waitfor: a second waiter for the same signal is refused" || fail "waitfor: no refusal for a second waiter"
    t0=$(date +%s); timeout 20 "$WINE" waitfor /t 2 SgGateNone > "$T/wt.out" 2>/dev/null; rc=$?; t1=$(date +%s)
    o=$(tr -d '\r' < "$T/wt.out")
    [ "$o" = "ERROR: Timed out waiting for 'SgGateNone'." ] && [ "$rc" = 1 ] && [ $((t1 - t0)) -lt 15 ] \
        && pass "waitfor /T: times out, exit 1" || fail "waitfor /T: '$o' rc $rc in $((t1 - t0)) s"
    o=$(w waitfor /si 'bad name')
    case "$o" in ERROR:*) pass "waitfor: a name with a blank is refused" ;; *) fail "waitfor bad name: $o" ;; esac
fi

if part query; then
    me=$(w cmd /c 'echo %USERNAME%')
    o=$(w query user)
    printf '%s\n' "$o" | head -1 | grep -q '^ USERNAME *SESSIONNAME *ID *STATE *IDLE TIME *LOGON TIME$' \
        && printf '%s\n' "$o" | grep -qi "^>$me  *console  *[0-9]*  *Active" \
        && pass "query user: the signed-in user on the console, marked as the caller's" || fail "query user ($me): $o"
    o=$(w query session)
    printf '%s\n' "$o" | grep -q '^ services  *0  *Disc' && printf '%s\n' "$o" | grep -qi "^>console  *$me  *[0-9]*  *Active" \
        && pass "query session: services (0, Disc) and the console" || fail "query session: $o"
    o=$(w query process)
    printf '%s\n' "$o" | grep -qi '  query.exe$' && pass "query process: the user's processes (query.exe among them)" || fail "query process: $o"
    timeout 60 "$WINE" query user nobodyhere >/dev/null 2>&1; rc=$?
    [ "$rc" = 1 ] && [ "$(w query user nobodyhere)" = "No User exists for nobodyhere" ] && pass "query user NAME: none, exit 1" || fail "query nobody: rc $rc"
    o=$(w query user /server:elsewhere)
    case "$o" in *"RPC server is unavailable"*) pass "query /server:another: unreachable, as Windows says" ;; *) fail "query server: $o" ;; esac
fi

if part print; then
    printf 'SG gate line one\r\n\tTabbed line\r\n' > "$D/doc.txt"
    o=$(w print /D:PRN 'C:\gate\doc.txt')
    [ "$o" = "Unable to initialize device PRN" ] && pass "print: no printer, \"Unable to initialize device PRN\"" || fail "print without printer: $o"
    if [ -x /usr/sbin/cupsd ] && [ -x /usr/sbin/lpadmin ] && command -v gs >/dev/null; then
        mkdir -p "$T/cups/spool" "$T/cups/cache" "$T/cups/state" "$T/cups/logs" "$T/cups/tmp"
        printf 'Listen %s/cups/cups.sock\nLogLevel warn\nDefaultAuthType None\nWebInterface No\n<Location />\n  Order allow,deny\n  Allow all\n</Location>\n<Location /admin>\n  Order allow,deny\n  Allow all\n</Location>\n' "$T" > "$T/cups/cupsd.conf"
        printf 'ServerRoot %s/cups\nCacheDir %s/cups/cache\nStateDir %s/cups/state\nRequestRoot %s/cups/spool\nTempDir %s/cups/tmp\nServerBin /usr/lib/cups\nDataDir /usr/share/cups\nAccessLog %s/cups/logs/access_log\nErrorLog %s/cups/logs/error_log\nPageLog %s/cups/logs/page_log\nFileDevice Yes\nSandboxing relaxed\n' \
            "$T" "$T" "$T" "$T" "$T" "$T" "$T" "$T" > "$T/cups/cups-files.conf"
        /usr/sbin/cupsd -f -c "$T/cups/cupsd.conf" -s "$T/cups/cups-files.conf" >/dev/null 2>&1 & CP=$!
        export CUPS_SERVER="$T/cups/cups.sock"
        i=0; while [ ! -S "$CUPS_SERVER" ] && [ $i -lt 20 ]; do python3 -c 'import time; time.sleep(0.3)'; i=$((i + 1)); done
        if /usr/sbin/lpadmin -p sgcontools -E -v file:///dev/null && /usr/sbin/lpadmin -d sgcontools; then
            "$(sg_wineserver)" -k 2>/dev/null; "$(sg_wineserver)" -w 2>/dev/null
            w reg add 'HKCU\Software\Wine\Printing\Spooler' /v CUPS:sgcontools /d "$T/out.ps" /f >/dev/null
            o=$(printf '\n' | w print 'C:\gate\doc.txt')
            gs -q -dSAFER -dNOPAUSE -dBATCH -sDEVICE=txtwrite -sOutputFile="$T/out.txt" "$T/out.ps" >/dev/null 2>&1
            printf '%s\n' "$o" | grep -q 'C:\\gate\\doc.txt is currently being printed$' && grep -q 'SG gate line one' "$T/out.txt" 2>/dev/null \
                && grep -q '^ *Tabbed line' "$T/out.txt" && pass "print: PRN is the default printer; the text is on the page" \
                || fail "print: '$o', page: $(tr '\n' '|' < "$T/out.txt" 2>/dev/null)"
            printf '%s\n' "$o" | grep -q 'Name of list device \[PRN\]:' && pass "print: without /D it asks for the device" || fail "print prompt: $o"
        else fail "print: no test printer"; fi
    else echo "      (print: no cupsd/gs here, only the no-printer case)"; fi
fi

if part w32tm; then
    R="$T/root"; mkdir -p "$R/etc/systemd/timesyncd.conf.d" "$R/run/systemd/timesync" "$R/var/lib/systemd/timesync"
    printf '[Time]\nNTP=ntp1.gate.example ntp2.gate.example\nFallbackNTP=fallback.gate.example\n' > "$R/etc/systemd/timesyncd.conf"
    touch -d '2026-11-28 10:20:30' "$R/run/systemd/timesync/synchronized" "$R/var/lib/systemd/timesync/clock"
    export SG_W32TM_ROOT="$R"
    [ "$(w w32tm /query /source)" = "ntp1.gate.example" ] && pass "w32tm /query /source: the first NTP server configured" \
        || fail "w32tm source: $(w w32tm /query /source)"
    o=$(w w32tm /query /status)
    printf '%s\n' "$o" | grep -qx 'Leap Indicator: 0(no warning)' && printf '%s\n' "$o" | grep -qx 'Source: ntp1.gate.example' \
        && printf '%s\n' "$o" | grep -q '^Last Successful Sync Time: .*2026.*' \
        && pass "w32tm /query /status: synchronized, when, from where" || fail "w32tm status: $o"
    o=$(w w32tm /query /peers)
    printf '%s\n' "$o" | grep -qx '#Peers: 2' && printf '%s\n' "$o" | grep -qx 'Peer: ntp2.gate.example' && pass "w32tm /query /peers: both servers" \
        || fail "w32tm peers: $o"
    printf '[Time]\nNTP=dropin.gate.example\n' > "$R/etc/systemd/timesyncd.conf.d/50-gate.conf"
    [ "$(w w32tm /query /source)" = "dropin.gate.example" ] && pass "w32tm: a drop-in's NTP= wins" || fail "w32tm drop-in: $(w w32tm /query /source)"
    rm -f "$R/run/systemd/timesync/synchronized"
    [ "$(w w32tm /query /source)" = "Local CMOS Clock" ] && w w32tm /query /status | grep -qx 'Leap Indicator: 3(not synchronized)' \
        && pass "w32tm: not synchronized since boot, \"Local CMOS Clock\"" || fail "w32tm unsynced: $(w w32tm /query /source)"
    w w32tm /tz | head -1 | grep -q '^Time zone: Current:TIME_ZONE_ID_[A-Z]* Bias: -\{0,1\}[0-9]*min (UTC=LocalTime+Bias)$' \
        && pass "w32tm /tz" || fail "w32tm /tz: $(w w32tm /tz)"
    timeout 60 "$WINE" w32tm /resync >/dev/null 2>&1; rc=$?
    [ "$rc" = 87 ] && pass "w32tm /resync: not a query, the parameter is incorrect (nothing changes the clock)" || fail "w32tm /resync: rc $rc"
    unset SG_W32TM_ROOT
fi
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
