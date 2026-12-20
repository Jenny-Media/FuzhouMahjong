import SwiftUI

/// Holds an unsent move or a local position that a player can still restore.
public struct MoveWindow<Play, Context: Equatable>: Identifiable {
    public let id = UUID()
    public let play: Play
    public let context: Context
    public let deadline: ContinuousClock.Instant
    public let duration: Duration

    public init(_ play: Play, context: Context, now: ContinuousClock.Instant = .now,
                duration: Duration = .milliseconds(2_500)) {
        self.play = play
        self.context = context
        self.duration = duration
        deadline = now + duration
    }

    public func canUndo(at now: ContinuousClock.Instant = .now) -> Bool { now < deadline }

    /// An obsolete timer must never consume its replacement. An expired move
    /// from a previous turn is discarded even if the same player acts again.
    public static func takeDue(_ pending: inout Self?, id: UUID, context: Context?,
                               now: ContinuousClock.Instant = .now) -> Play? {
        guard let current = pending, current.id == id, now >= current.deadline else { return nil }
        pending = nil
        return current.context == context ? current.play : nil
    }
}

public struct QuickUndoButton<Play, Context: Equatable>: View {
    private let window: MoveWindow<Play, Context>
    private let undo: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ window: MoveWindow<Play, Context>, undo: @escaping () -> Void) {
        self.window = window
        self.undo = undo
    }

    public var body: some View {
        Button {
            if window.canUndo() { undo() }
        } label: {
            HStack(spacing: 7) {
                ZStack {
                    Circle().stroke(.secondary.opacity(0.25), lineWidth: 2)
                    if !reduceMotion {
                        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                            let remaining = ContinuousClock.now.duration(to: window.deadline) / window.duration
                            Circle().trim(from: 0, to: CGFloat(min(1, max(remaining, 0))))
                                .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                    }
                    Image(systemName: "arrow.uturn.backward").font(.caption.bold())
                }
                .frame(width: 26, height: 26)
                .accessibilityHidden(true)
                Text("撤销").font(.callout.bold())
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(.tint.opacity(0.12), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.tint)
        .accessibilityIdentifier("quick-undo")
    }
}
