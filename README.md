# KreoBeat 1.0.0 — Live Beat & Song Color RGB Sync for Kreo Swarm

Native macOS studio & menu bar app that syncs your **Kreo Swarm (`0x258A:0x010C`)** per-key RGB lighting to live system audio beats and currently playing song colors over USB-C.

## Features

- **Zero-Driver System Audio Capture:** Uses native macOS CoreAudio Process Taps (`AudioHardwareCreateProcessTap`) to capture live music from Apple Music, Spotify, YouTube/browsers, games, or any audio output—no BlackHole or virtual audio cables needed.
- **vDSP Beat & 32/64-Band Frequency Analysis:** Real-time 2048-sample Hann-windowed FFT (`Accelerate`) with sub-bin interpolation, switchable 32 or 64 logarithmic bands, adaptive gain control, spectral-flux kick/beat onset detection, and live BPM tracking.
- **Song Color Extraction:** Automatically reads Now Playing artwork via macOS `MediaRemote` and extracts a vibrant 3-color palette (Primary, Secondary, Accent), smoothly cross-fading on song changes. Falls back to audio-derived synesthesia colors, optional Screen Recording color sampling (`ScreenCaptureKit`), or custom presets.
- **6 Per-Key Visualizers (82 Keys + Knob):**
  - *Beat Pulse & Ripple*
  - *32/64-Band Spectrum*
  - *Song Aura & Flash*
  - *Bass / Mid / Treble*
  - *Beat Wave*
  - *Beat Drops*
- **Non-Destructive Live Streaming:** Uses `0x06 0x08` RAM streaming reports (~11 ms write time) without wearing onboard flash, and saves/restores your keyboard's prior lighting profile on pause or quit.

## Build & Run

```bash
./build_app.sh
open build/KreoBeat.app
```

Or run from Terminal via CLI:

```bash
swift run kreo-beat-cli --mode beat_pulse_ripple --color auto
swift run kreo-beat-cli --test
```

## Notes

- **USB-C Connection:** Live per-key beat sync requires USB-C cable mode (`0x258A:0x010C`). If only the 2.4 GHz wireless dongle (`0x3554:0xFA09`) is connected, the app will prompt you to switch to USB-C.
- **macOS Permissions:** Grant **Input Monitoring** (for raw USB HID lighting control) if prompted, and optionally **Screen Recording** if you switch Color Source to *Screen Colors*.
