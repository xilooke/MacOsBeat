import AppKit
import ColorEngine
import SwiftUI
import Visualizers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var coordinator: SyncCoordinator?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator?.shutdown()
    }
}

@main
struct KreoBeatApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var coordinator = SyncCoordinator()

    var body: some Scene {
        Window("MacOsBeat — Live RGB Studio", id: "main") {
            ContentView(coordinator: coordinator)
                .onAppear {
                    appDelegate.coordinator = coordinator
                    coordinator.boot()
                }
        }
        .defaultSize(width: 860, height: 740)

        MenuBarExtra("MacOsBeat", systemImage: coordinator.isSyncEnabled ? "waveform.circle.fill" : "waveform.circle") {
            MenuBarContent(coordinator: coordinator)
        }
    }
}

struct MenuBarContent: View {
    @ObservedObject var coordinator: SyncCoordinator
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading) {
            Text(coordinator.connectionState.statusText)
                .font(.caption)
            if coordinator.nowPlaying.hasTrack {
                Text("\(coordinator.nowPlaying.title) — \(coordinator.nowPlaying.artist)")
                    .font(.caption2)
            }
            Divider()
            Toggle("Beat & Color Sync", isOn: $coordinator.isSyncEnabled)

            Menu("Visualizer Mode") {
                ForEach(VisualizerMode.allCases) { mode in
                    Button {
                        coordinator.visualizerMode = mode
                    } label: {
                        if coordinator.visualizerMode == mode {
                            Label(mode.displayName, systemImage: "checkmark")
                        } else {
                            Text(mode.displayName)
                        }
                    }
                }
            }

            Menu("Color Source") {
                ForEach(ColorSource.allCases) { src in
                    Button {
                        coordinator.colorSource = src
                    } label: {
                        if coordinator.colorSource == src {
                            Label(src.displayName, systemImage: "checkmark")
                        } else {
                            Text(src.displayName)
                        }
                    }
                }
            }

            Divider()
            Button("Open MacOsBeat Studio") {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            }
            Button("Quit MacOsBeat") {
                coordinator.shutdown()
                NSApp.terminate(nil)
            }
        }
    }
}
