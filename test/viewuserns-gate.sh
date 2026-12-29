#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# "Is this the initial user namespace?" (7915, include/wine/sg_userns.h): the question every owner decision of
# the views group rests on -- the loader's redirect, the entry into a view, the owner asked of the server, SG
# Defender's "Wine's own, root's". It is asked of the kernel by descriptor, not read from /proc: whoever owns a
# mount namespace can put any file over /proc/self/uid_map, and "0 0 4294967295" there made a process in a
# user namespace of its own take its own files for root's.
#   - in a user namespace: "not initial";
#   - in a user namespace whose /proc is the caller's own making, with id maps that read as the initial
#     namespace's: still "not initial";
#   - outside any (where the gate itself is): "initial".
# Compiles the header with the host compiler; no Wine is run. SRC names the patched source tree (else build/).
#   test/viewuserns-gate.sh        Mutant: SG_MUTANT_USERNS_FROM_PROC (the header reads the maps only)
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
INC=""
for d in "${SRC:-}" "$HERE"/../build/wine-*/ "$HERE/../build/src"; do
    [ -n "$d" ] && [ -f "$d/include/wine/sg_userns.h" ] && { INC="$d/include"; break; }
done
[ -n "$INC" ] || { echo "SKIP: no patched source tree with include/wine/sg_userns.h (SRC)"; exit 77; }
command -v cc >/dev/null || { echo "SKIP: no compiler"; exit 77; }
unshare -U -r -m true 2>/dev/null || { echo "SKIP: no user and mount namespaces here"; exit 77; }
T=$(mktemp -d /var/tmp/sg-viewuserns.XXXXXX); trap 'rm -rf "$T"' EXIT INT TERM
cc -O2 -Wall -Werror ${SG_GATE_CFLAGS:-} -I"$INC" -o "$T/probe" "$HERE/viewuserns-probe.c" || { echo "FAIL  the header does not compile on its own"; exit 1; }
RC=0; SK=0
is() { if [ "$1" = "$2" ]; then echo "PASS  $3"; else echo "FAIL  $3: expected '$1', got '$2'"; RC=1; fi; }
if [ "$(tr -s ' \t' ' ' < /proc/self/uid_map | sed 's/^ //')" = "0 0 4294967295" ] && [ "$(readlink /proc/self/ns/user)" = "user:[4026531837]" ]; then
    is "initial" "$("$T/probe")" "outside any user namespace: initial"
else
    echo "SKIP  the gate itself runs in a user namespace: the \"initial\" row"; SK=1
fi
is "not initial" "$(unshare -U -r "$T/probe")" "in a user namespace: not initial"
is "not initial" "$(unshare -U "$T/probe")" "in a user namespace without a map: not initial"
# a /proc of the caller's own making: every process's "self" there has id maps that read as the initial namespace's
mkdir "$T/fake" "$T/fake/self"; printf '         0          0 4294967295\n' > "$T/fake/self/uid_map"; cp "$T/fake/self/uid_map" "$T/fake/self/gid_map"
out=$(unshare -U -r -m --propagation private sh -c "mount --bind $T/fake /proc && cat /proc/self/uid_map | tr -s ' ' && $T/probe" 2>&1 | tr '\n' '|')
case "$out" in
" 0 0 4294967295|not initial|") echo "PASS  a faked /proc whose id maps read as the initial namespace's: still not initial" ;;
" 0 0 4294967295|initial|") echo "FAIL  a faked /proc made a user namespace pass for the initial one"; RC=1 ;;
*) echo "SKIP  could not put a /proc of its own in place here ($out)"; SK=1 ;;
esac
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
[ "$RC" = 0 ] && [ "$SK" = 1 ] && exit 77
exit "$RC"
