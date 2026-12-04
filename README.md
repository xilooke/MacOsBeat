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
- **Bass / Mid / Treble** (`tri_zone`) — three frequency zones.
- **Beat Wave** (`beat_wave`) — a moving color wave that speeds up on kick hits.
- **Beat Drops** (`beat_drops`) — beat-triggered color drops down the key rows.

When audio is silent, the app shows a soft palette animation.

## Color source modes

- **Auto** (`auto`) — song artwork when available, otherwise an audio-derived warm palette.
- **Light Orange & White** (`warm_theme`).
- **Song Album Art** (`album_art`).
- **Warm Audio Spectrum** (`audio_spectrum`).
- **Screen Colors** (`screen_colors`) — samples screen colors; requires Screen Recording permission.
- **Custom Palette** (`custom`) — choose primary, secondary, and accent colors or a preset.

## HID output protocol modes

These are selectable in the hardware diagnostics panel. Device firmware determines which mode works best.

- **Live Per-Key (0x08 Interleaved)** (`live_interleaved`).
- **Live Per-Key (0x08 Planar)** (`live_planar`).
- **Custom Per-Key (0x06 Planar)** (`custom_planar`).
- **Global Static Pulse (0x0A/0x04)** (`global_static`).

## Other controls and layouts

- Spectrum width: **32 bands** or **64 bands**.
- Brightness, beat sensitivity, smoothing, and refresh rate (15–60 FPS).
- Keyboard layout presets: auto-detect, 75%, 65/68-key, TKL 87-key, 96/99-key, and full 100/104-key.
- Hardware test effect, reconnect control, and restore-profile-on-pause/quit toggle.

## Keyboard connection

Live per-key sync requires a compatible USB HID lighting controller connected by USB-C. Bluetooth and 2.4 GHz dongle connections are not used for live streaming. The supported model catalog is in [`SupportedKeyboards.swift`](Sources/KreoCore/SupportedKeyboards.swift); compatibility can vary by model revision and firmware.

Grant **Input Monitoring** permission for USB HID control. **Screen Recording** is needed only for Screen Colors.

## Build and run

Requires macOS 14.2 or later and Swift 5.10 or later.

```bash
./build_app.sh
open build/MacOsBeat.app
```

The build script also installs the app in `/Applications` or `~/Applications` so macOS can keep its Input Monitoring permission.

Run the CLI directly with Swift:

```bash
swift run macos-beat-cli --mode beat_pulse_ripple --color auto
swift run macos-beat-cli --test
```
