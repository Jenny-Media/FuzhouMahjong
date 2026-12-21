import SwiftUI

struct BoardLoupeToggle: View {
    @AppStorage("board.loupe") private var enabled = true

    var body: some View {
        Toggle("落点放大镜", isOn: $enabled)
            .accessibilityIdentifier("board-loupe")
    }
}

/// High-priority piece drags defer a button's pressed state until release.
/// Observe contact simultaneously. Only the existing button and drag gestures
/// can change the game. GestureState also clears on system cancellation.
extension View {
    @ViewBuilder func boardContact(at center: CGPoint, enabled: Bool, contact: GestureState<CGPoint?>) -> some View {
        if enabled {
            simultaneousGesture(
                LongPressGesture(minimumDuration: .infinity, maximumDistance: .infinity)
                    .updating(contact) { _, value, _ in value = center }
            )
        } else {
            self
        }
    }
}

struct LoupeLayout {
    let frame: CGRect
    let offset: CGSize
    let marker: CGSize
    let scale: CGFloat = 2

    // Keep tracking between holes on irregular boards, but dismiss off the board.
    static func dragFocus(_ location: CGPoint?, snapped: CGPoint?, in board: CGSize) -> CGPoint? {
        guard let location, CGRect(origin: .zero, size: board).contains(location) else { return nil }
        return snapped ?? location
    }

    init(board: CGSize, focus: CGPoint, cell: CGSize) {
        // Show a wider neighborhood at the same zoom. Leave room on either
        // side of the middle row for the whole lens and the fingertip gap.
        let gap = min(board.height * 0.12, max(32, cell.height * 0.65 + 12))
        let width = min(board.width * 0.72, max(200, min(360, cell.width * 5.6)))
        let height = min(board.height * 0.40, board.height / 2 - gap,
                         max(156, min(272, cell.height * 4.5)))
        let x = min(max(0, focus.x - width / 2), board.width - width)
        let top = focus.y - gap - height
        let y = top >= 0 ? top : focus.y + gap
        frame = CGRect(x: x, y: y, width: width, height: height)
        marker = CGSize(width: cell.width * scale, height: cell.height * scale)
        offset = CGSize(width: (board.width / 2 - focus.x) * scale, height: (board.height / 2 - focus.y) * scale)
    }
}

enum BoardDrawingLayer { case normal, aiming, lens }

/// The lens draws the same local projection as the board, without buttons,
/// moving drag ghosts, screenshots, or any access to unrevealed game state.
struct BoardWithLoupe<Board: View>: View {
    let focus: CGPoint?
    let cell: CGSize
    let valid: Bool
    @ViewBuilder var draw: (BoardDrawingLayer) -> Board

    @AppStorage("board.loupe") private var enabled = true
    @Environment(\.scenePhase) private var phase
    @State private var visible = false

    private var tracking: Bool { enabled && phase == .active && focus != nil }

    var body: some View {
        draw(visible && tracking ? .aiming : .normal)
            .overlay {
                if visible, tracking, let focus {
                    GeometryReader { proxy in
                        let layout = LoupeLayout(board: proxy.size, focus: focus, cell: cell)
                        lens(layout, board: proxy.size)
                            .position(x: layout.frame.midX, y: layout.frame.midY)
                    }
                    .transition(.identity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .task(id: tracking) {
                visible = false
                guard tracking else { return }
                do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
                guard !Task.isCancelled else { return }
                visible = true
            }
    }

    private func lens(_ layout: LoupeLayout, board: CGSize) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return draw(.lens)
            .frame(width: board.width, height: board.height)
            .scaleEffect(layout.scale)
            .offset(layout.offset)
            .frame(width: layout.frame.width, height: layout.frame.height)
            .background(Color(red: 0.97, green: 0.90, blue: 0.76))
            .clipShape(shape)
            .overlay {
                let brackets = Image(systemName: "viewfinder").resizable()
                ZStack {
                    brackets.foregroundStyle(.white).shadow(color: .black.opacity(0.55), radius: 2)
                    brackets.foregroundStyle(valid ? Color.jade : .red).padding(2)
                    if !valid {
                        Image(systemName: "nosign").font(.title3.bold())
                            .foregroundStyle(.red).background(.white, in: Circle())
                    }
                }
                .frame(width: layout.marker.width, height: layout.marker.height)
            }
            .overlay { shape.strokeBorder(.white, lineWidth: 3) }
            .shadow(color: .black.opacity(0.25), radius: 6, y: 4)
    }
}
