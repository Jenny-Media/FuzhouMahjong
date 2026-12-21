import CardKit
import PlayTogetherUI
import SwiftUI

extension Color {
    static let tableGreen = Color(red: 0.04, green: 0.37, blue: 0.29)
}

struct CardHome: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let resuming: Bool
    let nearby: () -> Void
    let practice: () -> Void
    let purchase: () -> Void
    let rules: () -> Void

    private let gold = Color(red: 1, green: 0.86, blue: 0.54)
    private let darkInk = Color(red: 0.03, green: 0.17, blue: 0.18)

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let wide = !typeSize.isAccessibilitySize && size.width > 640 && size.width > size.height * 1.18
            let inset: CGFloat = wide ? 24 : 20
            let contentWidth = max(1, min(wide ? 980 : 480, size.width - 2 * inset))
            ScrollView {
                VStack(spacing: wide ? 10 : 22) {
                    header
                    if wide {
                        HStack(spacing: 30) {
                            hero(width: (contentWidth - 30) * 0.48, compact: true)
                            actions
                        }
                    } else {
                        Spacer(minLength: 0)
                        hero(width: contentWidth, compact: size.height < 700)
                        Spacer(minLength: 0)
                        actions
                    }
                }
                .frame(width: contentWidth)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, minHeight: size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background {
                RadialGradient(colors: [.tableGreen, Color(red: 0.03, green: 0.22, blue: 0.21),
                                        Color(red: 0.015, green: 0.105, blue: 0.14)],
                               center: UnitPoint(x: wide ? 0.3 : 0.5, y: 0.40),
                               startRadius: 0, endRadius: max(size.width, size.height) * 0.70)
                    .ignoresSafeArea()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "suit.club.fill").foregroundStyle(gold).accessibilityHidden(true)
            Text("同桌纸牌").font(.headline).foregroundStyle(.white)
            Spacer(minLength: 0)
            GameLanguageButton().tint(.white)
            Button(action: purchase) {
                Text("完整版")
                    .font(.subheadline.bold())
                    .foregroundStyle(gold)
                    .padding(.horizontal, 13).padding(.vertical, 8)
                    .background(.white.opacity(0.08), in: Capsule())
                    .frame(minHeight: 44)
            }
            .accessibilityIdentifier("card-access")
        }
    }

    private func hero(width: CGFloat, compact: Bool) -> some View {
        let faceWidth = min(width * 0.285, compact ? 74 : 138)
        return VStack(spacing: compact ? 7 : 14) {
            fan(width: faceWidth)
            Text("大老二")
                .font(.system(.largeTitle, design: .serif, weight: .black))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 12) {
                Image(systemName: "suit.diamond.fill").font(.caption)
                Text("4 人 · 52 张牌").font(.subheadline.weight(.semibold))
                Image(systemName: "suit.diamond.fill").font(.caption)
            }
            .foregroundStyle(gold)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("4 人 · 52 张牌")
        }
        .frame(width: width)
    }

    private func fan(width: CGFloat) -> some View {
        let suits: [CardSuit] = [.diamonds, .clubs, .hearts, .spades, .hearts]
        let ranks: [CardRank] = [.ten, .jack, .queen, .king, .ace]
        return ZStack {
            ForEach(suits.indices, id: \.self) { n in
                let index = CGFloat(n - 2)
                CardFace(.init(rank: ranks[n], suit: suits[n]), label: "")
                    .frame(width: width, height: width * 1.4)
                    .shadow(color: .black.opacity(0.38), radius: 5, x: -3, y: 6)
                    .rotationEffect(.degrees(Double(n - 2) * 13))
                    .offset(x: index * width * 0.43, y: (index * index - 2) * width * 0.056)
            }
        }
        .frame(height: width * 1.94)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    private var actions: some View {
        VStack(spacing: 12) {
            option("电脑陪练", detail: resuming ? "继续上次的牌局" : "与三位电脑牌友对局",
                   symbol: resuming ? "play.fill" : "suit.spade.fill",
                   primary: true, id: "card-practice", action: practice)
            option("附近牌局", detail: "邀请牌友，或免费加入", symbol: "person.3.fill",
                   primary: false, id: "card-nearby", action: nearby)
            Button(action: rules) {
                Label("查看玩法与计分", systemImage: "book")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white).frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("card-rules")
        }
    }

    private func option(_ title: LocalizedStringKey, detail: LocalizedStringKey, symbol: String,
                        primary: Bool, id: String, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: 19)
        return Button(action: action) {
            HStack(spacing: 14) {
                if !typeSize.isAccessibilitySize {
                    Image(systemName: symbol)
                        .font(.title2)
                        .frame(width: 40)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.title3.bold())
                    Text(detail).font(.subheadline).opacity(0.90)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward").font(.footnote.bold()).accessibilityHidden(true)
            }
            .foregroundStyle(primary ? darkInk : .white)
            .padding(.horizontal, 18).padding(.vertical, 15)
            .background((primary ? gold : .white.opacity(0.11)).gradient, in: shape)
            .overlay(shape.strokeBorder(.white.opacity(primary ? 0.54 : 0.25)))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

struct CardRules: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("开局") { Text(TableSetup.rules) }
                Section("牌型") {
                    Text("跟牌必须张数相同且更大。五张牌从小到大为顺子、同花、葫芦、四带一、同花顺。顺子中 A 只能作大牌，2 不参与。")
                    Text("不出后仍可跟牌。三家连续不出，最后出牌的人可以重新选择牌型。")
                }
                Section("计分") {
                    Text("先出完手牌的人获胜。其余玩家每张余牌扣 1 分，剩 8 到 12 张时翻倍，剩 13 张时计三倍。赢家获得这些分数。")
                    Text("原班人马续局或重连时保留总分。释放或更换座位时，所有人从当前手牌重新计分。")
                }
                Section("理牌") {
                    Text("轻点手牌选择或取消。拖动一张牌或已选牌组到桌上即可出牌，也可以选好后点“出牌”。在理牌菜单中可移动单张牌。提示只会选牌。")
                }
            }
            .navigationTitle("大老二")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }.accessibilityIdentifier("card-close-rules")
                }
            }
        }
    }
}
