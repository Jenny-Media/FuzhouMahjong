import CardKit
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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 10) {
                    Image(systemName: "suit.club.fill").foregroundStyle(.tint)
                    Text("同桌纸牌").font(.title3.bold())
                    Spacer()
                    Button("完整版", action: purchase).font(.subheadline.bold())
                        .accessibilityIdentifier("card-access")
                }
                .frame(minHeight: 44)
                banner
                VStack(spacing: 14) {
                    option("附近牌局", detail: "邀请牌友，或免费加入", symbol: "person.3.fill",
                           primary: true, id: "card-nearby", action: nearby)
                    option("电脑陪练", detail: resuming ? "继续上次的牌局" : "与三位电脑牌友对局",
                           symbol: "cpu", primary: false, id: "card-practice", action: practice)
                }
                Button(action: rules) {
                    Label("查看玩法与计分", systemImage: "book")
                        .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }
                .accessibilityIdentifier("card-rules")
                Text(TableSetup.rules).font(.footnote).foregroundStyle(.secondary).lineSpacing(3)
            }
            .padding(22)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
    }

    private var banner: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("大老二").font(.system(.largeTitle, design: .serif, weight: .bold))
            Text("4 人 · 52 张牌").font(.subheadline.weight(.semibold))
        }
        .foregroundStyle(.white)
        .padding(.vertical, 22)
        .padding(.leading, 22)
        .padding(.trailing, typeSize.isAccessibilitySize ? 22 : 144)
        .frame(maxWidth: .infinity, minHeight: 212, alignment: .leading)
        .background(alignment: .trailing) {
            if !typeSize.isAccessibilitySize {
                fan
                    .frame(width: 138, height: 212, alignment: .trailing)
                    .clipped()
                    .accessibilityHidden(true)
            }
        }
        .background(LinearGradient(colors: [Color(red: 0.02, green: 0.19, blue: 0.15), .tableGreen],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 26))
    }

    private var fan: some View {
        ZStack {
            let suits: [CardSuit] = [.spades, .hearts, .diamonds]
            let ranks: [CardRank] = [.ace, .king, .three]
            ForEach(suits.indices, id: \.self) { n in
                CardFace(.init(rank: ranks[n], suit: suits[n]), label: "")
                    .frame(width: 106, height: 148)
                    .shadow(color: .black.opacity(0.36), radius: 5, y: 3)
                    .rotationEffect(.degrees(Double(n - 1) * 18), anchor: .bottom)
                    .offset(x: CGFloat(n) * 10)
            }
        }
        .scaleEffect(0.84, anchor: .trailing)
        .offset(x: -16, y: 18)
    }

    private func option(_ title: LocalizedStringKey, detail: LocalizedStringKey, symbol: String,
                        primary: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: symbol).font(.title2).frame(width: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    Text(detail).font(.subheadline).opacity(0.84)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.bold())
            }
            .foregroundStyle(primary ? Color.white : .primary)
            .padding(.horizontal, 19).padding(.vertical, 17)
            .background(primary ? Color.tableGreen : Color(uiColor: .secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 20))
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
                    Text("轻点手牌选择或取消。选择一张牌后可在理牌菜单中移动它。提示只会选牌，确认出牌后才会发给牌友。")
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
