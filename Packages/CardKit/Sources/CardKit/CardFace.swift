import SwiftUI

/// A visible face. The caller supplies the full localized spoken name for the card.
public struct CardFace: View {
    private let card: PlayingCard
    private let label: String
    private let selected: Bool

    public init(_ card: PlayingCard, label: String, selected: Bool = false) {
        self.card = card
        self.label = label
        self.selected = selected
    }

    private var ink: Color {
        card.suit.isRed ? Color(red: 0.72, green: 0.09, blue: 0.15) :
            Color(red: 0.07, green: 0.13, blue: 0.20)
    }

    public var body: some View {
        GeometryReader { geometry in
            let unit = geometry.size.width
            let shape = RoundedRectangle(cornerRadius: unit * 0.10, style: .continuous)
            ZStack {
                shape.fill(Color(red: 1, green: 0.994, blue: 0.965))
                suit.font(.system(size: unit * 0.50))
                corner(unit).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                corner(unit).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .rotationEffect(.degrees(180))
                shape.strokeBorder(selected ? Color.accentColor : Color.black.opacity(0.26),
                                   lineWidth: selected ? max(2, unit * 0.055) : 1)
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.accentColor)
                        .font(.system(size: unit * 0.27, weight: .bold))
                        .padding(unit * 0.07)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
            }
            .foregroundStyle(ink)
            .environment(\.layoutDirection, .leftToRight)
        }
        .aspectRatio(5.0 / 7.0, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var suit: Image {
        switch card.suit {
        case .diamonds: Image(systemName: "suit.diamond.fill")
        case .clubs: Image(systemName: "suit.club.fill")
        case .hearts: Image(systemName: "suit.heart.fill")
        case .spades: Image(systemName: "suit.spade.fill")
        }
    }

    private func corner(_ unit: CGFloat) -> some View {
        VStack(spacing: 0) {
            Text(verbatim: card.rank.label)
                .font(.system(size: unit * 0.29, weight: .bold, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.70)
            suit.font(.system(size: unit * 0.19))
        }
        .frame(width: unit * 0.32)
        .padding(unit * 0.06)
    }
}

/// Deliberately takes no card value, so a hidden face cannot be read from its label.
public struct CardBack: View {
    private let label: String

    public init(label: String) { self.label = label }

    public var body: some View {
        GeometryReader { geometry in
            let unit = geometry.size.width
            let shape = RoundedRectangle(cornerRadius: unit * 0.10, style: .continuous)
            let gold = Color(red: 1, green: 0.84, blue: 0.56)
            ZStack {
                shape.fill(Color(red: 0.03, green: 0.30, blue: 0.30).gradient)
                shape.strokeBorder(.white, lineWidth: unit * 0.045)
                shape.inset(by: unit * 0.09).stroke(gold, lineWidth: unit * 0.018)
                ForEach(0..<3) { index in
                    let size = unit * (0.44 - 0.11 * CGFloat(index))
                    Rectangle().stroke(gold, lineWidth: unit * 0.024)
                        .frame(width: size, height: size)
                        .rotationEffect(.degrees(45))
                }
            }
        }
        .aspectRatio(5.0 / 7.0, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: label))
    }
}
