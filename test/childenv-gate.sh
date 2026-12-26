#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The environment a Windows program gives a Linux program it starts (8978, ledger i1857), as on Wine 10: the variables
# set for it, not those taken away, with Linux's own PATH, HOME, language and XDG_ folders under their own names.
# Wine 12 handed on its own Unix environment as it was.
#   WINE=/opt/wine-sg/bin/wine test/childenv-gate.sh      Mutants: SG_MUTANT_CHILD_ENV_OURS, SG_MUTANT_CHILD_ENV_NO_SESSION (ntdll/unix/env.c)
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: no mingw"; exit 77; }
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-childenv.XXXXXX)
export WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER DISPLAY=
trap '"$WINESERVER" -k 2>/dev/null; rm -rf "$T"' EXIT INT TERM
RC=0
x86_64-w64-mingw32-gcc -O2 -w -o "$T/childenv-probe.exe" "$HERE/childenv-probe.c" || { echo "FAIL  probe did not build"; exit 1; }
mkdir -p "$WINEPREFIX"; timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1; "$WINESERVER" -w
cp "$T/childenv-probe.exe" "$WINEPREFIX/drive_c/"
export DISPLAY=:99 XAUTHORITY="$T/xauth" DBUS_SESSION_BUS_ADDRESS="unix:path=$T/bus"   # (nothing is there: the probe is a console program)
export KEEP_NOT=1 KEEP_ME=1 QT_SG_GATE=x LANG=C.UTF-8 TMPDIR=/var/tmp XDG_CONFIG_HOME="$T/cfg"
probe() { timeout -s KILL 60 "$WINE" 'C:\childenv-probe.exe' "$1" 2>/dev/null | tr -d '\r' > "$T/out"; }
has() { if grep -qxF "$2" "$T/out"; then echo "PASS  $1"; else echo "FAIL  $1: $(grep "^${2%%=*}=" "$T/out" | tr '\n' ' ')"; RC=1; fi; }
no() { if grep -q "^$2=" "$T/out"; then echo "FAIL  $1: $(grep "^$2=" "$T/out" | tr '\n' ' ')"; RC=1; else echo "PASS  $1"; fi; }
for m in run deep; do
    probe $m; w=''; [ $m = deep ] && w='through a second program: '
    has "${w}a Linux program gets a variable set for it" FOO=bar; has "${w}and another" EDITOR=nano
    no "${w}not one taken away" KEEP_NOT; has "${w}one left alone" KEEP_ME=1
    has "${w}Linux's own PATH" "PATH=$PATH"; has "${w}HOME" "HOME=$HOME"; has "${w}TMPDIR" TMPDIR=/var/tmp
    has "${w}XDG_RUNTIME_DIR under its own name" "XDG_RUNTIME_DIR=$XDG_RUNTIME_DIR"; has "${w}XDG_CONFIG_HOME" "XDG_CONFIG_HOME=$T/cfg"
    has "${w}Qt's, which Windows programs do not see" QT_SG_GATE=x; has "${w}the Linux language as it was" LANG=C.UTF-8
    no "${w}no WINE_HOST_ names" 'WINE_HOST_[A-Z_]*'
    d=$(cut -d= -f1 "$T/out" | grep -x '[A-Za-z_][A-Za-z0-9_]*' | sort | uniq -d | tr '\n' ' '); [ -z "$d" ] && echo "PASS  ${w}each variable once" || { echo "FAIL  ${w}twice: $d"; RC=1; }
done
probe block; has "an environment block given to it" ONLY=this; no "nothing of ours beside it" FOO; no "nor what we have" KEEP_ME
has "but Linux's PATH, not the block's" "PATH=$PATH"
has "and, as it names none, our display" "DISPLAY=:99"; has "our key to it" "XAUTHORITY=$T/xauth"; has "our message bus" "DBUS_SESSION_BUS_ADDRESS=unix:path=$T/bus"
probe blockown; has "a block that names its own display: that one" DISPLAY=:7; has "and its own bus" DBUS_SESSION_BUS_ADDRESS=unix:path=/own; has "ours for what it does not name" "XAUTHORITY=$T/xauth"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
