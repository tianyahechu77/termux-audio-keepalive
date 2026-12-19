# Changelog

All notable changes. Versions follow [SemVer](https://semver.org/).

## [1.0.0] - 2026-12-19

First public release.

- `keepalive start [DUR]` — detached replay loop of a silent WAV, optional deadline (`30m`, `45s`, `2h`).
- `keepalive auto` — on-demand mode: plays only while a `--need` shell command succeeds, or a `--state-url` reports `"playing": true`; exits after an idle timeout.
- `keepalive probe [PID]` — reads `/proc/<pid>/wchan` across all threads and reports `FROZEN` / `ALIVE` / `UNKNOWN` (exit 2/0/3).
- `keepalive gen-audio` — writes a silent 8 kHz mono PCM WAV using only shell builtins and `head -c`, so no python/sox/ffmpeg is required on the phone.
- Position-stall detection: `termux-media-player` never reports a stopped status when a track ends, so completion is detected from `Current Position`.
- Offline test suite (22 assertions) with a mock player that mimics the "Status stays Playing" behaviour: `bash tests/run_tests.sh` (no device needed).
- CI: GitHub Actions workflow (`.github/workflows/tests.yml`) runs the offline suite on every push and pull request.
- Evidence write-up in `docs/EVIDENCE.md`: what fails, what works, and the caveats.

### Known limitations

- No protection against Force stop or reboot.
- On-device numbers in `docs/EVIDENCE.md` predate this rewrite of `bin/keepalive`; the rewrite is covered by the offline suite only.
- A few OEM ROMs freeze audio playback too; `keepalive probe` will show that honestly rather than pretend the tool works.
