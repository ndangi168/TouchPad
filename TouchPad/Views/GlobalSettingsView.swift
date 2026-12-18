import SwiftUI

struct GlobalSettingsView: View {
    @ObservedObject var store: TouchPadStore
    @StateObject private var updateService: UpdateService
    @State private var showRules = false

    init(store: TouchPadStore) {
        self.store = store
        _updateService = StateObject(wrappedValue: store.updateService)
    }

    var body: some View {
        Section("Regions & Sensitivity") {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Edge Size")
                    Spacer()
                    Text("\(Int((store.config.edgeSize * 100).rounded()))%")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Slider(value: $store.config.edgeSize, in: 0.06...0.25, step: 0.01)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Corner Size")
                    Spacer()
                    Text("\(Int((store.config.cornerSize * 100).rounded()))%")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Slider(value: $store.config.cornerSize, in: 0.10...0.28, step: 0.01)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Sensitivity")
                    Spacer()
                    Text(String(format: "%.1f×", store.config.sensitivity))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Slider(value: $store.config.sensitivity, in: 0.3...2.5, step: 0.1)
            }
        }

        Section("Feedback & Display") {
            Toggle("Haptic Feel", isOn: $store.config.hapticsEnabled)
                .onChange(of: store.config.hapticsEnabled) { _, newValue in
                    if newValue { store.previewHaptic() }
                }

            if store.config.hapticsEnabled {
                Picker("Haptic Intensity", selection: $store.config.hapticIntensity) {
                    ForEach(HapticIntensity.allCases) { intensity in
                        Text(intensity.displayName).tag(intensity)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: store.config.hapticIntensity) { _, _ in
                    store.previewHaptic()
                }
            }

            Toggle("Show MacBook HUD", isOn: $store.config.showHUD)
        }

        Section("Startup & Behavior") {
            Toggle("Launch at Login", isOn: Binding(
                get: { store.launchAtLogin },
                set: { store.setLaunchAtLogin($0) }
            ))

            DisclosureGroup("Gesture Behavior Rules", isExpanded: $showRules) {
                VStack(alignment: .leading, spacing: 6) {
                    ruleRow("Tap, click, or press & drag", "Normal click or drag")
                    ruleRow("Move sideways from edge", "Normal cursor move")
                    ruleRow("Start outside & move into edge", "Normal cursor move")
                    ruleRow("Two-finger scroll anywhere", "Normal scroll")
                    ruleRow("Palm, ⌘⇧⌥⌃ held, or typing (0.4s)", "Ignored")
                    ruleRow("Slide in progress", "Follows finger until lift")
                }
                .font(.caption)
                .padding(.vertical, 4)
            }
        }

        Section("Version & Updates") {
            HStack {
                Text("Version")
                Spacer()
                Text("v\(updateService.currentVersion)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            HStack {
                updateStatusView
                Spacer()
                Button("Check for Updates") {
                    Task {
                        await updateService.checkForUpdates()
                    }
                }
                .controlSize(.small)
                .disabled(updateService.state == .checking)
            }
        }
    }

    @ViewBuilder
    private var updateStatusView: some View {
        switch updateService.state {
        case .idle:
            Text("GitHub Releases")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .checking:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Checking…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .upToDate(let ver):
            Label("Up to date (v\(ver))", systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
        case .updateAvailable(let release):
            Button("Download v\(release.version)") {
                updateService.openDownload(release)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        case .notConfigured:
            Text("Set TouchPadGitHubRepo in Info.plist")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .failed(let message):
            Text(message)
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }

    private func ruleRow(_ gesture: String, _ behavior: String) -> some View {
        HStack(alignment: .top) {
            Text(gesture)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(behavior)
                .fontWeight(.medium)
                .multilineTextAlignment(.trailing)
        }
    }
}
