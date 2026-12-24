#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# The resources of a framework package, found through the package graph of the application that depends on
# it (patches/sg/8982 windows.applicationmodel, 8983 windows.ui.xaml): ResourceManager.AllResourceMaps has
# the framework's resource map under its package's name, and ms-appx://Package/... in markup is a file of
# it, beside it or in its resource index. Windows Terminal, installed as a package (the Store's way), takes
# its themes and its tab strip's strings from the framework Microsoft.UI.Xaml.2.8 so; without the first its
# tab strip was not made and it crashed at its start, without the second it ended with no window. The
# portable build has WinUI in its own folder and never needed either.
# Two packages of our own (test/mkfwkpkg.py), signed here and installed with AddPackageAsync as the Store
# installs a downloaded one; test/fwkres-probe.c is the application.
#   WINE=/opt/wine-sg/bin/wine test/fwkres-gate.sh
# Mutants: SG_MUTANT_NO_ALL_RESOURCE_MAPS (dlls/windows.applicationmodel/resource_manager.c),
# SG_MUTANT_APPX_NO_GRAPH (dlls/windows.ui.xaml/markup.c).
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="${WINESERVER:-$(dirname "$WINE")/wineserver}"
[ -x "$WINESERVER" ] || WINESERVER="$(dirname "$WINE")/server/wineserver"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
for t in "$MINGW" python3 openssl osslsigncode Xvfb xdpyinfo; do
    command -v "$t" >/dev/null || { echo "SKIP: $t not installed"; exit 77; }
done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
T=$(mktemp -d /var/tmp/sg-fwkres.XXXXXX)
XP=""
# shellcheck disable=SC2317  # invoked via trap
cleanup() {
    WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null
    if [ -n "$XP" ]; then kill "$XP" 2>/dev/null; rm -f "/tmp/.X${DPY}-lock"; fi   # only our own Xvfb's
    rm -rf "$T"
}
trap cleanup EXIT INT TERM
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
export TMPDIR=/var/tmp WINEPREFIX="$T/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" WINESERVER
"$MINGW" -O2 -o "$T/fwkres-probe.exe" "$HERE/fwkres-probe.c" -lruntimeobject -luser32 -lgdi32 -luuid &&
    "$MINGW" -O2 -o "$T/trust-probe.exe" "$HERE/trust-probe.c" -lwintrust -lcrypt32 &&
    "$MINGW" -O2 -o "$T/deploy-probe.exe" "$HERE/deploy-probe.c" -lruntimeobject -lshlwapi ||
    { fail "the probes did not build"; exit 1; }
mkdir -p "$WINEPREFIX" "$T/xbf"
DPY="${XAML_DPY:-251}"
while [ -e "/tmp/.X${DPY}-lock" ] || [ -e "/tmp/.X11-unix/X${DPY}" ]; do DPY=$((DPY + 1)); done
Xvfb ":$DPY" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 & XP=$!
i=0; while ! DISPLAY=":$DPY" xdpyinfo >/dev/null 2>&1 && [ $i -lt 20 ]; do sleep 0.25; i=$((i + 1)); done
DISPLAY='' timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
export DISPLAY=":$DPY"
C="$WINEPREFIX/drive_c"
cp "$T/trust-probe.exe" "$T/deploy-probe.exe" "$C/"

# the packages, signed by a certificate made for this run
python3 "$HERE/mkxbf.py" "$T/xbf" && python3 "$HERE/mkfwkpkg.py" "$T" "$T/fwkres-probe.exe" "$T/xbf/ThemeDict.xbf" ||
    { fail "the packages were not written"; exit 1; }
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$T/ca.key" -out "$T/ca.pem" -days 2 \
    -subj "/CN=Stained Glass Gate Root" -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" 2>/dev/null
openssl req -newkey rsa:2048 -nodes -keyout "$T/signer.key" -out "$T/signer.csr" \
    -subj "/CN=Stained Glass Test Publisher" 2>/dev/null
printf 'basicConstraints=CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=codeSigning\n' > "$T/ext.cnf"
openssl x509 -req -in "$T/signer.csr" -CA "$T/ca.pem" -CAkey "$T/ca.key" -CAcreateserial \
    -out "$T/signer.pem" -days 2 -extfile "$T/ext.cnf" 2>/dev/null
openssl x509 -in "$T/ca.pem" -outform DER -out "$C/ca.der"
for p in controls app; do
    osslsigncode sign -certs "$T/signer.pem" -key "$T/signer.key" -h sha256 -in "$T/$p.msix" -out "$C/$p.msix" \
        >/dev/null 2>&1 || { fail "osslsigncode could not sign $p.msix"; exit 1; }
done

run() { (cd "$C" && timeout -s KILL 120 "$WINE" "$@" 2>/dev/null </dev/null | tr -d '\r'); }
expect() {   # expect OUTPUT KEY VALUE WHAT
    if printf '%s\n' "$1" | grep -qxF "$2=$3"; then pass "$4"
    else fail "$4: wanted '$2=$3', got: $(printf '%s\n' "$1" | grep "^$2=" || echo nothing)"; fi
}
run trust-probe.exe --root 'C:\ca.der' >/dev/null
expect "$(run deploy-probe.exe add 'C:\app.msix')" AddExtended 0x80073cf3 "the application alone: its framework is missing"
expect "$(run deploy-probe.exe add 'C:\controls.msix')" AddStatus 1 "the framework is installed"
expect "$(run deploy-probe.exe add 'C:\app.msix')" AddStatus 1 "the application is installed with it"
loc=$(run deploy-probe.exe find StainedGlass.ControlsUser 'CN=Stained Glass Test Publisher' | sed -n 's/^Location=//p')
[ -n "$loc" ] || { fail "the application's folder is not known"; exit 1; }

out=$(WINE_SG_XAML=1 run "$loc\\fwkres-probe.exe")
printf '%s\n' "$out" | sed 's/^/      /'
expect "$out" allmaps "00000000 qi 1" "ResourceManager.AllResourceMaps"
expect "$out" size 2 "the application's map and its framework's"
expect "$out" framework "has 1 hr 00000000 Framework title" "the framework's strings, by its package's name"
expect "$out" framework_case "has 1 hr 00000000 Framework title" "in any case"
expect "$out" own "has 1 hr 00000000 Custom map" "the application's own strings, by its name"
expect "$out" other "has 0 hr 8000000b" "a package outside the graph: E_BOUNDS"
expect "$out" load 00000000 "markup using the framework's dictionaries, merged by App.xaml"
expect "$out" text 1 "ms-appx://Package/File.xaml: a file of the framework"
expect "$out" relative 1 "a relative Source in it is a file of the framework"
expect "$out" rooted 1 "a Source from the root in it is the framework's root, not the application's"
expect "$out" indexed 1 "compiled markup in the framework's resource index, its theme's brush"
expect "$out" picture 1 "a picture of the framework"
expect "$out" own_picture 1 "ms-appx:/// is still the application's own"
[ "$RC" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$RC"
