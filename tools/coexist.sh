#!/bin/bash
# Requires: caldera_music.sh installed, tools/plextest.py copied to /tmp/plextest.py,
# PLEX_SERVER=<your Plex server LAN address> exported, DAC_CARD=<ALSA card id> (default AUDIO).
# coexist.sh RATINGKEY : play a track via Caldera and step through cores, measuring per phase:
# total CPU busy %, caldera CPU %, MiSTer main CPU %, XRUN / underflow counts in caldera's log.
LOG=/tmp/caldera-music.log
OUT=/tmp/coexist.txt
HZ=$(getconf CLK_TCK 2>/dev/null || echo 100)

cpu_tot() { awk '/^cpu /{print $2+$3+$4+$5+$6+$7+$8, $5+$6}' /proc/stat; }   # total idle+iowait
ptime() { [ -n "$1" ] && [ -r /proc/$1/stat ] && awk '{print $14+$15}' /proc/$1/stat || echo 0; }
cnt() { grep -c "$1" $LOG; }

: > $OUT
python3 /tmp/plextest.py play $1 260 > /tmp/coexist-play.txt 2>&1 &
sleep 8

phase() {  # phase LABEL TARGET SECONDS
    [ -n "$2" ] && echo "load_core $2" > /dev/MiSTer_cmd
    sleep 8   # let the core load / disc spin up before measuring
    local cp=$(pidof caldera-music) mp=$(pidof MiSTer | awk '{print $1}')
    [ -z "$mp" ] && mp=$(ps | awk '/\/media\/fat\/MiSTer/ && !/awk/{print $1; exit}')
    set -- "$1" "$2" "$3" $(cpu_tot) $(ptime $cp) $(ptime $mp) $(cnt pcm_state=XRUN) $(cnt underflow)
    local lbl=$1 secs=$3 t0=$4 i0=$5 c0=$6 m0=$7 x0=$8 u0=$9
    sleep $secs
    set -- $(cpu_tot) $(ptime $cp) $(ptime $mp) $(cnt pcm_state=XRUN) $(cnt underflow)
    local dt=$(( $1 - t0 )) di=$(( $2 - i0 ))
    printf "%-14s busy=%3d%%  caldera=%3d%%  main=%3d%%  xruns=%d  underflows=%d  rate=%s\n" \
        "$lbl" $(( 100 * (dt - di) / dt )) $(( 100 * ($3 - c0) / (HZ * secs) )) \
        $(( 100 * ($4 - m0) / (HZ * secs) )) $(( $5 - x0 )) $(( $6 - u0 )) \
        "$(awk '/^rate/{print $2}' /proc/asound/${DAC_CARD:-AUDIO}/pcm0p/sub0/hw_params 2>/dev/null)" >> $OUT
}

phase menu      /media/fat/menu.rbf                    20
phase SNES      /media/fat/_Console/SNES_20260823.rbf  20
phase PSX-CHD   /media/fat/_psx_test.mgl               25
phase Saturn-CHD /media/fat/_saturn_test.mgl           25
phase NeoGeoCD  /media/fat/_ng_test.mgl                25
phase ao486     /media/fat/_Computer/ao486_20260603.rbf 25
phase menu-end  /media/fat/menu.rbf                    15
echo DONE >> $OUT
