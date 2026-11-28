#!/bin/sh
. "$(dirname "$0")/scratch-home.sh"
# Settings > Privacy > Microphone reaches Windows programs (patch 8502).
#
# Turning the microphone off (the capability access ConsentStore "microphone"
# Value Deny -- for desktop apps, apps, or the whole device) stopped only our
# own voice typing; every Windows program still recorded the microphone. As
# Windows treats a blocked desktop app, its microphone streams now carry
# silence (AUDCLNT_BUFFERFLAGS_SILENT); loopback capture is not affected.
#
# A private PipeWire (a null sink whose monitor is the default source, a tone
# played into it; nothing reaches a real sound card) under the gate's own
# runtime directory; test/micconsent-probe.c records a second through WASAPI:
#   - allowed: the tone is heard
#   - desktop apps denied (HKCU ...\microphone\NonPackaged): silence, every buffer flagged
#   - the device denied (HKLM ...\microphone): silence
#   - allowed again: the tone
# Mutant: mmdevapi built with -DSG_MUTANT_MIC_DENY_IGNORED fails it.
#
#   WINE=/opt/wine-sg/bin/wine test/micconsent-gate.sh
# Skips (77) without PipeWire, WirePlumber, pactl/pacat or mingw.
set -u
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WINE="${WINE:-/opt/wine-sg/bin/wine}"
WINESERVER="$(sg_wineserver)"
MINGW="${MINGW:-x86_64-w64-mingw32-gcc}"
RC=0
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; RC=1; }
for need in pipewire wireplumber pactl pacat python3 "$MINGW"; do
    command -v "$need" >/dev/null || { echo "SKIP: $need missing"; exit 77; }
