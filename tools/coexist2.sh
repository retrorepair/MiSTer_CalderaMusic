#!/bin/bash
# Requires: caldera_music.sh installed, tools/plextest.py copied to /tmp/plextest.py,
# PLEX_SERVER=<your Plex server LAN address> exported, DAC_CARD=<ALSA card id> (default AUDIO).
# coexist2.sh RATINGKEY : Caldera playback alongside z486voodoo (launched by its own scripts)
# and an N64 game. Per phase: per-CPU busy %, caldera / MiSTer main / z486 guest CPU %
# (100 % = one core), XRUN + underflow counts from caldera's log, DAC rate.
LOG=/tmp/caldera-music.log
OUT=/tmp/coexist2.txt
HZ=$(getconf CLK_TCK 2>/dev/null || echo 100)

cpus() { awk '/^cpu[01] /{printf "%d %d ", $2+$3+$4+$5+$6+$7+$8, $5+$6}' /proc/stat; }
ptime() { [ -n "$1" ] && [ -r /proc/$1/stat ] && awk '{print $14+$15}' /proc/$1/stat || echo 0; }
mainpid() { for p in /proc/[0-9]*; do case "$(readlink $p/exe 2>/dev/null)" in /media/fat/MiSTer*) echo ${p#/proc/}; return;; esac; done; }
guestpid() { pidof pc_runtime | awk '{print $1}'; }
cnt() { grep -c "$1" $LOG; }

measure() {  # measure LABEL SECONDS
    local cp=$(pidof caldera-music) mp=$(mainpid) gp=$(guestpid)
    local a=($(cpus)) c0=$(ptime $cp) m0=$(ptime $mp) g0=$(ptime $gp) x0=$(cnt pcm_state=XRUN) u0=$(cnt underflow)
    sleep $2
    local b=($(cpus))
    local d0=$(( b[0]-a[0] )) i0=$(( b[1]-a[1] )) d1=$(( b[2]-a[2] )) i1=$(( b[3]-a[3] ))
    printf "%-16s cpu0=%3d%% cpu1=%3d%%  caldera=%3d%%  main=%3d%%  z486=%3d%%  xruns=%d  underflows=%d  rate=%s\n" \
        "$1" $(( 100*(d0-i0)/d0 )) $(( 100*(d1-i1)/d1 )) \
        $(( 100*($(ptime $cp)-c0)/(HZ*$2) )) $(( 100*($(ptime $mp)-m0)/(HZ*$2) )) \
        $(( 100*($(ptime $gp)-g0)/(HZ*$2) )) $(( $(cnt pcm_state=XRUN)-x0 )) $(( $(cnt underflow)-u0 )) \
        "$(awk '/^rate/{print $2}' /proc/asound/${DAC_CARD:-AUDIO}/pcm0p/sub0/hw_params 2>/dev/null)" >> $OUT
}

: > $OUT
python3 /tmp/plextest.py play $1 470 > /tmp/coexist-play.txt 2>&1 &
sleep 8
measure menu 20

echo "--- launching z486voodoo (its own Scripts entry)" >> $OUT
bash /media/fat/Scripts/z486Voodoo.sh > /tmp/z486-launch.txt 2>&1
for i in 1 2 3 4 5 6; do
    measure "z486 +$((i*20))s[$(python3 -c "import json;print(json.load(open('/media/fat/z486voodoo/native/launcher_status.json'))['stage'])")]" 20
done
echo "--- stopping z486voodoo (its own Stop script)" >> $OUT
bash /media/fat/Scripts/z486Voodoo_Stop.sh > /tmp/z486-stop.txt 2>&1
for i in $(seq 1 30); do
    [ "$(python3 -c "import json;print(json.load(open('/media/fat/z486voodoo/native/launcher_status.json'))['stage'])")" = menu ] && break; sleep 1
done
sleep 5
measure menu-after-z486 15

cat > /tmp/n64test.mgl <<'EOF'
<mistergamedescription>
	<rbf>_Console/N64_20260726</rbf>
	<file delay="2" type="f" index="1" path="/media/fat/games/N64/1 US - A-M/Mario Kart 64 (USA).z64"/>
</mistergamedescription>
EOF
echo "load_core /tmp/n64test.mgl" > /dev/MiSTer_cmd
sleep 10
measure "N64 $(cat /tmp/CORENAME)" 20
measure "N64 $(cat /tmp/CORENAME)" 20
echo "load_core /media/fat/menu.rbf" > /dev/MiSTer_cmd
sleep 6
measure "menu-end $(cat /tmp/CORENAME)" 10
python3 -c "import urllib.request as u;u.urlopen(u.Request('http://127.0.0.1:32500/player/playback/stop?commandID=99&type=music',headers={'X-Plex-Client-Identifier':'coexist'}),timeout=5)" 2>/dev/null
echo DONE >> $OUT
