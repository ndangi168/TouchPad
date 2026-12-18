import SwiftUI

struct MainWindowView: View {
    @ObservedObject var store: TouchPadStore

    var body: some View {
        VStack(spacing: 0) {
            topEnableBar

            Divider()

            HStack(spacing: 0) {
                // Left Stage: Interactive Touchpad Visual & Status
                VStack(spacing: 20) {
                    if !store.isAccessibilityTrusted {
                        accessibilityBanner
                    }

                    Spacer(minLength: 4)

                    TouchpadVisualView(store: store)
                        .padding(.horizontal, 24)

                    Spacer(minLength: 4)

                    statusBar
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.vertical, 18)
                .background(Color(nsColor: .windowBackgroundColor))

                Divider()

                // Right Inspector: Selected Area + Apple Grouped Settings Form
                Form {
                    AreaInspectorView(store: store)
                    GlobalSettingsView(store: store)
                }
                .formStyle(.grouped)
                .frame(width: 360)
            }
        }
        .frame(minWidth: 860, minHeight: 620)
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                Button {
                    store.resetToDefaults()
                } label: {
                    Label("Reset Defaults", systemImage: "arrow.counterclockwise")
                }
                .help("Restore default edge and corner assignments")
            }
        }
    }

    private var topEnableBar: some View {
        HStack(spacing: 14) {
            Image(systemName: store.config.isEnabled ? "rectangle.and.hand.point.up.left.fill" : "rectangle.and.hand.point.up.left")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(store.config.isEnabled ? Color.accentColor : Color.secondary)

            VStack(alignment: .leading, spacing: 2) {
                Text("TouchPad Shortcuts")
                    .font(.system(size: 14, weight: .semibold))
                Text(store.config.isEnabled
                     ? "Enabled — full edges slide and corners double-tap"
                     : "Disabled — trackpad behaves normally")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 10) {
                Text(store.config.isEnabled ? "Enabled" : "Disabled")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(store.config.isEnabled ? .primary : .secondary)

                Toggle("Enable TouchPad", isOn: $store.config.isEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.large)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
            )
            .help("Toggle TouchPad shortcuts on or off")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }

    private var accessibilityBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "hand.raised.circle.fill")
                .font(.system(size: 20))
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text("Accessibility Permission Needed")
                    .font(.system(size: 12.5, weight: .semibold))
                Text("Allow TouchPad to pause pointer movement during edge slides and detect typing cooldown.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Grant Access") {
                store.requestAccessibilityPermission()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.orange.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.28), lineWidth: 1)
        )
        .padding(.horizontal, 24)
    }

    private var statusBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(store.connectedTrackpadCount > 0 && store.config.isEnabled ? Color.green : Color.secondary)
                    .frame(width: 8, height: 8)
                Text(store.connectedTrackpadCount > 0
                     ? "\(store.connectedTrackpadCount) Trackpad Connected"
                     : "Waiting for Trackpad")
                    .font(.caption)
                    .fontWeight(.medium)
            }

            Text("·")
                .foregroundStyle(.tertiary)

            Text(store.statusText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer()

            Button {
                store.refreshTrackpads()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
            .help("Refresh connected trackpads")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .padding(.horizontal, 24)
    }
}
