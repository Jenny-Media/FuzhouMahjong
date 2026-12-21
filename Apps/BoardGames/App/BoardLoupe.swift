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
    let scale: CGFloat

    // Keep tracking between holes on irregular boards, but dismiss off the board.
    static func dragFocus(_ location: CGPoint?, snapped: CGPoint?, in board: CGSize) -> CGPoint? {
        guard let location, CGRect(origin: .zero, size: board).contains(location) else { return nil }
        return snapped ?? location
    }

    init(board: CGSize, focus: CGPoint, cell: CGSize) {
        let width = min(board.width * 0.78, max(144, min(320, cell.width * 4.8)))
        let height = min(board.height * 0.36, max(112, min(236, cell.height * 4)))
        let gap = max(32, cell.height * 0.65 + 12)
        let x = min(max(0, focus.x - width / 2), board.width - width)
        let top = focus.y - gap - height
        let y = top >= 0 ? top : min(focus.y + gap, board.height - height)
        frame = CGRect(x: x, y: y, width: width, height: height)
        // Keep a wide military tile and the aiming brackets inside the lens.
        let zoom = min(2, width * 0.86 / max(1, cell.width), height * 0.84 / max(1, cell.height))
        scale = zoom
        marker = CGSize(width: cell.width * zoom, height: cell.height * zoom)
        offset = CGSize(width: (board.width / 2 - focus.x) * zoom, height: (board.height / 2 - focus.y) * zoom)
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
