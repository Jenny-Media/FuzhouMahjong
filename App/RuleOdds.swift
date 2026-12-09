import FuzhouCore
import SwiftUI

@MainActor
enum RuleOdds {
    static func rate(_ share: Double) -> String {
        let locale = GameLanguagePreference.shared.locale
        if share == 0 { return share.formatted(.percent.locale(locale)) }
        if share < 0.0001 {
            let racks = (1 / share).formatted(.number.notation(.compactName)
                .precision(.significantDigits(2)).locale(locale))
            return localizedString("约 \(racks)分之一")
        }
        let percentage = share.formatted(.percent.precision(.fractionLength(2)).locale(locale))
        return localizedString("约 \(percentage)")
    }
}

extension FuzhouRuleset {
    var defaultFlush: FuzhouHouseRules.Flush { self == .pureSuit ? .wildcard : .disabled }
}

@MainActor
extension FuzhouHouseRules.Flush {
    var explanation: String {
        switch self {
        case .disabled: localizedString("同一花色的牌凑齐五组和一对，也可以按普通牌型胡牌。")
        case .wildcard: localizedString("清一色的五组牌和将牌都要是同一花色，已亮出的牌组也算在内。例如，三筒金可以当三万，凑成万字清一色。")
        case .faceValue: localizedString("清一色的五组牌和将牌都要是同一花色。比如三筒是金，算清一色时仍当三筒。普通胡牌时，金仍可代牌。")
        }
    }
}

struct RulesetDetailsPage: View {
    let ruleset: FuzhouRuleset
    let houseRules: FuzhouHouseRules?
    var resetsStreakOnPassingDraw: Bool? = true
    var showsCloseButton = false
    var australianUsedHands: Set<Int>? = nil
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(ruleset.displayTitle(houseRules: houseRules))
                    .font(TeaTheme.display)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("ruleset-details-title")
                if ruleset.isFuzhou {
                    RuleReference(ruleset: ruleset, houseRules: houseRules, resetsStreakOnPassingDraw: resetsStreakOnPassingDraw)
                } else {
                    RegionalRulesGuide(ruleset: ruleset, australianUsedHands: australianUsedHands)
                }
            }
            .padding(TeaTheme.gutter)
            .frame(maxWidth: 700, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .teaBackdrop()
        .navigationTitle("规则详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsCloseButton {
                ToolbarItem(placement: .topBarLeading) {
                    Button("完成") { dismiss() }
                        .accessibilityIdentifier("close-ruleset-details")
                }
            }
        }
        .modifier(HingeSafeContent())
    }
}

private struct RuleReference: View {
    let ruleset: FuzhouRuleset
    let houseRules: FuzhouHouseRules?
    let resetsStreakOnPassingDraw: Bool?

    private var flush: FuzhouHouseRules.Flush { houseRules?.flush ?? ruleset.defaultFlush }
    private var goldIndicators: FuzhouHouseRules.GoldIndicators { houseRules?.goldIndicators ?? .suitedOnly }
    private var odds: FuzhouOpeningOdds { .init(flush: flush, goldIndicators: goldIndicators) }

    var body: some View {
        if ruleset == .legacy {
            legacyCard
        } else {
            VStack(alignment: .leading, spacing: 14) {
                overviewCard
                patternCard
                openingGoldCard
                examplesCard
            }
        }
    }

