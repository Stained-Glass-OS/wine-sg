#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# A file opened through a symbolic link: its final path (GetFinalPathNameByHandle) and name are those of what the link
# leads to (8979, ledger i1859), as on Windows and Wine 10; Wine 12 gave the name it was opened by: Settings knew no
# time zone (/etc/localtime). A link opened as itself, and a path without links, keep theirs.
#   WINE=/opt/wine-sg/bin/wine test/linkname-gate.sh      Mutant: SG_MUTANT_NAME_AS_OPENED (ntdll/unix/file.c)
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: no mingw"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-linkname.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER DISPLAY=
trap '"$WINESERVER" -k 2>/dev/null; rm -rf "$T"' EXIT INT TERM
RC=0
mkdir -p "$WINEPREFIX"; timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
D="$WINEPREFIX/drive_c/ln"; mkdir -p "$D/real" "$T/away"; echo x > "$D/real/file.txt"; echo y > "$T/away/there.txt"
ln -s real/file.txt "$D/link.txt"; ln -s real "$D/dirlink"; ln -s "$T/away" "$D/outside"; ln -s dirlink/file.txt "$D/chain"
dos() { printf 'Z:%s' "$1" | tr / '\\'; }
for a in x86_64 i686; do
    command -v $a-w64-mingw32-gcc >/dev/null || continue
    [ $a = x86_64 ] || [ -e "$WINEPREFIX/drive_c/windows/syswow64/kernel32.dll" ] || continue
    $a-w64-mingw32-gcc -municode -O2 -w -o "$T/$a.exe" "$HERE/linkname-probe.c" || { echo "FAIL  probe did not build"; exit 1; }
    timeout -s KILL 60 "$WINE" "$T/$a.exe" 'C:\ln' 2>/dev/null | tr -d '\r' > "$T/out"
    is() { if grep -qxF "$2=$3" "$T/out"; then echo "PASS  $a: $1"; else printf "FAIL  %s\n" "$a: $1: $(grep "^$2=" "$T/out")"; RC=1; fi; }
    is "a file" plain '\\?\C:\ln\real\file.txt'
    is "a link to a file: the file" filelink '\\?\C:\ln\real\file.txt'; is "its name too" filelink.name '\ln\real\file.txt'
    is "a file in a linked folder: the file" indir '\\?\C:\ln\real\file.txt'
    is "a linked folder: the folder" dirlink '\\?\C:\ln\real'
    is "a link to a link" chain '\\?\C:\ln\real\file.txt'
    is "a link out of the drive: the other drive's path" outside "\\\\?\\$(dos "$T/away/there.txt")"
    is "the link opened as itself keeps its name" itself '\\?\C:\ln\link.txt'
    is "the drive" root '\\?\C:\'
    [ -L /etc/localtime ] && is "the machine's time zone" zone "\\\\?\\$(dos "$(readlink -f /etc/localtime)")"
    grep '\.len=' "$T/out" | grep -v '=1$' | grep -q . && { echo "FAIL  $a: lengths: $(grep '\.len=0' "$T/out" | tr '\n' ' ')"; RC=1; } || echo "PASS  $a: the length asked for and given agree"
done
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
