#!/bin/sh
# Requires: caldera_music.sh installed, tools/plextest.py copied to /tmp/plextest.py,
# PLEX_SERVER=<your Plex server LAN address> exported, DAC_CARD=<ALSA card id> (default AUDIO).
# runtest.sh RATINGKEY SECONDS BUFFER_MS  -- play one track through a tee in front of the
# real DAC (plug -> file tap -> hw), capture to /media/fat/caldera-music/cap.raw
D=/media/fat/caldera-music
cat > /tmp/.asoundrc <<EOF
pcm.cap {
  type plug
  slave.pcm {
    type file
    file "/media/fat/caldera-music/cap.raw"
    format "raw"
    slave.pcm "hw:CARD=${DAC_CARD:-AUDIO},DEV=0"
  }
}
EOF
p=$(pidof caldera-music); [ -n "$p" ] && kill $p; sleep 2
rm -f $D/cap.raw
LD_LIBRARY_PATH=$D/lib $D/bin/caldera-music --config $D/config --set audio.audioBufferMs=$3 >/dev/null 2>&1
HOME=/tmp setsid nohup $D/caldera-music.sh --device cap > /tmp/caldera-cap.log 2>&1 < /dev/null &
sleep 6
( sleep 6; cat /proc/asound/${DAC_CARD:-AUDIO}/pcm0p/sub0/hw_params > /tmp/hwp.txt; top -b -n1 | grep -E "^CPU|caldera-music" | head -3 > /tmp/top.txt ) &
python3 /tmp/plextest.py play $1 $2 > /tmp/pt.txt 2>&1
sleep 1
p=$(pidof caldera-music); [ -n "$p" ] && kill $p
cat /tmp/pt.txt; echo "-- hw_params"; grep -E "format|rate|buffer_size|period_size" /tmp/hwp.txt; echo "-- top"; cat /tmp/top.txt
echo "-- ALSA"; grep -E "\(ALSA\).*@" /tmp/caldera-cap.log | tail -1
echo "-- xruns: $(grep -c 'pcm_state=XRUN' /tmp/caldera-cap.log)  underflows: $(grep -c underflow /tmp/caldera-cap.log)"
ls -l $D/cap.raw
