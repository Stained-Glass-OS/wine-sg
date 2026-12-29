#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
. "$(dirname "$0")/view-unpriv.sh"
# Wine and views (7913). With views switched on and the session's sg-ns server running:
#   - Wine's loader enters the "windows" view by itself, decided from the namespace alone (a forged SG_NS_VIEW
#     keeps nothing out); SG_WINE_VIEWS=0 and a start without the session's socket stay outside;
#   - the Wine server never stays in a view: the first program of a prefix, itself in the view, leaves its
#     server in the login namespace (a server in a view cannot reach the memory of a program started outside);
#   - a Linux program started by a Windows program in the view runs in the login namespace.
#   - when the view cannot be had (a broken drop-in) the program starts all the same, outside; a recipe that
#     mounts nothing does not make the loader start itself for ever; another account's socket is not entered.
#   WINE=/opt/wine-sg/bin/wine test/viewserver-gate.sh       Mutants: SG_MUTANT_SERVER_STAYS (server/main.c),
#   SG_MUTANT_VIEW_TRY_AGAIN (include/wine/sg_loader.h). Root is not moved into views at all (VM row).
# Needs sg-ns (SG_NS, or on PATH); skips without it. Started as root it runs as uid 65534 (view-unpriv.sh).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"; WS=$(sg_wineserver)
SGNS="${SG_NS:-$(command -v sg-ns 2>/dev/null)}"
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
[ -n "$SGNS" ] && [ -x "$SGNS" ] || { echo "SKIP: no sg-ns (SG_NS)"; exit 77; }
command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "SKIP: no mingw"; exit 77; }
T=$(mktemp -d /var/tmp/sg-viewserver.XXXXXX); mkdir -p "$T/v" "$T/bin" "$T/run"; chmod 700 "$T/run"
export WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" DISPLAY= SG_DEFENDER_SOCKET="$T/no-defender"
export SG_NS_SOCKET="$T/run/spawn" SG_NS_PATH="$T/recipes" SG_VIEWS_SWITCH_FILE="$T/views"
# the "windows" view of this gate: a namespace of its own; and /usr/bin/sg-ns, where Wine looks for it, is put
# there by the view itself where the package is not installed
mkdir -p "$T/recipes"; : > "$T/recipes/linux"
if [ -x /usr/bin/sg-ns ]; then printf 'mount tmpfs %s\n' "$T/v" > "$T/recipes/windows"
else cp "$SGNS" "$T/bin/sg-ns"; printf 'bind -b %s /usr/bin\nmount tmpfs %s\n' "$T/bin" "$T/v" > "$T/recipes/windows"; fi
"$SGNS" -s & SRV=$!
P=$T/prefix; export WINEPREFIX="$P"
trap '"$WS" -k 2>/dev/null; kill $SRV 2>/dev/null; sg_kill_prefix "$P"; rm -rf "$T"' EXIT INT TERM
n=0; while [ ! -S "$SG_NS_SOCKET" ] && [ $n -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
BASE=$(readlink /proc/self/ns/user)
V() { "$SGNS" windows "$@"; }
[ "$(V readlink /proc/self/ns/user 2>/dev/null)" != "$BASE" ] || { echo "SKIP: views are no user namespace for this account"; exit 77; }
x86_64-w64-mingw32-gcc -O2 -w -o "$T/mem.exe" "$HERE/viewmem-probe.c" || { echo "FAIL  probe did not build"; exit 1; }
d() { printf 'Z:%s' "$1" | tr / '\\'; }
RC=0
ok() { echo "PASS  $1"; }; bad() { echo "FAIL  $1"; RC=1; }
nsof() { p=$(sg_own_pids "$1" | head -n 1); [ -n "$p" ] && readlink "/proc/$p/ns/user" || echo none; }
waitf() { n=0; while [ ! -s "$1" ] && [ $n -lt 150 ]; do sleep 0.2; n=$((n + 1)); done; }
serve() { rm -f "$T/$1.txt"; "$@" > /dev/null 2>&1 & waitf "$T/$1.txt"; }
# --- the server's place (views off for the loader: the programs are put into the view by hand)
: > "$T/views"   # the machine has views switched on
mkdir -p "$P"; SG_WINE_VIEWS=0 V timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
SG_WINE_VIEWS=0 V timeout -s KILL 60 "$WINE" "$(d "$T/mem.exe")" serve "$(d "$T/in.txt")" > /dev/null 2>&1 &
waitf "$T/in.txt"
[ "$(nsof wineserver)" = "$BASE" ] && ok "a prefix's first program started in a view: its server is in the login namespace" || bad "the server is in $(nsof wineserver), the login namespace is $BASE"
[ "$(nsof mem.exe)" != "$BASE" ] && [ "$(nsof mem.exe)" != none ] && ok "...while the program itself is in the view" || bad "the program is not in the view"
SG_WINE_VIEWS=0 timeout -s KILL 60 "$WINE" "$(d "$T/mem.exe")" serve "$(d "$T/out.txt")" > /dev/null 2>&1 &
waitf "$T/out.txt"
out=$(SG_WINE_VIEWS=0 V timeout -s KILL 60 "$WINE" "$(d "$T/mem.exe")" read $(cat "$T/out.txt") 2>/dev/null | tr -d '\r' | tr '\n' ' ')
[ "$out" = "read: SG-NS-MEMORY-MARK write: ok " ] && ok "a program in the view reads and writes the memory of one started outside" || bad "memory of a program outside: '$out'"
sg_kill_own mem.exe; sleep 1
# --- a Linux program started by a Windows program in the view
rm -f "$T/linux.ns"
SG_WINE_VIEWS=0 V timeout -s KILL 60 "$WINE" start /unix /bin/sh -c "readlink /proc/self/ns/user > $T/linux.ns" > /dev/null 2>&1
waitf "$T/linux.ns"
[ "$(cat "$T/linux.ns" 2>/dev/null)" = "$BASE" ] && ok "a Linux program started by a Windows program in the view runs in the login namespace" || bad "the Linux program ran in '$(cat "$T/linux.ns" 2>/dev/null)'"
# --- without the switch file nothing of this happens, whatever user namespace Wine finds itself in (7915)
"$WS" -k 2>/dev/null; sleep 1; rm -f "$T/views"
P3=$T/prefix3; mkdir -p "$P3"
( export WINEPREFIX="$P3"
  SG_WINE_VIEWS=0 V timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
  SG_WINE_VIEWS=0 V timeout -s KILL 60 "$WINE" "$(d "$T/mem.exe")" serve "$(d "$T/in3.txt")" > /dev/null 2>&1 &
  waitf "$T/in3.txt"
  s=$(nsof wineserver); m=$(nsof mem.exe)
  [ "$s" = "$m" ] && [ "$s" != "$BASE" ] && [ "$s" != none ] && echo "PASS  no switch file: a server started in a user namespace stays there, as released" || echo "FAIL  no switch file: the server is in $s, its program in $m"
  rm -f "$T/linux3.ns"
  SG_WINE_VIEWS=0 V timeout -s KILL 60 "$WINE" start /unix /bin/sh -c "readlink /proc/self/ns/user > $T/linux3.ns" > /dev/null 2>&1; waitf "$T/linux3.ns"
  [ "$(cat "$T/linux3.ns" 2>/dev/null)" = "$m" ] && echo "PASS  no switch file: a Linux program started by a Windows program stays in its namespace, as released" || echo "FAIL  no switch file: the Linux program ran in '$(cat "$T/linux3.ns" 2>/dev/null)'"
  sg_kill_own mem.exe; V "$WS" -k 2>/dev/null ) > "$T/rows3.out" 2>&1
cat "$T/rows3.out"; grep -q '^FAIL' "$T/rows3.out" && RC=1
sg_kill_prefix "$P3"; : > "$T/views"
# --- the loader's own entry (views switched on by the gate's own switch file)
# The loader starts /usr/bin/sg-ns and nothing else, from outside any view: these rows need the package
# installed (one that has -o), and say SKIP, not PASS, where it is not.
SK=0
if [ -x /usr/bin/sg-ns ] && /usr/bin/sg-ns -h 2>/dev/null | grep -q -- ' -o ' && grep -aq SG_WINE_VIEW_TRIED "$(dirname "$(readlink -f "$WINE")")/wine"; then
    where() { rm -f "$T/w.txt"; "$@" "$(d "$T/mem.exe")" serve "$(d "$T/w.txt")" > /dev/null 2>&1 & waitf "$T/w.txt"; n=$(nsof mem.exe); sg_kill_own mem.exe; sleep 1; [ "$n" = "$BASE" ] && echo outside || { [ "$n" = none ] && echo nothing || echo view; }; }
    is() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: expected $1, got $2"; fi; }
    rm -f "$T/views"
    is outside "$(where timeout -s KILL 60 "$WINE")" "no switch file: Wine starts outside, as released"
    : > "$T/views"
    is view    "$(where timeout -s KILL 60 "$WINE")" "views switched on: Wine's loader enters the view by itself"
    is view    "$(where env SG_NS_VIEW=windows timeout -s KILL 60 "$WINE")" "SG_NS_VIEW=windows forged outside: still enters (the namespace decides)"
    is outside "$(where env SG_WINE_VIEWS=0 timeout -s KILL 60 "$WINE")" "SG_WINE_VIEWS=0: outside"
    is outside "$(where env -u XDG_RUNTIME_DIR SG_NS_SOCKET= timeout -s KILL 60 "$WINE")" "no session socket (a cron job): outside, and it runs"
    [ "$(nsof wineserver)" = "$BASE" ] && ok "the server is still in the login namespace after all of it" || bad "the server moved"
    # a child of a Windows program that is itself outside (it started before views were switched on): the
    # child begins under the preloader, and enters the view from there
    rm -f "$T/views" "$T/w.txt"
    timeout -s KILL 90 "$WINE" cmd /c "ping -n 7 127.0.0.1 >nul & $(d "$T/mem.exe") serve $(d "$T/w.txt")" > /dev/null 2>&1 &
    sleep 3; : > "$T/views"; waitf "$T/w.txt"; n=$(nsof mem.exe); c=$(nsof cmd.exe); sg_kill_own mem.exe; sleep 1
    [ "$c" = "$BASE" ] && [ "$n" != "$BASE" ] && [ "$n" != none ] && ok "a child of a Windows program that is outside enters the view (it begins under the preloader)" || bad "the parent is in $c, its child in $n (login namespace $BASE)"
    # a variable that looks like the loader's own mark, with another process's number: it tries all the same
    is view    "$(where env SG_WINE_VIEW_TRIED=1 timeout -s KILL 60 "$WINE")" "SG_WINE_VIEW_TRIED inherited from another process: this one still enters"
    # --- the view cannot be had: the program starts all the same, outside, and it is said (7915)
    mkdir -p "$T/recipes/windows.d"; echo "no-such-statement here" > "$T/recipes/windows.d/50-broken"
    is outside "$(where timeout -s KILL 60 "$WINE" 2>"$T/broken.err")" "a broken drop-in of the windows view: the program starts, outside the view"
    rm -f "$T/recipes/windows.d/50-broken" "$XDG_RUNTIME_DIR"/sg-ns/failed.* "$T/run"/failed.* 2>/dev/null
    is view    "$(where timeout -s KILL 60 "$WINE")" "the drop-in repaired: programs enter the view again"
    # --- a windows recipe that mounts nothing: no loop; the program is in the session's user namespace
    cp "$T/recipes/windows" "$T/recipes/windows.keep"; echo "env BARE=1" > "$T/recipes/windows"
    t0=$(date +%s); r=$(where timeout -s KILL 60 "$WINE"); t1=$(date +%s)
    is view "$r" "a windows recipe that mounts nothing: the program runs, in the session's user namespace"
    [ $((t1 - t0)) -lt 30 ] && ok "...at once (the loader does not start itself over and over)" || bad "it took $((t1 - t0)) s"
    cp "$T/recipes/windows.keep" "$T/recipes/windows"
    # --- a socket that is another account's: not entered
    if command -v python3 >/dev/null && unshare --map-root-user --map-auto setpriv --reuid=1 --regid=1 --clear-groups true 2>/dev/null; then
        mkdir "$T/other"; chmod 777 "$T/other"
        unshare --map-root-user --map-auto setpriv --reuid=1 --regid=1 --clear-groups python3 -c "import socket,sys,time; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); s.listen(1); time.sleep(40)" "$T/other/spawn" & OTH=$!
        n=0; while [ ! -S "$T/other/spawn" ] && [ $n -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
        is outside "$(where env SG_NS_SOCKET="$T/other/spawn" timeout -s KILL 60 "$WINE")" "the socket named is another account's: not entered, the program runs outside"
        kill $OTH 2>/dev/null
    else
        echo "SKIP  no second uid to be had here: the row for another account's socket"; SK=1
    fi
else
    echo "SKIP  the loader's own entry (needs /usr/bin/sg-ns with -o: the sg-ns package installed)"; SK=1
fi
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
[ "$RC" = 0 ] && [ "$SK" = 1 ] && exit 77
exit "$RC"
