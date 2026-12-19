# Evidence

Everything below was measured on one physical device by the author. Numbers are observations, not estimates; where a figure is inferred it is labelled.

## Test bed

| Item | Value |
|---|---|
| Device | Redmi K70 (`23117RK66C`) |
| ROM | HyperOS 3, Android 16 |
| Termux | F-Droid build, `termux-api` + Termux:API APK from the same source |
| Observation window | 207 s per scenario, sampled every 2 s |
| Freeze verdict | `/proc/<pid>/wchan` contains `do_freezer_trap` on every thread |

Scenario shape: Termux kept `sshd` running, screen off, battery policy *Unrestricted*, observation done from a second machine over the LAN (TCP handshake every 2 s). "Alive" means the sshd port answered for the whole window.

## Results

| # | Attempt | Verdict | Time to freeze |
|---|---|---|---|
| 1 | Baseline, nothing extra | FROZEN | immediate |
| 2 | `termux-wake-lock` held | FROZEN | immediate |
| 3 | Real foreground service via `am start-foreground-service` | FROZEN | immediate |
| 4 | Battery optimisation whitelist (Doze exemption) | FROZEN | immediate |
| 5 | Standby bucket forced to `active` | FROZEN | immediate |
| 6 | Media playback started, then **paused** | FROZEN | ~33 s |
| 7 | Media playback **actively playing** a local silent file | ALIVE | never (207 s) |
| 8 | Playback + synthetic wake key every 20 s | ALIVE | never (207 s) |

Row 6 vs 7 is the whole point of this project: a paused stream does not keep you out of the freezer, a playing one does. Row 8 shows the wake key was redundant once audio was playing.

## Secondary measurements

- **Replay gap.** Looping the silent file back-to-back produced a gap of ≤ 4 s between tracks (one poll interval + player restart). Since freezing a playing process takes ~33 s, the gap never leaves the process freezeable long enough.
- **`Status` is a liar.** After the file ends, `termux-media-player info` keeps reporting `Status: Playing` with `Current Position` parked at the end of the track. Any implementation that trusts `Status` will silently stop refreshing and get frozen. This project samples the position instead.
- **`oom_score_adj`.** A backgrounded Termux process sat above 900; forcing anything below that threshold was not achievable without a real playing AudioTrack, which is why the classic "just whitelist it" advice fails on this ROM.
- **Notification/audio-focus.** Driven through `termux-media-player`, the stream does not take audio focus away from music or calls (INFP: no `MOOI/AS` hijack observed), so keeping Termux alive does not mean silencing the phone.

## Caveats (read these before quoting the table)

1. **Single device, single ROM.** Android's freezer policy is OEM-specific. Row 1–8 may differ entirely on AOSP, Samsung One UI, or ColorOS. Re-run the "Verify it yourself" steps from the README.
2. The measurements came from the author's private pre-release script. `bin/keepalive` in this repo is a rewrite of the same mechanism (same player, same silent-WAV generation, same position-stall rule) and passes the offline suite, but the exact 207 s numbers above were not re-run against this specific revision.
3. "Freeze" here means the cgroup freezer, not OOM kill and not Force stop. This tool addresses only the freezer.
4. Battery numbers are qualitative: an 8 kHz mono 16-bit silence over a normal media session, i.e. a rounding error next to the screen. No µAh figure is claimed because none was measured.
