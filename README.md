# termux-audio-keepalive


[![tests](https://github.com/tianyahechu77/termux-audio-keepalive/actions/workflows/tests.yml/badge.svg)](https://github.com/tianyahechu77/termux-audio-keepalive/actions/workflows/tests.yml)
**English** | [简体中文](README.zh-CN.md)

Keep Termux alive in the background on aggressive Android ROMs by holding a **silent audio stream**. No root, no foreground-service tricks, no wake-lock hacks.

```
keepalive --need 'ss -ltn | grep -q ":8022 "'   # keep sshd reachable
keepalive start 30m                             # just stay alive for 30 min
keepalive probe 12345                           # is that process frozen right now?
```

## The problem

On ROMs like HyperOS / MIUI / ColorOS / EMUI, a Termux process that is not in the foreground lands in the *background* oom bucket (`oom_score_adj > 900`). Everything in that bucket gets frozen by the **cgroup freezer**: the process is not killed, it simply stops being scheduled.

Symptoms:

- `ssh` connects but dies with `Connection timed out during banner exchange`
- a server you started on the phone is unreachable while the screen is off, and works again 5–20 s after you unlock
- `sshd` PID is still there in `ps` — nothing was killed, the process is just frozen
- logs stop for hours, then resume

## What does *not* work

All of these were measured on the same device, same conditions. 207 s of observation each:

| Attempt | Result |
|---|---|
| Nothing (baseline) | frozen immediately |
| `termux-wake-lock` | frozen anyway |
| Real foreground service (`am start-foreground-service`) | frozen anyway |
| Battery optimisation whitelist / Doze exemption | frozen anyway |
| Standby bucket `active` | frozen anyway |
| **Paused** media playback | frozen after 33 s |
| **Playing** a local silent audio file | **alive, full 207 s** |
| Audio playing + a wake key every 20 s | alive (redundant) |

The insight in one line: **it is the playing AudioTrack that exempts you, not "having audio"**. Pausing is the classic mistake — the process looks busy, and gets frozen anyway.

Controller data point: `/proc/<pid>/wchan` shows `do_freezer_trap` on a frozen process. That is what `keepalive probe` reads.

## How it works

1. Generates a silent PCM WAV with pure shell (`keepalive gen-audio`) — no python, no sox, no ffmpeg.
2. Plays it in a detached loop through `termux-media-player` (Termux:API), which keeps a real `AudioTrack` open.
3. Detects "track finished" by watching `Current Position` for a stall.
4. Replays, forever, or until a time deadline / idle deadline.

Two pitfalls baked into the implementation, both learned the hard way:

- **`Status: Playing` never goes false.** When the file ends, `termux-media-player info` still reports `Playing`, with the position parked at the end. Only the position tells the truth.
- **The time deadline must be checked inside the inner poll loop**, otherwise `keepalive start 1m` overshoots by a whole track length.

`termux-media-player` **does not request audio focus** — `MediaPlayerAPI.java` in `termux-api` never calls `requestAudioFocus`, it just uses a default `MediaPlayer`. So it will not pause your music by itself. It does play on the default `STREAM_MUSIC` at volume 1.0, so it can mix with existing playback, and on Bluetooth it may steer A2DP routing (neither is verified per device). Inter-loop gaps are ~1 poll interval (`KEEPALIVE_POLL`, default 2 s) — far inside the 33 s freeze window measured above, so replay never opens the door.

## Related work

**This technique is not original to this project.** Using a silent audio stream to keep a process out of Android's cached-app freezer is an established keep-alive trick. Public, datable traces:

| Date | Source | Approach |
|---|---|---|
| 2026-01-03 | [Taming HyperOS 3: keeping Termux SSH alive on Android 16](https://www.cnblogs.com/zjw-blog/p/19433176) | loops a 65 s silent AMR through `termux-media-player` plus `termux-wake-lock` — closest to this project |
| 2026-04-12 | [NoSleep-Termux](https://github.com/mrx7014/NoSleep-Termux) | a `sox`-generated `-120dB` sine tone on a loop, no Termux:API |
| ~2026-05 | [KeepLiveS](https://github.com/gwb1/KeepLiveS) | catalogs "silent audio keep-alive (1 s silent WAV at zero volume)" as a standard strategy of commercial apps, so the trick predates 2026 |
| 2026-11-17 | [termux-sleepless](https://github.com/nexw/termux-sleepless) | another small take on the same idea |

What this project adds: pure-shell WAV generation (no external binaries), stall-based `Current Position` detection instead of a fixed `sleep`, track-duration and idle deadlines, and 22 assertions behind CI.

On mechanism, the blog above attributes it to *winning audio focus*. That explanation is inaccurate: [`MediaPlayerAPI.java`](https://github.com/termux/termux-api/blob/master/app/src/main/java/com/termux/api/apis/MediaPlayerAPI.java) never calls `requestAudioFocus`, it just uses a default `MediaPlayer`. What most likely matters is having an **active audio playback configuration** (`AudioPlaybackConfiguration`) in the STARTED state, which makes the process user-perceptible to the system — not audio focus. That part is inference; the official docs never say it.

## Install

Requires Termux + **Termux:API** (from the *same* source as Termux — F-Droid with F-Droid, GitHub with GitHub, Play Store with Play Store):

```bash
pkg install termux-api     # and install the Termux:API APK
git clone https://github.com/tianyahechu77/termux-audio-keepalive
cd termux-audio-keepalive
bash install.sh
```

Then set Termux's battery policy to **Unrestricted** in Android settings. That is a prerequisite, not a substitute — the audio stream is what stops the freezer.

## Usage

```bash
keepalive start              # keep alive until stopped
keepalive start 30m          # auto-stop after 30 minutes (also: 45s, 2h, 90 = minutes)
keepalive stop
keepalive status             # includes a freeze verdict
keepalive probe [PID]        # FROZEN / ALIVE / UNKNOWN, exit 2/0/3
keepalive gen-audio [SECS]   # regenerate the silent file (default 120 s)
```

### On-demand mode

Do not burn battery keeping the phone awake for nothing. Give `auto` a judge and it plays only while that judge says "business is running", then exits after an idle timeout:

```bash
# a port is open
keepalive auto --idle 180 --need 'ss -ltn | grep -q ":8022 "'
# an HTTP endpoint reports playing
keepalive auto --idle 300 --state-url http://127.0.0.1:8080/api/state
```

A `--state-url` response containing `"playing": true` means "keep going".

### Environment

| Variable | Default | Meaning |
|---|---|---|
| `KEEPALIVE_AUDIO` | `~/.termux/keepalive_silence.wav` | silent file; drop in your own silent AMR if you prefer |
| `KEEPALIVE_IDLE` | `180` | `auto` idle timeout (s) |
| `KEEPALIVE_POLL` | `2` | position poll interval (s) |
| `KEEPALIVE_LOG` | `~/.keepalive.log` | log file |
| `KEEPALIVE_HOME` | `~/.termux` | where the generated file lands |

## What it does not do

- Does not survive **Force stop** or a reboot (nothing does).
- Does not help if the ROM kills audio apps too — a few Chinese OEM builds do; then use `keepalive probe` to confirm before blaming this tool.
- Does not need root, but `probe` on a *different* app's PID needs `root`/`run-as`.
- Does not itself consume meaningful battery: it is an 8 kHz mono silence, not sound.

## Verify it yourself

The only real test is on your own ROM:

```bash
keepalive start
# press Home, keep the screen off for 2 minutes, then from another machine:
ssh <phone-ip> -p 8022 'echo alive'
```

And to prove the mechanism rather than a lucky cache:

```bash
keepalive stop
sleep 240                      # give the freezer time to grab you
keepalive probe <sshd-pid>     # expected: FROZEN
keepalive start
sleep 30
keepalive probe <sshd-pid>     # expected: ALIVE
```

## Tests

Logic is covered by an offline suite with a mock player that reproduces the "Status stays Playing forever" behaviour:

```bash
bash tests/run_tests.sh        # 22 checks, no device needed
```

## Notes for other ROMs

Reported to matter on HyperOS/MIUI with Android 14–16. Generic AOSP is usually friendlier to Termux (there is no per-uid freezer for cached apps the same way), but the A/B test above is machine-specific: re-run the "Verify it yourself" steps, do not take the table as universal.

## License

MIT — see [LICENSE](LICENSE).
