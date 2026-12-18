#!/bin/bash
# caldera_music.sh - Caldera Music Headless (Plexamp Headless successor) for MiSTer.
#
# Turns the MiSTer's ARM side into a Plex player that outputs to a USB DAC via ALSA,
# separate from the FPGA cores' HDMI/analogue/optical audio. Never touches linux.img:
# everything lives on the SD card (/media/fat) and starts from user-startup.sh.
#
# Usage (copy to /media/fat/Scripts/ and run from the MiSTer Scripts menu or over SSH):
#   caldera_music.sh            install / repair (interactive), then start
#   caldera_music.sh start|stop|restart|status
#   caldera_music.sh login      sign in to Plex again (plex.tv/link PIN)
#   caldera_music.sh device     pick the USB DAC again
#   caldera_music.sh clean      re-apply the bit-perfect output settings
#   caldera_music.sh update [VERSION|latest]
#   caldera_music.sh uninstall
#
# Env overrides: CALDERA_PLAYER_NAME (default "MiSTer"), CALDERA_DEVICE (ALSA name,
# e.g. plughw:CARD=AUDIO,DEV=0), CALDERA_YES=1 (assume yes on prompts).

D=/media/fat/caldera-music
CTL="$D/caldera-ctl.sh"                 # copy of this script used at boot
LAUNCH="$D/caldera-music.sh"
STARTUP=/media/fat/linux/user-startup.sh
PIDFILE=/tmp/caldera-music.supervisor.pid
LOG=/tmp/caldera-music.log
REL=https://releases.caldera.homes/music/headless

# Pinned, checksum-verified default build (tested on DE10-Nano, 2026-12-18).
PIN_VERSION=1.1.0
PIN_SHA256=3d15fd0997422ec0822c5708bd15e3bd39db29a6dbd11c3b4af9b799fcd8cd6f

PLAYER_NAME="${CALDERA_PLAYER_NAME:-MiSTer}"

say()  { echo "[caldera] $*"; }
die()  { echo "[caldera] ERROR: $*" >&2; exit 1; }
yes_no() {  # yes_no "question" -> 0 on yes
    [ "$CALDERA_YES" = 1 ] && return 0
    local a; read -r -p "$1 [y/N] " a; [[ "$a" =~ ^[Yy] ]]
}

# MiSTer's curl has no default CA path; point it at a bundle that exists.
curl_get() {
    local ca
    for ca in /etc/ssl/certs/cacert.pem /etc/ssl/cert.pem /media/fat/Scripts/.config/downloader/cacert.pem; do
        [ -f "$ca" ] && { curl -fsSL --cacert "$ca" "$@"; return; }
    done
    curl -fsSL "$@"
}

bin_run() {  # run the binary directly with our config/cache (no daemon)
    LD_LIBRARY_PATH="$D/lib" XDG_CACHE_HOME="$D/cache" \
        "$D/bin/caldera-music" --config "$D/config" "$@" 2> >(grep -v "no version information" >&2)
}

# ---------------------------------------------------------------- checks
preflight() {
    [ "$(uname -m)" = armv7l ] || die "expected armv7l, got $(uname -m)"
    local g; g=$(ldd --version 2>/dev/null | head -1 | grep -oE '[0-9]+\.[0-9]+$')
    [ -n "$g" ] || die "cannot determine glibc version"
    [ "$(printf '%s\n2.30\n' "$g" | sort -V | head -1)" = 2.30 ] || die "glibc $g < 2.30 required by Caldera"
    for l in libasound.so.2 libstdc++.so.6 libz.so.1; do
        [ -e /lib/$l ] || [ -e /usr/lib/$l ] || die "missing system library $l"
    done
    [ -d /proc/asound ] || die "no ALSA in this kernel"
    say "system OK (armv7l, glibc $g, ALSA present)"
}

