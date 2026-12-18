import SwiftUI

struct AreaInspectorView: View {
    @ObservedObject var store: TouchPadStore

    var body: some View {
        Section {
            HStack(spacing: 10) {
                Image(systemName: headerSymbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.accentColor.opacity(0.14))
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(store.selectedArea.title)
                        .font(.headline)
                    Text(store.selectedArea.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 2)

            switch store.selectedArea {
            case .edge(let edge):
                Picker("Slider Feature", selection: edgeBinding(for: edge)) {
                    ForEach(EdgeAction.allCases) { action in
                        Label(action.displayName, systemImage: action.symbolName)
                            .tag(action)
                    }
                }

                if store.config.action(for: edge) != .none {
                    Toggle("Invert Slide Direction", isOn: invertBinding(for: edge))

                    if store.config.action(for: edge) == .trackSlider {
                        Picker("Track Control", selection: $store.config.trackSliderMode) {
                            ForEach(TrackSliderMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                }

            case .corner(let corner):
                Picker("Double-Tap Shortcut", selection: cornerBinding(for: corner)) {
                    ForEach(CornerAction.allCases) { action in
                        Label(action.displayName, systemImage: action.symbolName)
                            .tag(action)
                    }
                }

                if store.config.action(for: corner) == .customShortcut {
                    LabeledContent("Key Combo") {
                        ShortcutRecorderView(combo: customShortcutBinding(for: corner))
                    }
                }

                if store.config.action(for: corner) == .screenshot {
                    Picker("Screenshot Mode", selection: $store.config.screenshotMode) {
                        ForEach(ScreenshotMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                }
            }
        } header: {
            Text("Selected Area")
        }
    }

    private var headerSymbol: String {
        switch store.selectedArea {
        case .edge(let edge):
            return store.config.action(for: edge).symbolName
        case .corner(let corner):
            return store.config.action(for: corner).symbolName
        }
    }

    private func edgeBinding(for edge: EdgeRegion) -> Binding<EdgeAction> {
        Binding(
            get: { store.config.action(for: edge) },
            set: { store.config.edgeAssignments[edge] = $0 }
        )
    }

    private func invertBinding(for edge: EdgeRegion) -> Binding<Bool> {
        Binding(
            get: { store.config.isInverted(edge) },
            set: { inverted in
                if inverted {
                    store.config.invertedEdges.insert(edge)
                } else {
                    store.config.invertedEdges.remove(edge)
                }
            }
        )
    }

    private func cornerBinding(for corner: CornerRegion) -> Binding<CornerAction> {
        Binding(
            get: { store.config.action(for: corner) },
            set: { store.config.cornerAssignments[corner] = $0 }
        )
    }

    private func customShortcutBinding(for corner: CornerRegion) -> Binding<CustomKeyCombo> {
        Binding(
            get: { store.config.customShortcut(for: corner) },
            set: { store.config.cornerCustomShortcuts[corner] = $0 }
        )
    }
}
