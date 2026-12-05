import AppKit
import AudioEngine
import ColorEngine
import KreoCore
import SwiftUI
import Visualizers

struct ContentView: View {
    @ObservedObject var coordinator: SyncCoordinator
    @State private var showHardwareDrawer = false
    @State private var showSupportedKeyboards = false

    // Warm light orange & white palette tokens
    private let accentOrange = Color(red: 0.98, green: 0.51, blue: 0.20)     // #FA8233
    private let lightOrange = Color(red: 1.00, green: 0.70, blue: 0.45)      // #FFB373
    private let softPeachFill = Color(red: 1.00, green: 0.945, blue: 0.895)  // #FFF1E4
    private let cardBorder = Color(red: 0.93, green: 0.85, blue: 0.78)
    private let inkPrimary = Color(red: 0.14, green: 0.11, blue: 0.09)
    private let inkSecondary = Color(red: 0.47, green: 0.40, blue: 0.36)

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                headerBar
                if case .permissionDenied = coordinator.connectionState {
                    permissionBanner
                }
                if (coordinator.colorSource == .screenColors || coordinator.visualizerMode == .screenAmbilight),
                   case .denied(let msg) = coordinator.screenAccessStatus {
                    screenPermissionBanner(message: msg)
                }
                nowPlayingAndMeterCard
                keyboardSection
                controlsGrid
                if showHardwareDrawer {
                    hardwareDrawer
                }
            }
            .padding(20)
        }
        .frame(minWidth: 780, minHeight: 680)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 1.00, green: 0.992, blue: 0.984),
                    Color(red: 1.00, green: 0.958, blue: 0.918)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .preferredColorScheme(.light)
        .sheet(isPresented: $showSupportedKeyboards) {
            supportedKeyboardsSheet
        }
    }

    private var headerBar: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text("MacOsBeat")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(inkPrimary)
                    Text("LIVE RGB")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(softPeachFill, in: Capsule())
                        .overlay(Capsule().strokeBorder(lightOrange.opacity(0.45), lineWidth: 0.8))
                        .foregroundStyle(accentOrange)
                    if let kb = coordinator.connectedKeyboard {
                        Text("\(kb.displayTitle) • \(kb.vidPidLabel)")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.white, in: Capsule())
                            .overlay(Capsule().strokeBorder(cardBorder, lineWidth: 0.8))
                            .foregroundStyle(inkSecondary)
                            .lineLimit(1)
                    }
                }

                HStack(spacing: 6) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 8, height: 8)
                    Text(coordinator.connectionState.statusText)
                        .font(.caption)
                        .foregroundStyle(inkSecondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            Button {
                showHardwareDrawer.toggle()
            } label: {
                Label("Hardware", systemImage: "slider.horizontal.3")
                    .foregroundStyle(inkPrimary)
            }
            .buttonStyle(.bordered)
            .tint(accentOrange)
            .controlSize(.regular)

            Toggle(isOn: $coordinator.isSyncEnabled) {
                Text(coordinator.isSyncEnabled ? "Sync Active" : "Paused")
                    .fontWeight(.semibold)
                    .foregroundStyle(inkPrimary)
            }
            .toggleStyle(.switch)
            .tint(accentOrange)
        }
    }

    private var permissionBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "hand.raised.fill")
                .font(.title3)
                .foregroundStyle(accentOrange)

            VStack(alignment: .leading, spacing: 2) {
                Text("Input Monitoring Access Required")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(inkPrimary)
                Text(coordinator.connectionState.statusText)
                    .font(.caption)
                    .foregroundStyle(inkSecondary)
                if let detail = coordinator.hidErrorDetail {
                    Text(detail)
                        .font(.caption2.monospaced())
                        .foregroundStyle(inkSecondary.opacity(0.85))
                }
            }

            Spacer()

            Button("Open Settings") {
                coordinator.openInputMonitoringSettings()
            }
            .buttonStyle(.bordered)
            .tint(accentOrange)

            Button("Retry") {
                coordinator.requestHIDAccessAndRetry()
            }
            .buttonStyle(.borderedProminent)
            .tint(accentOrange)
        }
        .padding(12)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(accentOrange.opacity(0.55), lineWidth: 1.2)
        )
        .shadow(color: accentOrange.opacity(0.08), radius: 8, y: 3)
    }

    private var statusDotColor: Color {
        switch coordinator.connectionState {
        case .connectedUSB: return Color(red: 0.18, green: 0.72, blue: 0.36)
        case .wirelessDongleOnly: return accentOrange
        case .permissionDenied: return Color(red: 0.88, green: 0.32, blue: 0.24)
        case .disconnected: return Color(white: 0.65)
        }
    }

    private func screenPermissionBanner(message: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "rectangle.dashed.badge.record")
                .font(.title3)
                .foregroundStyle(accentOrange)

            VStack(alignment: .leading, spacing: 2) {
                Text("Screen Recording Access Required for Live Screen Sync")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(inkPrimary)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(inkSecondary)
            }

            Spacer()

            Button("Open Settings") {
                coordinator.openScreenRecordingSettings()
            }
            .buttonStyle(.bordered)
            .tint(accentOrange)

            Button("Retry") {
                coordinator.retryScreenCapture()
            }
            .buttonStyle(.bordered)
            .tint(accentOrange)

            Button("Reopen App") {
                coordinator.relaunchApp()
            }
            .buttonStyle(.borderedProminent)
            .tint(accentOrange)
        }
        .padding(12)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(accentOrange.opacity(0.55), lineWidth: 1.2)
        )
        .shadow(color: accentOrange.opacity(0.08), radius: 8, y: 3)
    }

    private var nowPlayingAndMeterCard: some View {
        HStack(spacing: 16) {
            // Album Art + Track Info
            HStack(spacing: 14) {
                ZStack {
                    if let art = coordinator.artworkImage {
                        Image(nsImage: art)
                            .resizable()
                            .scaledToFill()
                    } else {
                        LinearGradient(
                            colors: [lightOrange, accentOrange],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        Image(systemName: "music.note")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 68, height: 68)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            accentOrange.opacity(0.28 + coordinator.metrics.beatEnvelope * 0.55),
                            lineWidth: 1.5
                        )
                )

                VStack(alignment: .leading, spacing: 4) {
                    Text(coordinator.nowPlaying.hasTrack ? coordinator.nowPlaying.title : "Listening to System Audio")
                        .font(.headline)
                        .foregroundStyle(inkPrimary)
                        .lineLimit(1)

                    Text(coordinator.nowPlaying.hasTrack ? coordinator.nowPlaying.artist : "Play any song on Apple Music, Spotify, YouTube, or browser")
                        .font(.subheadline)
                        .foregroundStyle(inkSecondary)
                        .lineLimit(1)

                    HStack(spacing: 8) {
                        paletteDot(coordinator.activePalette.primary, label: "Primary")
                        paletteDot(coordinator.activePalette.secondary, label: "Secondary")
                        paletteDot(coordinator.activePalette.accent, label: "Accent")
                        Text(coordinator.activeColorSourceLabel)
                            .font(.caption2)
                            .foregroundStyle(inkSecondary)
                            .lineLimit(1)
                    }
                    .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Live Beat Indicator + 32/64-Band Spectrum Strip
            VStack(alignment: .trailing, spacing: 8) {
                HStack(spacing: 8) {
                    if coordinator.metrics.estimatedBPM > 0 {
                        Text("\(Int(coordinator.metrics.estimatedBPM)) BPM")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(inkSecondary)
                    }

                    Picker("Bands", selection: $coordinator.spectrumBandCount) {
                        Text("32B").tag(32)
                        Text("64B").tag(64)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.mini)
                    .frame(width: 74)
                    .help("Spectrum analyzer resolution (32 or 64 bands)")

                    HStack(spacing: 5) {
                        Circle()
                            .fill(accentOrange)
                            .frame(width: 9, height: 9)
                            .scaleEffect(1.0 + coordinator.metrics.beatEnvelope * 0.65)
                            .opacity(0.35 + coordinator.metrics.beatEnvelope * 0.65)
                        Text("BEAT")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(inkSecondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(softPeachFill, in: Capsule())
                }

                let barCount = coordinator.spectrumBandCount
                let barWidth: CGFloat = barCount >= 64 ? 2.6 : 5.5
                let barSpacing: CGFloat = barCount >= 64 ? 1.4 : 2.5
                HStack(alignment: .bottom, spacing: barSpacing) {
                    ForEach(0..<barCount, id: \.self) { idx in
                        let val = idx < coordinator.metrics.bands.count ? coordinator.metrics.bands[idx] : 0
                        RoundedRectangle(cornerRadius: barCount >= 64 ? 1 : 1.5)
                            .fill(
                                LinearGradient(
                                    colors: [lightOrange, accentOrange],
                                    startPoint: .bottom,
                                    endPoint: .top
                                )
                            )
                            .frame(width: barWidth, height: max(2.5, CGFloat(val) * 38))
                    }
                }
                .frame(height: 40, alignment: .bottom)
            }
        }
        .padding(14)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(cardBorder, lineWidth: 1)
        )
        .shadow(color: accentOrange.opacity(0.06), radius: 10, y: 4)
    }

    private func paletteDot(_ rgb: LEDColor, label: String) -> some View {
        Circle()
            .fill(swiftUIColor(rgb))
            .frame(width: 11, height: 11)
            .overlay(Circle().strokeBorder(Color.black.opacity(0.14), lineWidth: 0.8))
            .help("\(label): \(rgb.hexString)")
    }

    private var keyboardSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            KeyboardPreviewView(
                frame: coordinator.currentFrame,
                beatEnvelope: coordinator.metrics.beatEnvelope,
                layout: coordinator.activeLayout
            )
            HStack {
                Text(coordinator.visualizerMode.description)
                    .font(.caption)
                    .foregroundStyle(inkSecondary)
                Spacer()
                Text("\(coordinator.activeLayout.name) • \(coordinator.activeLayout.keys.count) keys")
                    .font(.caption2.monospaced())
                    .foregroundStyle(inkSecondary.opacity(0.85))
            }
            .padding(.horizontal, 4)
        }
    }

    private var controlsGrid: some View {
        HStack(alignment: .top, spacing: 14) {
            // Left card: Visualizer Mode & Color Source
            VStack(alignment: .leading, spacing: 14) {
                Text("EFFECT & COLOR SOURCE")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(inkSecondary)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Beat Visualizer")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(inkPrimary)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(VisualizerMode.allCases) { mode in
                            let selected = coordinator.visualizerMode == mode
                            Button {
                                coordinator.visualizerMode = mode
                            } label: {
                                Text(mode.displayName)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(selected ? accentOrange : inkPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .background(
                                        selected ? softPeachFill : Color(red: 0.985, green: 0.978, blue: 0.970),
                                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .strokeBorder(
                                                selected ? accentOrange : cardBorder.opacity(0.8),
                                                lineWidth: selected ? 1.3 : 1.0
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Color Source")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(inkPrimary)
                    Picker("Color Source", selection: $coordinator.colorSource) {
                        ForEach(ColorSource.allCases) { src in
                            Text(src.displayName).tag(src)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .tint(accentOrange)

                    if (coordinator.colorSource == .screenColors || coordinator.visualizerMode == .screenAmbilight),
                       case .denied = coordinator.screenAccessStatus {
                        HStack(spacing: 6) {
                            Text("Needs Screen Recording permission")
                                .font(.caption2)
                                .foregroundStyle(accentOrange)
                            Spacer()
                            Button("Open Settings") {
                                coordinator.openScreenRecordingSettings()
                            }
                            .font(.caption2)
                            .buttonStyle(.bordered)
                            .tint(accentOrange)
                            .controlSize(.mini)
                            Button("Retry") {
                                coordinator.retryScreenCapture()
                            }
                            .font(.caption2)
                            .buttonStyle(.borderedProminent)
                            .tint(accentOrange)
                            .controlSize(.mini)
                        }
                        .padding(.top, 2)
                    }
                }

                if coordinator.colorSource == .custom {
                    customColorControls
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(cardBorder, lineWidth: 1)
            )
            .shadow(color: accentOrange.opacity(0.06), radius: 10, y: 4)

            // Right card: Tuning sliders
            VStack(alignment: .leading, spacing: 14) {
                Text("RESPONSE TUNING")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(inkSecondary)

                sliderRow(
                    title: "Brightness",
                    valueText: "\(Int((coordinator.brightness * 100).rounded()))%",
                    value: $coordinator.brightness,
                    range: 0.1...1.0
                )

                sliderRow(
                    title: "Beat Sensitivity",
                    valueText: String(format: "%.1fx", coordinator.sensitivity),
                    value: $coordinator.sensitivity,
                    range: 0.4...2.4
                )

                sliderRow(
                    title: "Smoothness",
                    valueText: "\(Int((coordinator.smoothing * 100).rounded()))%",
                    value: $coordinator.smoothing,
                    range: 0.05...0.92
                )

                sliderRow(
                    title: "Refresh Rate",
                    valueText: "\(Int(coordinator.targetFPS.rounded())) FPS",
                    value: $coordinator.targetFPS,
                    range: 15...60
                )

                HStack {
                    Text("Spectrum Bands")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(inkPrimary)
                    Spacer()
                    Picker("Spectrum Bands", selection: $coordinator.spectrumBandCount) {
                        Text("32 Bands").tag(32)
                        Text("64 Bands").tag(64)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .frame(width: 148)
                }

                Divider().opacity(0.5)

                HStack {
                    Text("Audio Capture")
                        .font(.caption)
                        .foregroundStyle(inkSecondary)
                    Spacer()
                    Text(audioStateText)
                        .font(.caption.monospaced())
                        .foregroundStyle(inkSecondary)
                }
            }
            .padding(14)
            .frame(width: 280, alignment: .leading)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(cardBorder, lineWidth: 1)
            )
            .shadow(color: accentOrange.opacity(0.06), radius: 10, y: 4)
        }
    }

    private var customColorControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                ColorPicker("Primary", selection: colorBinding(\.primary))
                ColorPicker("Secondary", selection: colorBinding(\.secondary))
                ColorPicker("Accent", selection: colorBinding(\.accent))
            }
            .font(.caption)
            .foregroundStyle(inkPrimary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(SongPalette.presets(), id: \.name) { preset in
                        Button {
                            coordinator.applyPresetPalette(preset.palette)
                        } label: {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(swiftUIColor(preset.palette.primary))
                                    .frame(width: 8, height: 8)
                                    .overlay(Circle().strokeBorder(Color.black.opacity(0.12), lineWidth: 0.5))
                                Circle()
                                    .fill(swiftUIColor(preset.palette.secondary))
                                    .frame(width: 8, height: 8)
                                    .overlay(Circle().strokeBorder(Color.black.opacity(0.12), lineWidth: 0.5))
                                Text(preset.name)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(inkPrimary)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(softPeachFill, in: Capsule())
                            .overlay(Capsule().strokeBorder(lightOrange.opacity(0.45), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.top, 4)
    }

    private var hardwareDrawer: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("HARDWARE DIAGNOSTICS, PROTOCOL & KEYBOARD LAYOUT")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(inkSecondary)
                Spacer()
                if let kb = coordinator.connectedKeyboard {
                    Text("\(kb.vidPidLabel) • \(kb.streamKind == .variant080A ? "0x08 0x0A" : "0x06 0x08") (\(kb.reportLength)B)")
                        .font(.caption.monospaced())
                        .foregroundStyle(inkSecondary)
                }
                Text(String(format: "USB HID Write: %.1f ms", coordinator.hidLatencyMs))
                    .font(.caption.monospaced())
                    .foregroundStyle(inkSecondary)
            }

            HStack(spacing: 12) {
                Picker("HID Protocol", selection: $coordinator.protocolMode) {
                    ForEach(StreamProtocolMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .frame(maxWidth: 270)
                .tint(accentOrange)

                Picker("Keyboard Layout", selection: $coordinator.layoutPreset) {
                    ForEach(KeyboardLayoutPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }
                .frame(maxWidth: 270)
                .tint(accentOrange)

                Spacer()

                Button("Supported Keyboards (\(SupportedKeyboards.catalog.count)+)") {
                    showSupportedKeyboards = true
                }
                .buttonStyle(.bordered)
                .tint(accentOrange)
            }

            HStack(spacing: 12) {
                Toggle("Restore hardware preset on pause/quit", isOn: $coordinator.restoreOnPause)
                    .font(.caption)
                    .foregroundStyle(inkPrimary)
                    .tint(accentOrange)

                Spacer()

                Button("Reconnect") {
                    coordinator.retryHIDConnection()
                }
                .buttonStyle(.bordered)
                .tint(accentOrange)

                Button {
                    coordinator.triggerHardwareTest()
                } label: {
                    Label(
                        coordinator.isHardwareTesting ? "Testing..." : "Warm Test",
                        systemImage: "sparkles"
                    )
                }
                .buttonStyle(.borderedProminent)
                .tint(accentOrange)
                .disabled(!coordinator.connectionState.isStreamable || coordinator.isHardwareTesting)
            }
        }
        .padding(14)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(cardBorder, lineWidth: 1)
        )
        .shadow(color: accentOrange.opacity(0.06), radius: 10, y: 4)
    }

    private var supportedKeyboardsSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Supported USB-C Keyboards")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(inkPrimary)
                    Text("Auto-detects any BY Tech / SinoWealth 0xFF00 keyboard (plus known VID:PID models below)")
                        .font(.caption)
                        .foregroundStyle(inkSecondary)
                }
                Spacer()
                Button("Done") {
                    showSupportedKeyboards = false
                }
                .buttonStyle(.borderedProminent)
                .tint(accentOrange)
            }

            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(SupportedKeyboards.catalog) { entry in
                        HStack {
                            Text(entry.brand)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(accentOrange)
                                .frame(width: 130, alignment: .leading)
                            Text(entry.model)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(inkPrimary)
                            Spacer()
                            Text(entry.vidPidLabel)
                                .font(.caption2.monospaced())
                                .foregroundStyle(inkSecondary)
                            Text(entry.streamKind == .variant080A ? "0x08 0x0A" : "0x06 0x08")
                                .font(.caption2.monospaced())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(softPeachFill, in: Capsule())
                                .foregroundStyle(accentOrange)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color(red: 0.992, green: 0.985, blue: 0.978), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 560, height: 480)
        .background(Color.white)
        .preferredColorScheme(.light)
    }

    private func sliderRow(
        title: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(inkPrimary)
                Spacer()
                Text(valueText)
                    .font(.caption.monospaced())
                    .foregroundStyle(inkSecondary)
            }
            Slider(value: value, in: range)
                .controlSize(.small)
                .tint(accentOrange)
        }
    }

    private var audioStateText: String {
        switch coordinator.audioState {
        case .stopped: return "Stopped"
        case .running(let sr): return "\(Int(sr / 1000)) kHz Live"
        case .permissionRequired: return "Needs Permission"
        case .error: return "Error"
        }
    }

    private func colorBinding(_ keyPath: WritableKeyPath<SongPalette, LEDColor>) -> Binding<Color> {
        Binding(
            get: { swiftUIColor(coordinator.customPalette[keyPath: keyPath]) },
            set: { newColor in
                if let nsColor = NSColor(newColor).usingColorSpace(.deviceRGB) {
                    coordinator.customPalette[keyPath: keyPath] = LEDColor(
                        red: nsColor.redComponent,
                        green: nsColor.greenComponent,
                        blue: nsColor.blueComponent
                    )
                }
            }
        )
    }

    private func swiftUIColor(_ rgb: LEDColor) -> Color {
        Color(
            red: Double(rgb.r) / 255.0,
            green: Double(rgb.g) / 255.0,
            blue: Double(rgb.b) / 255.0
        )
    }
}