# ---------------------------------------------------------------- daemon
is_running() { [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; }

do_start() {
    [ -x "$LAUNCH" ] || die "not installed (run without arguments to install)"
    if is_running; then say "already running"; return 0; fi
    # Supervisor: restart the player if it ever exits.
    # Before the first launch, wait (max 180 s) for a sane clock: the MiSTer boots at 1970
    # until NTP syncs (no working RTC), and a player started then fails plex.tv's TLS
    # certificate check and never re-registers (seen 2026-12-18 on a reboot test).
    setsid sh -c "echo \$\$ > '$PIDFILE'; i=0
        while [ \$(date +%Y) -lt 2024 ] && [ \$i -lt 180 ]; do sleep 1; i=\$((i+1)); done
        while :; do '$LAUNCH' >> '$LOG' 2>&1; sleep 5; done" \
        < /dev/null > /dev/null 2>&1 &
    sleep 1
    say "started (log: $LOG)"
}

do_stop() {
    if [ -f "$PIDFILE" ]; then kill "$(cat "$PIDFILE")" 2>/dev/null; rm -f "$PIDFILE"; fi
    local p; p=$(pidof caldera-music)
    [ -n "$p" ] && kill $p 2>/dev/null
    for _ in 1 2 3 4 5; do pidof caldera-music >/dev/null || break; sleep 1; done
    p=$(pidof caldera-music); [ -n "$p" ] && kill -9 $p 2>/dev/null
    say "stopped"
}

do_status() {
    local p; p=$(pidof caldera-music)
    echo "version : $(cat "$D/VERSION" 2>/dev/null || echo 'not installed')"
    echo "running : ${p:-no}"
    [ -n "$p" ] && grep -E 'VmRSS|Threads' /proc/$p/status | sed 's/^/          /'
    echo "device  : $(bin_run --get audio.outputDeviceUid 2>/dev/null)"
    echo "player  : $(bin_run --get companion.clientName 2>/dev/null)"
    echo "autostart: $(grep -q 'BEGIN CALDERA MUSIC' "$STARTUP" 2>/dev/null && echo yes || echo no)"
    grep -H . /proc/asound/card*/pcm0p/sub0/hw_params 2>/dev/null | grep -v closed | sed 's/^/          /'
}

# ---------------------------------------------------------------- install
fetch_version() {  # fetch_version VERSION [SHA256]
    local v=$1 sha=$2 tgz=/tmp/caldera-music-$1.tar.gz
    say "downloading Caldera Music $v (armv7)..."
    curl_get -o "$tgz" "$REL/v$v/caldera-music-$v-linux-armv7.tar.gz" || die "download failed"
    local got; got=$(sha256sum "$tgz" | cut -d' ' -f1)
    if [ -n "$sha" ]; then
        [ "$got" = "$sha" ] || { rm -f "$tgz"; die "checksum mismatch ($got)"; }
        say "checksum OK"
    else
        say "sha256 $got (unpinned version, not verified)"
    fi
    local tmp=/tmp/caldera-extract.$$
    rm -rf "$tmp"; mkdir -p "$tmp"
    tar xzf "$tgz" -C "$tmp" || die "extract failed"; rm -f "$tgz"
    [ -x "$tmp/bin/caldera-music" ] || die "unexpected archive layout"
    local was_running=0; pidof caldera-music >/dev/null && { was_running=1; do_stop; }
    mkdir -p "$D/config" "$D/cache"
    rm -rf "$D/bin" "$D/lib"
    cp -r "$tmp/bin" "$tmp/lib" "$tmp/VERSION" "$D/" || die "copy to SD failed"
    rm -rf "$tmp"
    say "installed $(cat "$D/VERSION") to $D"
    [ $was_running = 1 ] && do_start
    return 0
}

write_launcher() {
    cat > "$LAUNCH" <<'EOF'
#!/bin/sh
# Launcher for Caldera Music Headless on MiSTer (written by caldera_music.sh).
# The rootfs is read-only, so config and cache live on the SD card, not in ~.
D=/media/fat/caldera-music
export LD_LIBRARY_PATH="$D/lib"
export XDG_CACHE_HOME="$D/cache"
exec "$D/bin/caldera-music" --config "$D/config" "$@"
EOF
    chmod +x "$LAUNCH"
}

install_autostart() {
    [ -f "$STARTUP" ] || { say "no $STARTUP; autostart not added"; return; }
    grep -q 'BEGIN CALDERA MUSIC' "$STARTUP" && return
    cat >> "$STARTUP" <<EOF

# BEGIN CALDERA MUSIC (caldera_music.sh)
[ -x $CTL ] && $CTL start >/dev/null 2>&1 &
# END CALDERA MUSIC
EOF
    say "autostart added to $STARTUP"
}

remove_autostart() {
    [ -f "$STARTUP" ] && sed -i '/# BEGIN CALDERA MUSIC/,/# END CALDERA MUSIC/d' "$STARTUP"
}

# Pick the USB DAC. ALSA "default" on MiSTer feeds /dev/MrAudio (the FPGA's own audio
# path, resampled to 16-bit/48 kHz), so we always pin an explicit USB card by name.
#
# plughw, not hw: measured 2026-12-18 by tapping the PCM stream and comparing against the
# source FLACs. On a 32-bit-only DAC (e.g. SMSL SU-1: S32_LE only) with "hw:" Caldera does
# the float->int32 conversion itself, scaling by 2^31-1 with truncation, so every non-zero
# sample loses 1 LSB of 32. With "plughw:" Caldera hands ALSA float and alsa-lib scales by
# 2^31, which is bit-exact for 16- and 24-bit sources (verified 44.1/16, 96/24, 192/24).
# plughw still opens the card at the source rate (no resampling when sampleRate=0).
choose_device() {
    if [ -n "$CALDERA_DEVICE" ]; then DEV=$CALDERA_DEVICE; return; fi
    local ids=() names=() line
    while IFS= read -r line; do
        if [[ "$line" =~ ^\ *[0-9]+\ \[([^\ ]+)\ *\]:\ USB-Audio\ -\ (.*)$ ]]; then
            ids+=("${BASH_REMATCH[1]}"); names+=("${BASH_REMATCH[2]}")
        fi
    done < /proc/asound/cards
    case ${#ids[@]} in
        0) die "no USB audio device found - plug in the DAC and run: $0 device" ;;
        1) DEV="plughw:CARD=${ids[0]},DEV=0"; say "USB DAC: ${names[0]} -> $DEV" ;;
        *) say "USB audio devices:"
           local i; for i in "${!ids[@]}"; do echo "  $((i+1))) ${names[$i]}  (${ids[$i]})"; done
           local n; read -r -p "Choose 1-${#ids[@]}: " n
           [[ "$n" =~ ^[0-9]+$ ]] && (( n >= 1 && n <= ${#ids[@]} )) || die "invalid choice"
           DEV="plughw:CARD=${ids[$((n-1))]},DEV=0" ;;
    esac
}

# Clean-output preferences (the goal: the DAC receives the source samples untouched).
#   sampleRate=0          output at the source rate (default 44100 resamples everything else)
#   loudnessLeveling=no   no per-track gain to -14 LUFS
#   sweetFades=no         no crossfade overlap between tracks
#   masterVolume=100      unity gain (verified bit-exact at 100)
#   channels=0            source channel count
#   audioBufferMs=200     default 50 ms underruns on the Cortex-A9 (XRUNs measured at track
#                         start while the cache writes to the sync-mounted SD); 200 is the
#                         largest value Caldera accepts and gave 0 XRUNs up to 192 kHz.
# Pause/resume/seek fades (75-150 ms) are left on: they only act on user transport commands.
# An existing "hw:CARD=" device is migrated to "plughw:CARD=" (see choose_device).
apply_clean_output() {
    local was_running=0; pidof caldera-music >/dev/null && { was_running=1; do_stop; }
    local dev; dev=$(bin_run --get audio.outputDeviceUid 2>/dev/null)
    [[ "$dev" == hw:CARD=* ]] && dev="plug$dev" && bin_run --set "audio.outputDeviceUid=$dev" >/dev/null
    bin_run --set audio.sampleRate=0 --set audio.channels=0 --set audio.masterVolume=100 \
            --set player.loudnessLeveling=no --set player.sweetFades=no \
            --set audio.audioBufferMs=200 >/dev/null || die "could not apply output settings"
    say "clean output: source rate, no leveling/crossfade, unity volume, 200 ms buffer, $dev"
    [ $was_running = 1 ] && do_start
    return 0
}

has_token() { [ -n "$(bin_run --get plex.token 2>/dev/null)" ]; }

do_login() {
    choose_device
    local was_running=0; pidof caldera-music >/dev/null && { was_running=1; do_stop; }
    say "Sign in: open https://plex.tv/link on your phone/PC and enter the code shown."
    # Caldera's own closing hint is "systemctl --user enable ..." - not applicable here.
    ( set -o pipefail
      "$LAUNCH" --login --player-name "$PLAYER_NAME" --device "$DEV" \
          2> >(grep -v "no version information" >&2) \
          | grep -vE "Start the service with|systemctl" ) \
        || die "login failed"
    [ $was_running = 1 ] && do_start
    return 0
}

do_device() {
    choose_device
    bin_run --set "audio.outputDeviceUid=$DEV" >/dev/null || die "could not set device"
    say "output device set to $DEV"
    pidof caldera-music >/dev/null && { do_stop; do_start; }
    return 0
}

do_install() {
    preflight
    if [ -x "$D/bin/caldera-music" ] && [ "$(cat "$D/VERSION" 2>/dev/null)" = "$PIN_VERSION" ]; then
        say "Caldera Music $PIN_VERSION already installed - repairing launcher/autostart"
    else
        fetch_version "$PIN_VERSION" "$PIN_SHA256"
    fi
    write_launcher
    cp -f "$0" "$CTL" 2>/dev/null && chmod +x "$CTL"
    install_autostart
    if has_token; then
        say "already signed in to Plex"
        [ -n "$CALDERA_DEVICE" ] && do_device
    else
        do_login
    fi
    apply_clean_output
    do_start
    echo
    say "Done. Pick \"$PLAYER_NAME\" as the player in Plexamp."
    do_status
}

do_update() {
    local v=${1:-latest}
    if [ "$v" = latest ]; then
        v=$(curl_get "$REL/latest/latest.json" | sed -n 's/.*"version" *: *"\([^"]*\)".*/\1/p')
        [ -n "$v" ] || die "could not read latest version"
    fi
    [ "$(cat "$D/VERSION" 2>/dev/null)" = "$v" ] && { say "already on $v"; return; }
    if [ "$v" = "$PIN_VERSION" ]; then fetch_version "$v" "$PIN_SHA256"; else fetch_version "$v"; fi
}

do_uninstall() {
    yes_no "Remove Caldera Music, its Plex sign-in, cache and autostart?" || { say "cancelled"; return; }
    do_stop
    remove_autostart
    rm -rf "$D"
    say "removed $D and the autostart entry"
}

case "${1:-install}" in
    install)   do_install ;;
    start)     do_start ;;
    stop)      do_stop ;;
    restart)   do_stop; do_start ;;
    status)    do_status ;;
    login)     do_login ;;
    device)    do_device ;;
    clean)     apply_clean_output ;;
    update)    do_update "$2" ;;
    uninstall) do_uninstall ;;
    *) sed -n '2,20p' "$0"; exit 1 ;;
esac
