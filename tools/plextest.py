# Runs ON the MiSTer, against an installed caldera_music.sh setup.
#   PLEX_SERVER=192.168.x.y python3 plextest.py play RATINGKEY SECONDS
#       create a play queue for one track on your Plex server and start it on the local
#       Caldera player via Plex Companion (localhost:32500), stop after SECONDS
#   PLEX_SERVER=192.168.x.y python3 plextest.py ref PARTKEY OUTFILE BYTES
#       fetch the first BYTES of the original media file (reference for bit-perfect checks)
# The Plex token is read from Caldera's preferences on the device and never printed.
# Find ratingKey / part key with "Get Info -> View XML" in Plex Web.
import json, os, sys, time, urllib.request, urllib.parse, xml.etree.ElementTree as ET
if not os.environ.get("PLEX_SERVER"):
    sys.exit("set PLEX_SERVER to your Plex Media Server's LAN address (host or host:port)")
SRV_HOST, _, _port = os.environ["PLEX_SERVER"].partition(":")
SRV_PORT = int(_port or 32400)
SRV = "http://%s:%d" % (SRV_HOST, SRV_PORT)
TOK = json.load(open("/media/fat/caldera-music/config/preferences.json"))["plex"]["token"]
CID = "mister-plextest"
HDR = {"X-Plex-Client-Identifier": CID, "X-Plex-Token": TOK, "Accept": "application/xml"}

def req(url, method="GET", headers=None, n=None):
    h = dict(HDR); h.update(headers or {})
    r = urllib.request.Request(url, method=method, headers=h)
    return urllib.request.urlopen(r, timeout=30).read() if n is None else urllib.request.urlopen(r, timeout=30).read(n)

cmd = [0]
def companion(path, **q):
    cmd[0] += 1
    q["commandID"] = cmd[0]
    url = "http://127.0.0.1:32500" + path + "?" + urllib.parse.urlencode(q)
    return urllib.request.urlopen(urllib.request.Request(url, headers={"X-Plex-Client-Identifier": CID,
        "X-Plex-Device-Name": "plextest"}), timeout=10).status

if sys.argv[1] == "play":
    rk, secs = sys.argv[2], float(sys.argv[3])
    mid = ET.fromstring(req(SRV + "/identity")).get("machineIdentifier")
    uri = "server://%s/com.plexapp.plugins.library/library/metadata/%s" % (mid, rk)
    pq = ET.fromstring(req(SRV + "/playQueues?" + urllib.parse.urlencode(
        {"type": "audio", "uri": uri, "shuffle": 0, "repeat": 0, "continuous": 0}), method="POST"))
    pqid = pq.get("playQueueID")
    st = companion("/player/playback/playMedia", key="/library/metadata/" + rk, offset=0,
                   machineIdentifier=mid, address=SRV_HOST, port=SRV_PORT, protocol="http",
                   token=TOK, containerKey="/playQueues/%s?own=1" % pqid, type="music")
    print("playMedia", st, "pq", pqid, flush=True)
    time.sleep(secs)
    print("stop", companion("/player/playback/stop", type="music"))
elif sys.argv[1] == "ref":
    part, out, nbytes = sys.argv[2], sys.argv[3], int(sys.argv[4])
    data = req(SRV + part, headers={"Range": "bytes=0-%d" % (nbytes - 1)})
    open(out, "wb").write(data)
    print("ref bytes", len(data))
