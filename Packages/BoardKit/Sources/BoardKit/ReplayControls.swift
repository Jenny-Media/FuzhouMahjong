#if canImport(SwiftUI)
import SwiftUI

/// A cursor over the visible moves of an immutable position. Game views supply
/// the accessible move description and translated control labels.
public struct ReplayControls<Move: Sendable, Description: View>: View {
    @Binding private var replay: BoardReplay<Move>
    private let previous: LocalizedStringResource
    private let next: LocalizedStringResource
    private let describe: (Int, Move?) -> Description

    public init(replay: Binding<BoardReplay<Move>>, previous: LocalizedStringResource,
                next: LocalizedStringResource, @ViewBuilder describe: @escaping (Int, Move?) -> Description) {
        _replay = replay
        self.previous = previous
        self.next = next
        self.describe = describe
    }

    public var body: some View {
        VStack {
            describe(replay.cursor, replay.lastMove)
                .monospacedDigit()
                .accessibilityIdentifier("replay-position")
            HStack {
                Button { replay.seek(to: replay.cursor - 1) } label: {
                    Label(previous, systemImage: "chevron.backward")
                        .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
                }
                .disabled(replay.cursor == 0)
                .accessibilityIdentifier("replay-previous")
                if !replay.moves.isEmpty {
                    Slider(value: Binding(get: { Double(replay.cursor) }, set: { value in
                        replay.seek(to: Int(value.rounded()))
                    }), in: 0...Double(replay.moves.count), step: 1) {
                        describe(replay.cursor, replay.lastMove)
                    }
                    .accessibilityValue(Text(verbatim: "\(replay.cursor) / \(replay.moves.count)"))
                    .accessibilityIdentifier("replay-cursor")
                }
                Button { replay.seek(to: replay.cursor + 1) } label: {
                    Label(next, systemImage: "chevron.forward")
                        .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
                }
                .disabled(replay.cursor == replay.moves.count)
                .accessibilityIdentifier("replay-next")
            }
        }
        .buttonStyle(.bordered)
    }
}
#endif
