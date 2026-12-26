import SwiftUI

/// The division is reported in the proposed content's coordinate space. A
/// sheet that fits on just one side must keep its normal, single-pane layout.
enum BoardFold: Equatable {
    case book, tabletop

    init?(division: CGRect, size: CGSize) {
        let bounds = CGRect(origin: .zero, size: size)
        let split = division.intersection(bounds)
        guard !split.isEmpty else { return nil }
        if split.width > split.height {
            guard min(split.minY, bounds.maxY - split.maxY) >= 44 else { return nil }
            self = .tabletop
        } else {
            guard min(split.minX, bounds.maxX - split.maxX) >= 44 else { return nil }
            self = .book
        }
    }
}

private struct BoardFoldKey: EnvironmentKey {
    static let defaultValue: BoardFold? = nil
}

extension EnvironmentValues {
    var boardFold: BoardFold? {
        get { self[BoardFoldKey.self] }
        set { self[BoardFoldKey.self] = newValue }
    }
}

struct BoardPanes<Flat: View, First: View, Second: View>: View {
    @ViewBuilder let flat: () -> Flat
    @ViewBuilder let first: (BoardFold) -> First
    @ViewBuilder let second: (BoardFold) -> Second

    var body: some View {
        #if canImport(SwiftUI, _version: 8.0.85)
        if #available(iOS 27.1, *) {
            GeometryReader { geometry in
                if let fold = geometry.reservedRegions(kind: .division, layoutDirectionBehavior: .fixed)
                    .compactMap({ $0.isActive ? BoardFold(division: $0.frame, size: geometry.size) : nil }).first {
                    ArrangementView {
                        first(fold)
                    } secondary: {
                        second(fold)
                    }
                    .arrangementViewStyle(.split)
                    .environment(\.boardFold, fold)
                } else {
                    flat()
                }
            }
        } else {
            flat()
        }
        #else
        flat()
        #endif
    }
}

struct BoardPaneScroll<Content: View>: View {
    @ViewBuilder let content: (CGSize) -> Content
    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 14) { content(proxy.size) }
                    .frame(maxWidth: .infinity, minHeight: max(0, proxy.size.height - 24))
                    .padding(.horizontal, 16).padding(.vertical, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

enum TabletopPlacement: String, CaseIterable {
    case automatic, above, below

    func boardFirst(watching: Bool) -> Bool {
        self == .above || (self == .automatic && watching)
    }

    var label: LocalizedStringKey {
        switch self {
        case .automatic: "自动"
        case .above: "棋盘在上"
        case .below: "棋盘在下"
        }
    }
}

struct TabletopPicker: View {
    @Binding var placement: TabletopPlacement
    var body: some View {
        Menu {
            ForEach(TabletopPlacement.allCases, id: \.self) { option in
                Button { placement = option } label: {
                    if option == placement { Label(option.label, systemImage: "checkmark") }
                    else { Text(option.label) }
                }
                .accessibilityIdentifier("tabletop-" + option.rawValue)
            }
        } label: {
            Label("棋盘位置", systemImage: "rectangle.split.1x2")
                .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityValue(Text(placement.label))
        .accessibilityIdentifier("tabletop-placement")
    }
}

/// Board renderers use the origin of their proposal for drawing and touch
/// mapping. Fit the proposal itself, then center it inside the usable pane.
struct FittedBoard<Content: View>: View {
    let aspect: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { geometry in
            let width = min(geometry.size.width, geometry.size.height * aspect)
            content()
                .frame(width: width, height: width / aspect)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct BoardLists<Main: View, Details: View>: View {
    @ViewBuilder let main: () -> Main
    @ViewBuilder let details: () -> Details

    var body: some View {
        BoardPanes {
            List {
                main()
                details()
            }
        } first: { _ in
            List { main() }
        } second: { _ in
            List { details() }
        }
    }
}

extension BoardPosition {
    var boardAspect: CGFloat {
        switch self {
        case .xiangqi: 9.6 / 10.6
        case .junqi(let view): view.board.columns == 5 ? 0.76 : 1
        case .star: 0.875
        default: 1
        }
    }
}

/// ArrangementView owns the hinge gap. Swap whole panes, never the model
/// or the game orientation. Only the board pane creates a touch surface.
struct MatchPanes<Flat: View, Board: View, Controls: View>: View {
    let placement: TabletopPlacement
    let watching: Bool
    @ViewBuilder let flat: () -> Flat
    @ViewBuilder let board: (BoardFold) -> Board
    @ViewBuilder let controls: (BoardFold) -> Controls

    var body: some View {
        BoardPanes {
            flat()
        } first: { fold in
            pane(fold, first: true)
        } second: { fold in
            pane(fold, first: false)
        }
    }

    @ViewBuilder private func pane(_ fold: BoardFold, first: Bool) -> some View {
        if first == (fold == .book || placement.boardFirst(watching: watching)) {
            board(fold)
                .padding(10)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("folded-board")
        } else {
            controls(fold)
                .padding(.horizontal, 16).padding(.vertical, 8)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("folded-controls")
        }
    }
}
