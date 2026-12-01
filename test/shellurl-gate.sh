#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# shell:<known folder> (patches/sg/9030, shellfix3's walk). SHParseDisplayName read every shell: name
# as a CLSID: File Explorer's address bar went to a folder of class {00000000-...} for shell:startup,
# shell:sendto, shell:appdata. As Windows: the known folder by its canonical name (made if missing:
# a new account has no Startup folder), a path under it, shell:::{CLSID} as before, an unknown name
# an error.
#   WINE=/opt/wine-sg/bin/wine test/shellurl-gate.sh
# Mutant: shell32 built with -DSG_MUTANT_SHELL_URL_GUID_ONLY.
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
T=$(mktemp -d /var/tmp/sg-shellurl.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;winedbg.exe=d" WINESERVER
trap '"$WINESERVER" -k 2>/dev/null; sg_kill_prefix "$WINEPREFIX"; chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT INT TERM
"$MINGW" -O2 -municode -o "$T/shellurl-probe.exe" "$HERE/shellurl-probe.c" -lshell32 -lole32 || { fail "probe did not build"; exit 1; }
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
sg_prefix_safe "$WINEPREFIX" || exit 1
cp "$T/shellurl-probe.exe" "$WINEPREFIX/drive_c/"
startup=$(find -L "$WINEPREFIX/drive_c/users" -maxdepth 10 -ipath '*Roaming/Microsoft/Windows/Start Menu/Programs/StartUp' 2>/dev/null | head -1)
[ -n "$startup" ] && rmdir "$startup" 2>/dev/null   # a new account's, as on the QA VM: not there
out=$(timeout -s KILL 60 "$WINE" 'C:\shellurl-probe.exe' shell:startup 'shell:Common Startup' 'shell:appdata\Microsoft' \
      shell:ControlPanelFolder shell:nosuchname 'shell:::{20D04FE0-3AEA-1069-A2D8-08002B30309D}' 2>/dev/null | tr -d '\r')
line() { printf '%s\n' "$out" | grep -F "$1" | head -1; }
case "$(line shell:startup)" in *"hr=00000000 folder=1"*"path=C:\\users\\"*"\\AppData\\Roaming\\Microsoft\\Windows\\Start Menu\\Programs\\StartUp parse="*)
    pass "shell:startup is the user's Startup folder" ;; *) fail "shell:startup: $(line shell:startup)" ;; esac
[ -n "$(find -L "$WINEPREFIX/drive_c/users" -maxdepth 10 -ipath '*Start Menu/Programs/StartUp' -type d 2>/dev/null | head -1)" ] \
    && pass "...made when it was not there" || fail "Startup folder not made"
case "$(line 'shell:Common Startup')" in *"path=C:\\ProgramData\\Microsoft\\Windows\\Start Menu\\Programs\\StartUp parse"*)
    pass "shell:Common Startup is all users' Startup folder" ;; *) fail "common startup: $(line 'shell:Common Startup')" ;; esac
case "$(line 'shell:appdata\Microsoft')" in *"path=C:\\users\\"*"\\AppData\\Roaming\\Microsoft parse"*) pass "shell:appdata\\Microsoft: a path under a known folder" ;;
    *) fail "appdata\\Microsoft: $(line 'shell:appdata\Microsoft')" ;; esac
case "$(line shell:ControlPanelFolder)" in *"parse=::{20d04fe0-3aea-1069-a2d8-08002b30309d}\\::{21ec2020-3aea-1069-a2dd-08002b30309d}"*)
    pass "shell:ControlPanelFolder: a virtual known folder (Control Panel)" ;; *) fail "control panel: $(line shell:ControlPanelFolder)" ;; esac
case "$(line shell:nosuchname)" in *"hr=80070002"*) pass "an unknown name: ERROR_FILE_NOT_FOUND, no item" ;; *) fail "unknown: $(line shell:nosuchname)" ;; esac
case "$(line 'shell:::{20D04FE0')" in *"hr=00000000"*"parse=::{20d04fe0-3aea-1069-a2d8-08002b30309d}"*) pass "shell:::{CLSID} is still that shell folder" ;;
    *) fail "clsid: $(line 'shell:::{20D04FE0')" ;; esac
"$WINESERVER" -k 2>/dev/null; "$WINESERVER" -w 2>/dev/null
sg_kill_prefix "$WINEPREFIX"
[ $RC = 0 ] && echo "shellurl-gate: all PASS" || echo "shellurl-gate: FAIL"
exit $RC
