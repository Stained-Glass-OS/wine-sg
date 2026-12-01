#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# AF_UNIX stream sockets as Windows 10 1803+ has them (patches/sg/8563): the provider is listed,
# socket/bind/listen/accept/connect/send/recv with a relative name and with a path whose Unix name
# is longer than sun_path, getsockname, the socket file appears and is deleted like a file,
# WSAEADDRINUSE / WSAECONNREFUSED / abstract names refused, SOCK_DGRAM refused
# (test/afunix-probe.c). The binding and connecting happen in the caller's process (ntdll), never in
# the wineserver -- a shared prefix's server runs as another user. Run it under
# /var/tmp/sgwork/netns-run.sh on a shared machine.
#   WINE=/opt/wine-sg/bin/wine test/afunix-gate.sh
# Mutants: SG_MUTANT_AFUNIX_SERVER_PATH (ntdll), SG_MUTANT_AFUNIX_NO_PROVIDER (ws2_32).
set -u
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW missing"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-afunix.XXXXXX)
trap 'WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$T/prefix"; rm -rf "$T"' EXIT INT TERM
TMPDIR=/var/tmp "$MINGW" -O1 -o "$T/probe.exe" "$HERE/afunix-probe.c" -lws2_32 || { fail "probe did not build"; exit 1; }
TMPDIR=/var/tmp i686-w64-mingw32-gcc -O1 -o "$T/probe32.exe" "$HERE/afunix-probe.c" -lws2_32 2>/dev/null || rm -f "$T/probe32.exe"
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINESERVER WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
unset DISPLAY WAYLAND_DISPLAY
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
run() {
    rm -rf "$WINEPREFIX/drive_c/work"; mkdir -p "$WINEPREFIX/drive_c/work"
    cp "$T/$1" "$WINEPREFIX/drive_c/work/"
    out=$(cd "$WINEPREFIX/drive_c/work" && timeout -s KILL 120 "$WINE" "C:\\work\\$1" 2>/dev/null | tr -d '\r')
    printf '%s\n' "$out" | sed 's/^/      /'
}
check() {
    if printf '%s\n' "$out" | grep -Eq "^$1=1( |$)"; then pass "$2"
    else fail "$2 ($(printf '%s\n' "$out" | grep "^$1=" || echo none))"; fi
}
for exe in probe.exe probe32.exe; do
    [ -f "$T/$exe" ] || continue
    echo "== $exe"; run $exe
    check provider         "$exe: WSAEnumProtocols lists the AF_UNIX stream provider"
    check socket           "$exe: socket(AF_UNIX, SOCK_STREAM, 0)"
    check dgram_refused    "$exe: SOCK_DGRAM is refused, as on Windows"
    check relative         "$exe: bind/listen/accept/connect/send/recv with a relative name; getsockname"
    check file_made        "$exe: the socket file is there"
    check long_unix_path   "$exe: a path whose Unix name is longer than sun_path"
    check in_use           "$exe: binding an existing file: WSAEADDRINUSE"
    check refused_missing  "$exe: nothing there: WSAECONNREFUSED"
    check refused_stale    "$exe: a socket file nobody listens on: WSAECONNREFUSED"
    check abstract_refused "$exe: an abstract name is refused"
    check reparse_attr     "$exe: the socket file is a reparse point (GetFileAttributes)"
    check reparse_tag      "$exe: FindFirstFile gives IO_REPARSE_TAG_AF_UNIX"
    check follow_not_handled "$exe: opened through it: ERROR_CANT_ACCESS_FILE, as on Windows"
    check open_as_itself   "$exe: opened as itself (FILE_FLAG_OPEN_REPARSE_POINT)"
    check reparse_data     "$exe: FSCTL_GET_REPARSE_POINT gives IO_REPARSE_TAG_AF_UNIX (Java reads it: no link)"
    check deleted          "$exe: the socket file is deleted with DeleteFile"
    check gone             "$exe: and is gone"
    check done             "$exe: the probe ran to the end"
done
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
