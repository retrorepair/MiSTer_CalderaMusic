# MiSTer_CalderaMusic

Turn your **MiSTer FPGA** into a **bit-perfect Plex music player** with its own **USB DAC**,
running on the MiSTer's ARM side **alongside your FPGA cores**.

It installs [Caldera Music Headless](https://caldera.homes/music/headless/) — the headless
Plex player from the creator of Plexamp, and the replacement for Plexamp Headless — and
configures it for the MiSTer. It then shows up in Plexamp (or any Plex controller) as a
normal player. Music goes out of your USB DAC, while cores keep using the MiSTer's normal
HDMI / analogue / optical audio.

```
Plexamp on your phone ──(Plex Companion)──► MiSTer ARM: Caldera Music ──ALSA──► USB DAC ──► amp
                                            MiSTer FPGA: any core ─────────────► HDMI / analogue / optical
```

> Unofficial. This project is an installer/integration for MiSTer; it is not affiliated with
> Plex or the Caldera Music developer. Caldera Music itself is downloaded from its official
> release server at install time and is not redistributed here.

---

## Features

- **One script, no image changes.** Everything lives on the SD card (`/media/fat`). It
  never touches `linux.img` or the MiSTer binary, and it is started from
  `linux/user-startup.sh`. No Docker, Node.js or systemd needed.
- **Bit-perfect output, verified.** The samples reaching the DAC were captured and compared
  against the source FLACs: they are **bit-identical** at 44.1 kHz/16-bit, 96 kHz/24-bit and
  192 kHz/24-bit, with the DAC running at the source's native rate (no resampling).
- **Separate audio path.** It plays to a USB DAC by its ALSA card name, so the core's audio
  outputs are untouched. It refuses to use ALSA `default`, which on MiSTer is the FPGA's own
  audio path, resampled to 16-bit/48 kHz.
- **Runs alongside cores.** It was tested with no audio dropouts while switching through
  Menu, SNES, PSX, Saturn and Neo Geo CD (CHD), ao486, N64, and the ARM-heavy z486voodoo
  hybrid PC (see [Test results](#test-results)).
- **Light.** ~15–30 MB RAM. Decoding 96/24 FLAC takes about 12 % of one Cortex-A9 core.
- **Headless sign-in.** Sign in by entering a short code at plex.tv/link; no browser is
  needed on the MiSTer.
- **Auto-start and self-healing.** It starts at boot and a supervisor restarts the player if
  it ever exits. At boot it waits for the clock to sync before starting, because the MiSTer
  boots at 1970 and plex.tv's TLS check would otherwise fail.
- **Pinned, checksummed install.** It installs a known-good Caldera build (1.1.0, verified
  by SHA-256). `update latest` is opt-in. There is no background auto-update.
- **DAC auto-detect.** It picks the USB audio device automatically, or offers a menu if
  there are several.
- **Clean uninstall.** `uninstall` removes its folder and only its own block in
  `user-startup.sh`.

## Requirements

- MiSTer (DE10-Nano) on a current MiSTer Linux. The script checks for armv7l, glibc ≥ 2.30,
  libasound, libstdc++ and zlib; a stock MiSTer has all of them (glibc 2.31).
- A **USB DAC** (USB Audio Class; built-in `snd-usb-audio` in the stock MiSTer kernel).
  Developed and verified with an **SMSL SU-1** (XMOS XU-316 / AK4493S).
- Network access to a **Plex Media Server** and a Plex account. Check Caldera's own site
  for its current account requirements.
- A Plex controller: Plexamp, or anything that can cast to a Plex player.

## Install

On the MiSTer (SSH, or the console with F9):

```sh
curl -fsSL --cacert /etc/ssl/certs/cacert.pem \
  -o /media/fat/Scripts/caldera_music.sh \
  https://raw.githubusercontent.com/retrorepair/MiSTer_CalderaMusic/main/caldera_music.sh
chmod +x /media/fat/Scripts/caldera_music.sh
/media/fat/Scripts/caldera_music.sh
```

`--cacert` is needed because MiSTer's `curl` has no default CA path.

You can also copy `caldera_music.sh` to `/media/fat/Scripts/` on the SD card and run
**caldera_music** from the MiSTer **Scripts** menu.

The installer:

1. Checks the system.
2. Downloads Caldera Music 1.1.0 (armv7) and verifies its SHA-256.
3. Installs it to `/media/fat/caldera-music`.
4. Adds the autostart block to `user-startup.sh`.
5. Detects your USB DAC.
6. Shows a code: enter it at **https://plex.tv/link**.
7. Applies the bit-perfect settings and starts the player.

Then pick **MiSTer** as the player in Plexamp.

Running the script again is safe: it repairs an existing install without signing in again.

## Usage

```
caldera_music.sh                 install / repair (interactive), then start
caldera_music.sh start|stop|restart
caldera_music.sh status          version, PID, RAM, device, player name, live DAC hw_params
caldera_music.sh login           sign in to Plex again
caldera_music.sh device          re-pick the USB DAC
caldera_music.sh clean           re-apply the bit-perfect output settings
caldera_music.sh update [VERSION|latest]
caldera_music.sh uninstall
```

Environment overrides:

| Variable | Meaning |
|---|---|
| `CALDERA_PLAYER_NAME` | Name shown in Plex (default `MiSTer`) |
| `CALDERA_DEVICE` | ALSA device to use instead of auto-detect, e.g. `plughw:CARD=AUDIO,DEV=0` |
| `CALDERA_YES=1` | Answer yes to prompts (e.g. for `uninstall`) |

Logs: `/tmp/caldera-music.log` (stdout) and `/media/fat/caldera-music/config/Caldera Music.log`.

## Bit-perfect output: what the installer sets and why

| Setting | Value | Why |
|---|---|---|
| Output device | `plughw:CARD=<dac>,DEV=0` | see below |
| `audio.sampleRate` | `0` | Play at the source rate. Caldera's default (44100) resamples everything else |
| `audio.channels` | `0` | Source channel count |
| `audio.masterVolume` | `100` | Unity gain. Set the level on your amp |
| `player.loudnessLeveling` | `no` | No per-track gain to −14 LUFS |
| `player.sweetFades` | `no` | No crossfade overlap between tracks |
| `audio.audioBufferMs` | `200` | The default 50 ms underruns on the Cortex-A9 (12.5 ms dropouts at track start); 200 ms (Caldera's maximum) gave zero underruns up to 192 kHz |

Caldera's short fades on pause, resume and seek (75–150 ms) are left on. They only act on
your own transport commands and prevent clicks.

**Why `plughw` and not `hw`:** many USB DACs, including the SU-1, accept only 32-bit
samples (S32_LE). On a raw `hw:` device Caldera converts its float samples to 32-bit
integers itself. It scales by 2³¹−1 and truncates, so every non-zero sample loses 1 LSB of
32 (−186 dBFS). That is inaudible, but it is not bit-perfect. On `plughw:`, Caldera hands
ALSA float and alsa-lib scales by exactly 2³¹, which reproduces 16- and 24-bit sources
exactly. `plughw` still opens the DAC at the source rate, so nothing is resampled.

If you move the volume below 100 in your controller, the output is (by definition) no longer
bit-perfect. Run `caldera_music.sh clean` to restore all the settings above.

## Test results

All tests ran on a DE10-Nano with stock MiSTer Linux (kernel 6.18, glibc 2.31) and an SMSL
SU-1 behind a USB hub. The method and tools are in [`tools/`](tools).

**Bit-perfect.** For each source, the PCM sent to the DAC was tapped with an ALSA `file`
plugin and compared, per 0.5 s window, with the source FLAC decoded by ffmpeg:

| Source | DAC rate | Result |
|---|---|---|
| FLAC 44.1 kHz / 16-bit | 44100 | bit-identical, 0 dropouts |
| FLAC 96 kHz / 24-bit | 96000 | bit-identical, 0 dropouts |
| FLAC 192 kHz / 24-bit | 192000 | bit-identical, 0 dropouts |

**Alongside cores.** A 96/24 FLAC played while the cores below were loaded. CPU figures are
percent of one core (the MiSTer main process normally uses about one core by itself):

| Core | Caldera CPU | ALSA underruns | Buffer underflows |
|---|---|---|---|
| Menu, SNES | 12 % (45 % while caching a new track) | 0 | 0 |
| PSX, Saturn, Neo Geo CD (CHD) | 12–43 % | 0 | 0 |
| ao486 | 12 % | 0 | 0 |
| N64 | 12 % | 0 | 0 |
| z486voodoo (ARM dynarec guest at ~130 % of a core) | 12–13 % | 0 | 0 |

These tests measured the music side. Whether a given core's own audio or video is affected
while music plays is still being checked core by core; reports are welcome.

## How it works

- **Caldera Music Headless** is a native ARMv7 (hard-float, NEON) binary that ships with its
  own FFmpeg libraries, curl and OpenSSL. It only needs glibc, libstdc++, libasound and
  zlib from the system, and MiSTer Linux has them all.
- The MiSTer root filesystem is read-only, so the launcher (`caldera-music.sh`) points the
  config (`--config`) and cache (`XDG_CACHE_HOME`) at the SD card.
- Caldera's own installer requires systemd. MiSTer uses BusyBox init, so this script runs
  the player under a small supervisor loop started from `user-startup.sh`.
- The player advertises itself through Plex Companion (HTTP 32500, GDM UDP 32412) and
  registers with plex.tv, so it appears in Plexamp like any other player.

### Files

```
/media/fat/Scripts/caldera_music.sh      this script (Scripts menu entry)
/media/fat/caldera-music/
    bin/, lib/, VERSION                  Caldera Music (downloaded at install)
    caldera-music.sh                     launcher (LD_LIBRARY_PATH, config + cache on SD)
    caldera-ctl.sh                       copy of the script used at boot
    config/preferences.json              settings + Plex sign-in token (keep private)
    cache/                               streamed audio / artwork cache
/media/fat/linux/user-startup.sh         gets a "BEGIN/END CALDERA MUSIC" block
```

## Troubleshooting

- **No sound, but `status` shows the DAC open** (`format: S32_LE`, `rate: …`): check the
  amp input and the DAC's own input selection first.
- **"no USB audio device found":** check `cat /proc/asound/cards`. The DAC must appear
  as `USB-Audio`. Then run `caldera_music.sh device`.
- **Player not visible in Plexamp after a reboot:** give it up to a minute after boot,
  because it waits for NTP. Look for `Registered with plex.tv` in `/tmp/caldera-music.log`.
- **Warning `libasound.so.2: no version information available`:** harmless. MiSTer's
  alsa-lib is built without symbol versioning.
- **Dropouts:** check `grep -c pcm_state=XRUN /tmp/caldera-music.log` and run
  `caldera_music.sh clean` to restore the 200 ms buffer.

## Test tools (`tools/`)

These scripts run on the MiSTer and verify bit-perfect output and coexistence on your own
setup. They need `tools/plextest.py` copied to `/tmp/plextest.py`, plus
`PLEX_SERVER=<your server's LAN address>` and `DAC_CARD=<ALSA card id>` (default `AUDIO`).

| File | Purpose |
|---|---|
| `plextest.py` | Starts a given track on the local player through Plex Companion. Can also fetch the first bytes of the original media file as a reference |
| `runtest.sh` | Plays a track through an ALSA tap in front of the real DAC and captures the exact PCM |
| `bpwin.py`, `bpcompare.py` | (PC side, Python + NumPy) Compare a capture with an ffmpeg `s32le` decode of the source, window by window |
| `coexist.sh`, `coexist2.sh` | Play a track while switching cores with `load_core` and log CPU, underruns and DAC rate per phase. Edit the phase list to match the cores and games on your SD card |

## Credits

- [Caldera Music](https://caldera.homes/music/headless/) by the creator of Plexamp.
- The [MiSTer FPGA](https://github.com/MiSTer-devel) project.
- The [mister_plex](https://github.com/mrchrisster/mister_plex) scripts, reviewed while
  designing this project. They are a video launcher that takes over the MiSTer; this
  project takes the opposite approach and runs as a background service.