    private var legacyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("这张牌桌沿用开局时的规则。")
            Divider()
            Text("金牌").font(.headline).foregroundStyle(TeaTheme.brass)
                .accessibilityAddTraits(.isHeader)
            Text("万、筒、条和东南西北、中发白都能翻成金。翻到梅兰竹菊或春夏秋冬中的一张时，这八张花牌都算金。")
                .accessibilityIdentifier("ruleset-gold-detail")
            Text("摸到作金的字牌或花牌，可以留作金，也可以补花。")
            Divider()
            Text("胡牌与计分").font(.headline).foregroundStyle(TeaTheme.brass)
                .accessibilityAddTraits(.isHeader)
            Text("金对用两张金作将，金龙用三张金作刻子。三金倒仍须凑齐胡牌牌型。清一色按普通胡牌计分。")
                .accessibilityIdentifier("ruleset-pattern-detail")
            Text("自摸或抢金由其余三家付分，接炮胡由放炮的人付分。每项得分可在「本局结算」查看。")
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .teaPanel()
    }

    private var overviewCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("规则一览").font(.headline).foregroundStyle(TeaTheme.brass)
                .accessibilityAddTraits(.isHeader)
            Text(flush == .disabled ? localizedString("抢金、三金倒和金雀有特殊加分。清一色按普通胡牌计分。")
                 : localizedString("抢金、三金倒、金雀和清一色有特殊加分。"))
                .accessibilityIdentifier("ruleset-pattern-detail")
            if flush != .disabled {
                Text(flush == .wildcard ? localizedString("算清一色时，金牌可以代牌。")
                     : localizedString("算清一色时，金牌按牌面计算。"))
            }
            Text(goldIndicators.explanation).accessibilityIdentifier("ruleset-gold-detail")
            if houseRules?.keepDealerOnDraw == true {
                Text("庄家胡牌或流局，下一局继续坐庄，连庄次数加一。")
            } else if resetsStreakOnPassingDraw == true {
                Text("庄家胡牌，连庄次数加一。流局换下家坐庄，连庄次数归零。")
            } else if resetsStreakOnPassingDraw == false {
                Text("这张牌桌沿用开局时的规则。庄家胡牌后继续坐庄，流局后由下家坐庄。两种情况都把连庄次数加一。")
            } else {
                Text("庄家胡牌后继续坐庄，流局后由下家坐庄。")
            }
            Text("庄家胡牌时，每连庄一次，每份多得 2 分。")
            Text("\((houseRules?.discardPayment ?? .discarder).ruleDescription)。")
            Text(houseRules?.stackBonuses == true ? localizedString("一手牌符合多项特殊加分时，各项相加。")
                 : localizedString("一手牌符合多项特殊加分时，只取最高的一项。"))
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .teaPanel()
    }

    private var patternCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("起手牌型概率")
                .font(.headline).foregroundStyle(TeaTheme.brass)
                .accessibilityAddTraits(.isHeader)
            Text("闲家抢金按补花后的 16 张加上翻出的牌计算。其余牌型按补花后的 17 张随机牌计算。")
                .font(.footnote).foregroundStyle(TeaTheme.muted)
                .accessibilityIdentifier("rule-odds-method")
            ForEach([WinPattern.robGold, .threeGold, .goldenPair, .pureSuit]) { pattern in
                if let chance = odds.probability(of: pattern) {
                    Divider()
                    rateRow(pattern == .robGold ? localizedString("闲家抢金") : pattern.localizedTitle,
                            detail: patternDetail(pattern),
                            value: RuleOdds.rate(chance), bonus: pattern.bonus)
                        .accessibilityIdentifier("rule-odds-\(pattern.rawValue)")
                }
            }
            if flush != .disabled {
                VStack(alignment: .leading, spacing: 4) {
                    Text("清一色概率对照").font(.subheadline.weight(.semibold))
                    ForEach([FuzhouHouseRules.Flush.wildcard, .faceValue], id: \.self) { option in
                        let comparison = FuzhouOpeningOdds(flush: option, goldIndicators: goldIndicators)
                        if let chance = comparison.probability(of: .pureSuit) {
                            Text("\(option.title) · \(RuleOdds.rate(chance))")
                        }
                    }
                }
                .font(.footnote)
                .foregroundStyle(TeaTheme.muted)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(TeaTheme.feltDark, in: RoundedRectangle(cornerRadius: 9))
                .accessibilityIdentifier("rule-odds-flush-comparison")
            }
            Text("整局的胡牌和流局机会还会随各家的打法变化。")
                .font(.footnote).foregroundStyle(TeaTheme.muted)
        }
        .padding(14)
        .teaPanel()
    }

    private var openingGoldCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("起手摸到金牌的概率").font(.headline).foregroundStyle(TeaTheme.brass)
                .accessibilityAddTraits(.isHeader)
            rateRow(localizedString("至少两张金"), detail: localizedString("金雀要用两张金作将牌，还要凑齐五组牌。"),
                    value: RuleOdds.rate(odds.atLeastTwoGoldInRack))
            Divider()
            rateRow(localizedString("三张金"), detail: localizedString("按补花后、第一张牌摸进来之前的 16 张起手牌计算。"),
                    value: RuleOdds.rate(odds.threeGoldInRack))
            if goldIndicators.includesWinds {
                Divider()
                rateRow(localizedString("翻风牌作金"), detail: localizedString("翻出的金牌是东、南、西或北。"),
                        value: RuleOdds.rate(odds.windIndicatorChance))
            }
            if goldIndicators.includesDragons {
                Divider()
                rateRow(localizedString("翻中发白作金"), detail: localizedString("翻出的金牌是中、发或白。"),
                        value: RuleOdds.rate(odds.dragonIndicatorChance))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("翻出万、筒、条作金时，可用牌共 107 张，其中有 3 张金。")
                if goldIndicators != .suitedOnly {
                    Text("翻出字牌作金时，可用牌共 111 张，其中也有 3 张金。")
                }
            }
            .font(.footnote).foregroundStyle(TeaTheme.muted)
        }
        .padding(14)
        .teaPanel()
    }

    private var examplesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("计分示例").font(.headline).foregroundStyle(TeaTheme.brass)
                .accessibilityAddTraits(.isHeader)
            Text(RuleScoringExample.discard(payment: houseRules?.discardPayment ?? .discarder))
            Text(RuleScoringExample.bonuses(flush: flush, stacks: houseRules?.stackBonuses == true))
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .teaPanel()
    }

    private func patternDetail(_ pattern: WinPattern) -> String {
        switch pattern {
        case .robGold: localizedString("开局翻出的那张牌，按牌面就能帮你凑齐五组牌和一对将牌。")
        case .threeGold: localizedString("自摸时手里有三张金，就能直接胡牌。")
        case .goldenPair: localizedString("凑齐五组牌，并用两张金作将牌。")
        case .pureSuit: flush.explanation
        }
    }

    private func rateRow(_ title: String, detail: String, value: String, bonus: Int? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Text(value).font(.subheadline.monospacedDigit().weight(.semibold)).foregroundStyle(TeaTheme.brass)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(detail).font(.footnote).foregroundStyle(TeaTheme.muted)
            if let bonus {
                Text("特殊加分 +\(bonus)").font(.caption.monospacedDigit()).foregroundStyle(TeaTheme.gain)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

@MainActor
enum RuleScoringExample {
    static func discard(payment: FuzhouHouseRules.DiscardPayment) -> String {
        if payment == .allOpponents {
            return localizedString("例如接炮胡按每份 20 分结算，其余三家各付 20 分，赢家得 60 分。")
        }
        return localizedString("例如接炮胡按每份 20 分结算，放炮的人付 20 分，赢家得 20 分。")
    }

    static func bonuses(flush: FuzhouHouseRules.Flush, stacks: Bool) -> String {
        let pair = WinPattern.goldenPair.bonus
        let pure = WinPattern.pureSuit.bonus
        if flush == .disabled { return localizedString("例如胡成金雀，可额外加 \(pair) 分。") }
        if stacks { return localizedString("例如同一手牌既是金雀又是清一色，两项合计加 \(pair + pure) 分。") }
        return localizedString("例如同一手牌既是金雀又是清一色，只取最高的一项，加 \(pure) 分。")
    }
}