done
[ -x "$WINE" ] || { echo "SKIP: no wine at $WINE"; exit 77; }
case "$XDG_RUNTIME_DIR" in /run/user/*|'') echo "refusing: XDG_RUNTIME_DIR is '$XDG_RUNTIME_DIR'"; exit 1 ;; esac

T=$(mktemp -d /var/tmp/sg-micconsent.XXXXXX)
PIDS=""
cleanup() {
    WINEPREFIX="$T/prefix" "$WINESERVER" -k 2>/dev/null
    sg_kill_prefix "$T/prefix" 2>/dev/null
    for p in $PIDS; do kill "$p" 2>/dev/null; done
    rm -rf "$T"
}
trap cleanup EXIT INT TERM

"$MINGW" -O1 -o "$T/micconsent-probe.exe" "$HERE/micconsent-probe.c" -lole32 -luuid \
    || { echo "FAIL  probe did not build"; exit 1; }

# --- the private sound server ---------------------------------------------------------
mkdir -p "$T/pw" "$T/wp/wireplumber.conf.d"
cat > "$T/pw/pipewire.conf" <<'EOF'
context.properties = { core.daemon = true core.name = pipewire-0 default.clock.rate = 48000
    default.clock.quantum = 1024 default.clock.min-quantum = 32 default.clock.max-quantum = 2048 }
context.spa-libs = { audio.convert.* = audioconvert/libspa-audioconvert audio.adapt = audioconvert/libspa-audioconvert
    support.* = support/libspa-support }
context.modules = [
    { name = libpipewire-module-rt args = { nice.level = -11 rt.prio = 88 } flags = [ ifexists nofail ] }
    { name = libpipewire-module-protocol-native } { name = libpipewire-module-profiler }
    { name = libpipewire-module-metadata } { name = libpipewire-module-spa-node-factory }
    { name = libpipewire-module-client-node } { name = libpipewire-module-access }
    { name = libpipewire-module-adapter } { name = libpipewire-module-link-factory }
    { name = libpipewire-module-protocol-pulse }
]
pulse.properties = { server.address = [ "unix:native" ] }
context.objects = [
    { factory = metadata args = { metadata.name = default } }
    { factory = spa-node-factory args = { factory.name = support.node.driver node.name = Dummy-Driver
        node.group = pipewire.dummy priority.driver = 20000 } }
    { factory = adapter args = { factory.name = support.null-audio-sink node.name = sgnull
        media.class = Audio/Sink object.linger = true audio.position = [ FL FR ] audio.rate = 48000
        node.driver = true priority.driver = 30000 priority.session = 3000 } }
]
EOF
cat > "$T/wp/wireplumber.conf.d/90-gate.conf" <<'EOF'
wireplumber.profiles = { main = { monitor.alsa = disabled monitor.alsa-midi = disabled monitor.bluez = disabled
    monitor.bluez.seat-monitoring = disabled monitor.v4l2 = disabled monitor.libcamera = disabled
    support.logind = disabled support.reserve-device = disabled support.portal-permissionstore = disabled } }
EOF
export PIPEWIRE_RUNTIME_DIR="$XDG_RUNTIME_DIR" PULSE_RUNTIME_PATH="$XDG_RUNTIME_DIR/pulse"
export PULSE_SERVER="unix:$XDG_RUNTIME_DIR/pulse/native" DBUS_SESSION_BUS_ADDRESS=disabled:
PIPEWIRE_CONFIG_DIR="$T/pw" pipewire > "$T/pw.log" 2>&1 & PIDS="$PIDS $!"
i=0; while [ ! -S "$XDG_RUNTIME_DIR/pipewire-0" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
WIREPLUMBER_CONFIG_DIR="$T/wp:/usr/share/wireplumber" XDG_CONFIG_HOME="$T/wpcfg" wireplumber > "$T/wp.log" 2>&1 & PIDS="$PIDS $!"
i=0; while ! pactl info >/dev/null 2>&1 && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
pactl set-default-sink sgnull 2>/dev/null
pactl list short sinks 2>/dev/null | grep -q sgnull || { echo "FAIL  the private sound server did not start"; tail -5 "$T/pw.log"; exit 1; }

pactl set-default-source sgnull.monitor 2>/dev/null

# the tone, played into the null sink for as long as the gate runs
python3 -c "
import math, struct, sys
sys.stdout.buffer.write(b''.join(struct.pack('<hh', v, v) for v in (int(12000 * math.sin(2 * math.pi * 440 * i / 48000)) for i in range(48000 * 300))))
" > "$T/tone.raw"
pacat --playback -d sgnull --format=s16le --rate=48000 --channels=2 "$T/tone.raw" & PIDS="$PIDS $!"

export WINEPREFIX="$T/prefix" WINEDLLOVERRIDES="$WINEDLLOVERRIDES;mscoree,mshtml=" DISPLAY= WAYLAND_DISPLAY=sg-gate-no-wayland
timeout -s KILL 300 "$WINE" wineboot -i >/dev/null 2>&1
"$WINESERVER" -w
cp "$T/micconsent-probe.exe" "$WINEPREFIX/drive_c/"
probe() { (cd "$WINEPREFIX/drive_c" && timeout -s KILL 60 "$WINE" micconsent-probe.exe 2>/dev/null | tr -d '\r'); }
CS='Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone'
reg() { timeout -s KILL 60 "$WINE" reg "$@" >/dev/null 2>&1; }
peak() { echo "$1" | awk '/^PEAK/ { print $2 }'; }
allsilent() { echo "$1" | awk '/^PEAK/ { exit !($2 == 0 && $4 == $6 && $6 > 0) }'; }

out=$(probe); echo "      allowed: $out"
[ "${out#PEAK}" != "$out" ] && [ "$(peak "$out")" -gt 2000 ] && pass "allowed: the program hears the microphone" \
    || { fail "allowed: nothing heard ($out)"; exit 1; }
reg add "HKCU\\$CS\\NonPackaged" /v Value /d Deny /f
out=$(probe); echo "      desktop apps denied: $out"
allsilent "$out" && pass "Settings > Privacy > Microphone off for desktop apps: silence, every buffer flagged silent" \
    || fail "desktop apps denied: the program still hears the microphone ($out)"
reg add "HKCU\\$CS\\NonPackaged" /v Value /d Allow /f
reg add "HKLM\\$CS" /v Value /d Deny /f
out=$(probe); echo "      device denied: $out"
allsilent "$out" && pass "the device's microphone access off: silence" || fail "device denied: heard ($out)"
reg add "HKLM\\$CS" /v Value /d Allow /f
out=$(probe); echo "      allowed again: $out"
[ "${out#PEAK}" != "$out" ] && [ "$(peak "$out")" -gt 2000 ] && pass "allowed again: heard" || fail "allowed again: nothing ($out)"
[ $RC = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit $RC
