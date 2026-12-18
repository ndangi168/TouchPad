import SwiftUI

struct TouchpadVisualView: View {
    @ObservedObject var store: TouchPadStore
    @State private var hoveredArea: TouchPadArea?

    var body: some View {
        VStack(spacing: 12) {
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                let c = store.config.cornerSize
                let e = store.config.edgeSize
                let edgeW = w * e
                let edgeH = h * e
                let fullEdgeW = max(60, w - 14)
                let fullEdgeH = max(60, h - 14)
                let cornerW = w * c
                let cornerH = h * c

                ZStack(alignment: .topLeading) {
                    // Trackpad glass surface
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(nsColor: .controlBackgroundColor),
                                    Color(nsColor: .windowBackgroundColor).opacity(0.92)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1.5)
                        )
                        .shadow(color: Color.black.opacity(0.12), radius: 14, y: 6)

                    // Center safe zone
                    let centerW = max(40, w - edgeW * 2)
                    let centerH = max(40, h - edgeH * 2)
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.primary.opacity(0.03))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.07), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        )
                        .overlay(
                            VStack(spacing: 4) {
                                Image(systemName: "cursorarrow.motionlines")
                                    .font(.system(size: 18, weight: .light))
                                    .foregroundStyle(.tertiary)
                                Text("Normal Pointer, Scroll & Clicks")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.tertiary)
                            }
                        )
                        .frame(width: centerW, height: centerH)
                        .position(x: w / 2, y: h / 2)

                    // Four Complete Edges (full side-to-side)
                    edgeZone(.top, width: fullEdgeW, height: edgeH)
                        .position(x: w / 2, y: edgeH / 2 + 4)

                    edgeZone(.bottom, width: fullEdgeW, height: edgeH)
                        .position(x: w / 2, y: h - edgeH / 2 - 4)

                    edgeZone(.left, width: edgeW, height: fullEdgeH)
                        .position(x: edgeW / 2 + 4, y: h / 2)

                    edgeZone(.right, width: edgeW, height: fullEdgeH)
                        .position(x: w - edgeW / 2 - 4, y: h / 2)

                    // Four Corners (Double-Tap Only)
                    cornerZone(.topLeft, width: cornerW, height: cornerH)
                        .position(x: cornerW / 2 + 8, y: cornerH / 2 + 8)

                    cornerZone(.topRight, width: cornerW, height: cornerH)
                        .position(x: w - cornerW / 2 - 8, y: cornerH / 2 + 8)

                    cornerZone(.bottomLeft, width: cornerW, height: cornerH)
                        .position(x: cornerW / 2 + 8, y: h - cornerH / 2 - 8)

                    cornerZone(.bottomRight, width: cornerW, height: cornerH)
                        .position(x: w - cornerW / 2 - 8, y: h - cornerH / 2 - 8)

                    // Live Hardware Finger Contact Overlay
                    ForEach(store.liveTouches) { touch in
                        liveTouchMarker(touch)
                            .position(
                                x: max(10, min(w - 10, touch.point.x * w)),
                                y: max(10, min(h - 10, (1.0 - touch.point.y) * h))
                            )
                    }
                }
                .opacity(store.config.isEnabled ? 1.0 : 0.55)
                .animation(.snappy(duration: 0.16), value: store.config.edgeSize)
                .animation(.snappy(duration: 0.16), value: store.config.cornerSize)
            }
            .aspectRatio(1.46, contentMode: .fit)
            .frame(maxWidth: 460)

            Text("Full edges act as sliders · Corners trigger on double-tap only")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func edgeZone(_ edge: EdgeRegion, width: CGFloat, height: CGFloat) -> some View {
        let area = TouchPadArea.edge(edge)
        let action = store.config.action(for: edge)
        let isSelected = store.selectedArea == area
        let isHovered = hoveredArea == area
        let isAssigned = action != .none

        let adjWidth = max(24, width - 6)
        let adjHeight = max(24, height - 6)

        Button {
            store.selectedArea = area
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(zoneFill(isSelected: isSelected, isHovered: isHovered, isAssigned: isAssigned))

                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.accentColor : (isAssigned ? Color.accentColor.opacity(0.32) : Color.primary.opacity(0.10)),
                        lineWidth: isSelected ? 2 : 1
                    )

                if edge.isVertical {
                    VStack(spacing: 3) {
                        Image(systemName: action.symbolName)
                            .font(.system(size: 13, weight: .semibold))
                        if adjWidth >= 52 {
                            Text(action.shortLabel)
                                .font(.system(size: 10, weight: .medium))
                                .lineLimit(1)
                        }
                    }
                    .foregroundStyle(isAssigned ? Color.primary : Color.secondary)
                    .padding(4)
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: action.symbolName)
                            .font(.system(size: 13, weight: .semibold))
                        if adjHeight >= 30 {
                            Text(action.shortLabel)
                                .font(.system(size: 10, weight: .medium))
                                .lineLimit(1)
                        }
                    }
                    .foregroundStyle(isAssigned ? Color.primary : Color.secondary)
                    .padding(4)
                }
            }
            .frame(width: adjWidth, height: adjHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredArea = hovering ? area : (hoveredArea == area ? nil : hoveredArea)
        }
        .help("\(edge.displayName): \(action.displayName)")
    }

    @ViewBuilder
    private func cornerZone(_ corner: CornerRegion, width: CGFloat, height: CGFloat) -> some View {
        let area = TouchPadArea.corner(corner)
        let action = store.config.action(for: corner)
        let isSelected = store.selectedArea == area
        let isHovered = hoveredArea == area
        let isAssigned = action != .none

        let adjWidth = max(28, width - 10)
        let adjHeight = max(28, height - 10)

        Button {
            store.selectedArea = area
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.regularMaterial)
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(zoneFill(isSelected: isSelected, isHovered: isHovered, isAssigned: isAssigned))

                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.accentColor : (isAssigned ? Color.accentColor.opacity(0.42) : Color.primary.opacity(0.14)),
                        lineWidth: isSelected ? 2 : 1
                    )

                VStack(spacing: 2) {
                    HStack(spacing: 3) {
                        Image(systemName: action.symbolName)
                            .font(.system(size: 12, weight: .semibold))
                        Text("2×")
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .padding(.horizontal, 3)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.primary.opacity(0.10)))
                    }
                    if adjWidth >= 58 && adjHeight >= 46 {
                        Text(action == .customShortcut ? store.config.customShortcut(for: corner).formattedString : action.shortLabel)
                            .font(.system(size: 9.5, weight: .medium))
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(isAssigned ? Color.primary : Color.secondary)
                .padding(4)
            }
            .frame(width: adjWidth, height: adjHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredArea = hovering ? area : (hoveredArea == area ? nil : hoveredArea)
        }
        .help("\(corner.displayName): \(action.displayName) (Double-tap)")
    }

    @ViewBuilder
    private func liveTouchMarker(_ touch: VisualTouchSnapshot) -> some View {
        let color: Color = {
            switch touch.classification {
            case .sliding: return .accentColor
            case .pending: return .blue
            case .passThrough: return .secondary
            case .palm, .ignored: return .orange
            }
        }()

        ZStack {
            Circle()
                .fill(color.opacity(touch.classification == .sliding ? 0.35 : 0.22))
                .frame(width: touch.classification == .palm ? 34 : 22, height: touch.classification == .palm ? 34 : 22)
            Circle()
                .stroke(color, lineWidth: 2)
                .frame(width: touch.classification == .palm ? 34 : 22, height: touch.classification == .palm ? 34 : 22)
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
        }
        .allowsHitTesting(false)
    }

    private func zoneFill(isSelected: Bool, isHovered: Bool, isAssigned: Bool) -> Color {
        if isSelected {
            return Color.accentColor.opacity(0.24)
        } else if isHovered {
            return Color.accentColor.opacity(0.16)
        } else if isAssigned {
            return Color.accentColor.opacity(0.10)
        } else {
            return Color.primary.opacity(0.04)
        }
    }
}
