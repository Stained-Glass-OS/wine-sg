# Sourced (after scratch-home.sh) by the view gates that need an account whose views are a user namespace: sg-ns
# makes none for uid 0. Started as root, the gate runs again as an unprivileged account (uid 65534) with a scratch
# HOME that account makes for itself:
#   - real root (CI, a VM), or root of a user namespace with more than one uid (unshare --map-root-user
#     --map-auto): through setpriv;
#   - root of a user namespace of one uid (unshare -r): there is no second uid to be; the gate skips, saying so;
#   - where that account may not make user namespaces (a container without them), or cannot read the tree or
#     run Wine: skips, saying so.
if [ "$(id -u)" = 0 ] && [ -z "${SG_GATE_UNPRIV:-}" ]; then
    _sg_drop="setpriv --reuid=65534 --regid=65534 --clear-groups"
    if ! command -v setpriv >/dev/null || ! $_sg_drop true 2>/dev/null; then
        # a gate that needs no other account when root is only a mapped user says so (SG_GATE_UNPRIV_MAPPED_OK)
        [ -n "${SG_GATE_UNPRIV_MAPPED_OK:-}" ] && [ "$(tr -s ' \t' ' ' < /proc/self/uid_map | sed 's/^ //')" != "0 0 4294967295" ] && _sg_drop=""
    fi
    if [ -z "$_sg_drop" ]; then :
    elif ! command -v setpriv >/dev/null || ! $_sg_drop true 2>/dev/null; then
        echo "SKIP: started as root with no second uid to drop to (unshare -r maps one uid: use unshare --map-root-user --map-auto, or run as a user)"
        exit 77
    fi
    [ -n "$_sg_drop" ] || SG_GATE_UNPRIV=mapped
fi
if [ "$(id -u)" = 0 ] && [ -z "${SG_GATE_UNPRIV:-}" ]; then
    for _sg_f in "$0" "${WINE:-/opt/wine-sg/bin/wine}" "${SG_NS:-$(command -v sg-ns 2>/dev/null)}"; do
        [ -z "$_sg_f" ] || $_sg_drop test -r "$_sg_f" || { echo "SKIP: uid 65534 cannot read $_sg_f"; exit 77; }
    done
    $_sg_drop unshare -U true 2>/dev/null || { echo "SKIP: an unprivileged account may not make user namespaces here"; exit 77; }
    $_sg_drop test -w "${TMPDIR:-/var/tmp}" || export TMPDIR=/var/tmp   # root's own: not that account's to write
    echo "NOTE  started as root: running as uid 65534"
    exec $_sg_drop env -u SG_GATE_HOME -u SG_REAL_HOME -u XDG_RUNTIME_DIR HOME=/nonexistent SG_GATE_UNPRIV=1 sh "$0" "$@"
fi
