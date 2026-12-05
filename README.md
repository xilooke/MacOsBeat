# MacOsBeat 1.0.1

MacOsBeat is a native macOS app and command-line tool for syncing compatible keyboards' per-key RGB lighting to live audio beats and song colors.

## Features

- Captures system audio with native macOS CoreAudio process taps.
- Analyzes beats, BPM, and 32 or 64 logarithmic frequency bands.
- Reads currently playing song artwork for color palettes, with audio, screen, and custom color sources.
- Streams lighting frames over wired USB-C without writing every frame to onboard profile memory.
- Restores the keyboard's previous lighting profile when paused or quit.

## Visualizer modes

- **Beat Pulse & Ripple** (`beat_pulse_ripple`) — beat-triggered rings and pulses.
- **32/64-Band Spectrum** (`spectrum_bars`) — frequency levels across the keyboard.
- **Song Aura & Flash** (`song_aura_flash`) — song colors with beat-driven brightness surges.
- **Screen Ambilight** (`screen_ambilight`) — mirrors live on-screen colors spatially across keys using ScreenCaptureKit and pulses on beats (stays active even when audio is silent).
- **Bass / Mid / Treble** (`tri_zone`) — three frequency zones.
- **Beat Wave** (`beat_wave`) — a moving color wave that speeds up on kick hits.
- **Beat Drops** (`beat_drops`) — beat-triggered color drops down the key rows.

When audio is silent, the app shows a soft light-orange & white animation (or keeps live **Screen Ambilight** / **Screen Colors** active when selected).

## Color source modes

- **Auto** (`auto`) — song artwork when available, otherwise an audio-derived warm palette.
- **Light Orange & White** (`warm_theme`).
- **Song Album Art** (`album_art`).
- **Warm Audio Spectrum** (`audio_spectrum`).
- **Screen Colors** (`screen_colors`) — live `SCStream` ScreenCaptureKit spatial sampler; requires Screen Recording permission.
- **Custom Palette** (`custom`) — choose primary, secondary, and accent colors or a preset.

## HID output protocol modes

These are selectable in the hardware diagnostics panel. MacOsBeat auto-detects `0x06 0x08` vs `0x08 0x0A` headers and `300`/`520`-byte report lengths.

- **Live Per-Key (0x08 Interleaved)** (`live_interleaved`).
- **Live Per-Key (0x08 Planar)** (`live_planar`).
- **Custom Per-Key (0x06 Planar)** (`custom_planar`).
- **Global Static Pulse (0x0A/0x04)** (`global_static`).

## Other controls and layouts

- Spectrum width: **32 bands** or **64 bands**.
- Brightness, beat sensitivity, smoothing, and refresh rate (15–60 FPS).
- Keyboard layout presets: auto-detect (including live hardware `0x06 0x83` keymap query), 75%, 65/68-key, TKL 87-key, 96/99-key, and full 100/104-key.
- Hardware test effect, reconnect control, and restore-profile-on-pause/quit toggle.

## Supported keyboards (USB-C)

Live per-key sync requires a compatible USB HID lighting controller connected via USB-C (Bluetooth and 2.4 GHz dongles do not expose high-speed per-key feature reports). MacOsBeat automatically matches **any BY Tech / SinoWealth (`0x258A`) keyboard** exposing vendor usage page `0xFF00` (`>= 300B` feature reports) as well as non-Apple `0x05AC:0x024F` SinoWealth boards, including:

| Brand | Models | VID:PID | Default Layout | Stream Protocol |
|---|---|---|---|---|
| Kreo | Swarm / Swarm 75 | `0x258A:0x010C` | 75% | `0x06 0x08` |
| AULA | F75, F87 / F87 Pro, F99 / F99 Pro | `0x258A:0x010C` | 75% / TKL / 96% | `0x06 0x08` |
| MCHOSE | X75, G75, K99, G98 | `0x258A:0x010C` | 75% / 96% | `0x06 0x08` |
| LEOBOG | Hi75, K81 | `0x258A:0x010C` | 75% | `0x06 0x08` |
| XINMENG | X75, M71 | `0x258A:0x010C` | 75% / 65% | `0x06 0x08` |
| Portronics / CIY / Terport | Hydra 10, Gas67, Tester84, TR9N | `0x258A:0x010C` | 65% / 75% / 96% | `0x06 0x08` |
| Royal Kludge | RK R75, RK H81, RK R98 | `0x258A:0x0151`, `0x015B`, `0x0102`, `0x0143` | 75% / 96% | `0x06 0x08` |
| Royal Kludge | RK G68 | `0x258A:0x0049` | 65% / 68-Key | `0x08 0x0A` |
| Kzzi | K75, K75 Pro, K75 Lite | `0x258A:0x0112`, `0x0149`, `0x01B0` | 75% | `0x06 0x08` |
| TOGAR / WL68 | T9, WL68 | `0x258A:0x013D`, `0x0049` | 75% / 65% | `0x06 0x08` |
| DK / Machenike / ThundeRobot | DK68, DK75, K500, KL3089 | `0x258A:0x0049` | 65% / 68-Key | `0x08 0x0A` |
| ColorReco / ForgeAnt | C068 / G68 | `0x258A:0x0124` | 65% / 68-Key | `0x08 0x0A` |
| Monka / DK | A87, DK100 (non-Apple `0xFF00`) | `0x05AC:0x024F` | TKL / 100% | `0x06 0x08` |

See [`SupportedKeyboards.swift`](Sources/KreoCore/SupportedKeyboards.swift) for detection logic; compatibility can vary by hardware revision and firmware.

Grant **Input Monitoring** permission for USB HID control, and **Screen Recording** permission when using Screen Colors / Screen Ambilight.

## Build and run

Requires macOS 14.2 or later and Swift 5.10 or later.

```bash
swift test
./build_app.sh
open /Applications/MacOsBeat.app
```

The build script also installs the app in `/Applications` or `~/Applications` so macOS TCC preserves its Input Monitoring and Screen Recording permissions across launches.

Run the CLI directly with Swift:

```bash
swift run macos-beat-cli --probe
swift run macos-beat-cli --mode spectrum_bars --bands 64 --color auto
swift run macos-beat-cli --mode screen_ambilight --color screen_colors
swift run macos-beat-cli --test
```
