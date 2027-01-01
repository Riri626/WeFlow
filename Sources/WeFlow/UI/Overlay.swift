import AppKit
import SwiftUI

@MainActor
final class OverlayModel: ObservableObject {
    enum Phase: Equatable {
        case hidden
        case listening(handsFree: Bool, command: Bool)
        case working(String)
        case message(String, isError: Bool)
    }

    @Published var phase: Phase = .hidden
    @Published private(set) var levels: [Float] = Array(repeating: 0, count: 20)

    var onCancel: (() -> Void)?
    var onFinish: (() -> Void)?

    func push(level: Float) {
        levels.removeFirst()
        levels.append(level)
    }

    func resetLevels() {
        levels = Array(repeating: 0, count: levels.count)
    }
}

/// The little pill at the bottom of the screen. It never takes focus, so text still lands in your app.
@MainActor
final class OverlayController {
    let model = OverlayModel()
    private let panel: NSPanel
    private var flashTask: Task<Void, Never>?

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 64),
                        styleMask: [.nonactivatingPanel, .borderless],
                        backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: OverlayView(model: model))
    }

    func show(_ phase: OverlayModel.Phase) {
        flashTask?.cancel()
        if case .listening = phase {
            if case .listening = model.phase {} else { model.resetLevels() }
        }
        withAnimation(.spring(duration: 0.25)) { model.phase = phase }
        if case .listening(let handsFree, _) = phase {
            panel.ignoresMouseEvents = !handsFree
        } else {
            panel.ignoresMouseEvents = true
        }
        position()
        panel.orderFrontRegardless()
    }

    func hide() {
        flashTask?.cancel()
        model.phase = .hidden
        panel.orderOut(nil)
    }

    func flash(_ text: String, isError: Bool = false, seconds: Double = 2.4) {
        show(.message(text, isError: isError))
        flashTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    private func position() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2, y: visible.minY + 14))
    }
}

struct OverlayView: View {
    @ObservedObject var model: OverlayModel

    var body: some View {
        VStack {
            Spacer(minLength: 0)
            if model.phase != .hidden {
                pill
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
            }
        }
        .frame(width: 440, height: 64)
    }

    private var pill: some View {
        content
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(Capsule().fill(Color.black.opacity(0.88)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
            .padding(.bottom, 6)
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .hidden:
            EmptyView()
        case .listening(let handsFree, let command):
            HStack(spacing: 10) {
                if command {
                    Label("Command", systemImage: "wand.and.stars")
                        .foregroundStyle(Color.commandTint)
                }
                WaveformView(levels: model.levels, tint: command ? .commandTint : .white)
                if handsFree {
                    HStack(spacing: 6) {
                        PillButton(symbol: "xmark", help: "Cancel (esc)") { model.onCancel?() }
                        PillButton(symbol: "stop.fill", help: "Finish", prominent: true) { model.onFinish?() }
                    }
                }
            }
        case .working(let label):
            HStack(spacing: 8) {
                ThinkingDots()
                Text(label).foregroundStyle(.white.opacity(0.85))
            }
        case .message(let text, let isError):
            HStack(spacing: 7) {
                Image(systemName: isError ? "exclamationmark.triangle.fill" : "info.circle.fill")
                    .foregroundStyle(isError ? Color.orange : Color.white.opacity(0.8))
                Text(text).lineLimit(1).truncationMode(.tail)
            }
            .frame(maxWidth: 400)
        }
    }
}

private extension Color {
    static let commandTint = Color(red: 0.72, green: 0.6, blue: 1.0)
}

private struct WaveformView: View {
    var levels: [Float]
    var tint: Color

    var body: some View {
        HStack(alignment: .center, spacing: 2.5) {
            ForEach(levels.indices, id: \.self) { i in
                Capsule()
                    .fill(tint.opacity(0.55 + Double(levels[i]) * 0.45))
                    .frame(width: 2.5, height: 3 + CGFloat(levels[i]) * 18)
            }
        }
        .frame(height: 22)
        .animation(.easeOut(duration: 0.09), value: levels)
    }
}

private struct ThinkingDots: View {
    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 4) {
                ForEach(0..<3) { i in
                    Circle()
                        .fill(Color.white)
                        .frame(width: 5, height: 5)
                        .opacity(0.35 + 0.65 * max(0, sin(t * 5 - Double(i) * 0.7)))
                }
            }
        }
    }
}

private struct PillButton: View {
    var symbol: String
    var help: String
    var prominent = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .frame(width: 20, height: 20)
                .background(Circle().fill(prominent ? Color.red.opacity(0.9) : Color.white.opacity(0.18)))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
