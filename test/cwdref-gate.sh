#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Cygwin and MSYS2 programs (Git Bash, Git GUI's helpers) look for ntdll's pointer to the current directory in
# RtlGetCurrentDirectory_U's machine code. They found none, wrote "Cygwin WARNING: Couldn't compute FAST_CWD pointer"
# to stderr at every start -- Git GUI takes output there for a failure and stopped with an error box -- and put
# their directory handle where Windows' structure would be, in front of the path. ntdll keeps the current directory as
# Windows does now: one counted allocation, replaced as a whole, its pointer loaded where they look.
#   WINE=/opt/wine-sg/bin/wine test/cwdref-gate.sh
# Also: a child started from a directory longer than MAX_PATH, one renamed meanwhile, and one thread changing it while
# others ask for full paths and start programs; the same in a 32-bit program (without Cygwin's part).
# And a program started from Linux in a folder whose path is longer than MAX_PATH (a file manager, a terminal).
# Mutants: SG_MUTANT_CWD_LONG_CHILD (env.c), SG_MUTANT_CWD_LONG_FIRST (unix/env.c), SG_MUTANT_CWD_NO_TEST (the pattern broken), SG_MUTANT_CWD_KEEP_HANDLE (path.c).
set -u
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
command -v "$MINGW" >/dev/null || { echo "SKIP: $MINGW missing"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-cwdref.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER DISPLAY=
trap '"$WINESERVER" -k 2>/dev/null; rm -rf "$T"' EXIT INT TERM
"$MINGW" -O2 -w -o "$T/p.exe" "$HERE/cwdref-probe.c" || { echo "FAIL  probe did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
RC=0
L=a_part_of_a_long_directory_with_quite_a_lot_of_letters_in_its_name_so_that_few_do
first() { # NAME EXE
    cp "$2" "$WINEPREFIX/drive_c/first.exe"
    (mkdir -p "$WINEPREFIX/drive_c/$L/$L/$L/$L/$L" && cd "$WINEPREFIX/drive_c/$L/$L/$L/$L/$L" && timeout -s KILL 60 "$WINE" 'C:\first.exe' first 'the last' word) 2>/dev/null | tr -d '\r' > "$T/first"
    { printf 'dir=C:\\%s\\%s\\%s\\%s\\%s\n' $L $L $L $L $L; printf 'param=C:\\%s\\%s\\%s\\%s\\%s\\\n' $L $L $L $L $L
      printf '%s\n' 'image=C:\first.exe'; } > "$T/first.want"
    if head -3 "$T/first" | cmp -s - "$T/first.want" && grep -q '^cmdline=.*first.exe.* first "the last" word$' "$T/first"; then echo "PASS  ${1}started from a Linux folder of over 400 letters: directory, image path and command line are whole"
    else printf 'FAIL  %s\n' "${1}started from a long Linux folder: $(tr '\n' ' ' < "$T/first")"; RC=1; fi
}
first '' "$T/p.exe"
timeout -s KILL 180 "$WINE" "$T/p.exe" 2>/dev/null | tr -d '\r' > "$T/out"
grep -E '^(PASS|FAIL|changed|renamed|long child)' "$T/out"
grep -q '^done 0$' "$T/out" || RC=1
if grep -qi '^child .*temp$' "$T/out"; then echo "PASS  a child starts in it"; else echo "FAIL  the child's directory: $(grep ^child "$T/out")"; RC=1; fi
if command -v i686-w64-mingw32-gcc >/dev/null && [ -e "$WINEPREFIX/drive_c/windows/syswow64/kernel32.dll" ]; then
    i686-w64-mingw32-gcc -O2 -w -o "$T/p32.exe" "$HERE/cwdref-probe.c" || { echo "FAIL  32-bit probe did not build"; exit 1; }
    first '32-bit: ' "$T/p32.exe"
    timeout -s KILL 180 "$WINE" "$T/p32.exe" 2>/dev/null | tr -d '\r' > "$T/out32"
    grep -E '^(PASS|FAIL|changed|renamed|long child)' "$T/out32" | sed 's/^PASS  /PASS  32-bit: /; s/^FAIL  /FAIL  32-bit: /'
    grep -q '^done 0$' "$T/out32" || RC=1
else echo "SKIP  32-bit (no i686-w64-mingw32-gcc, or a 64-bit Wine only)"; fi
echo
[ "$RC" -eq 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL ($(tail -1 "$T/out"))"
exit "$RC"
