import SwiftUI

struct MenuBarView: View {
    @ObservedObject var store: TouchPadStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Enable TouchPad Shortcuts", isOn: $store.config.isEnabled)
            Toggle("Haptic Feel (\(store.config.hapticIntensity.displayName))", isOn: $store.config.hapticsEnabled)
            Toggle("Show MacBook HUD", isOn: $store.config.showHUD)

            Divider()

            Text("Edges")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            ForEach(EdgeRegion.allCases) { edge in
                let action = store.config.action(for: edge)
                if action != .none {
                    HStack {
                        Image(systemName: action.symbolName)
                            .frame(width: 16)
                        Text(edge.shortName)
                        Spacer()
                        Text(action.shortLabel)
                            .foregroundStyle(.secondary)
                    }
                    .font(.caption)
                    .padding(.horizontal, 4)
                }
            }

            Divider()

            Button("Open TouchPad Settings…") {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            }
            .keyboardShortcut(",", modifiers: .command)

            Button("Check for Updates…") {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main")
                Task {
                    await store.updateService.checkForUpdates()
                }
            }

            Button("Quit TouchPad") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        }
        .padding(8)
        .frame(width: 240)
    }
}
