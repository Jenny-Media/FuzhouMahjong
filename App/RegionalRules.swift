import FuzhouCore
import SwiftUI

@MainActor
func variantText(_ key: String, locale: Locale? = nil) -> String {
    localizedString(LocalizedStringResource(String.LocalizationValue(key), table: "Variants"), locale: locale)
}

extension FuzhouRuleset {
    var readyDeclarationPrefix: String {
        switch self {
        case .shanghaiKnocking: "variant.sh"
        case .harbin: "variant.hb"
        case .changsha: "variant.cs"
        case .riichi, .sanma: "variant.riichi"
        case .australianWA: "variant.wa"
        case .britishClassical: "variant.gb"
        case .hongKongModern16: "variant.hk16"
        default: "variant.tw"
        }
    }
}

struct RegionalRulesGuide: View {
    let ruleset: FuzhouRuleset
    var australianUsedHands: Set<Int>? = nil
    @Environment(GameLanguagePreference.self) private var language

    var body: some View {
        let usesChineseReference = language.activeLanguage == .simplifiedChinese || language.activeLanguage == .traditionalChinese
        let (prefix, sourceURL) = switch ruleset {
        case .hongKongClassical:
            ("variant.hk", usesChineseReference
                ? "https://docs.google.com/document/d/1TgdYpE_5Qiht_lBco3BqN_ijZJDRWugwzRzv946raq0/edit?usp=sharing"
                : "https://docs.google.com/document/d/1a66AhGRZE6IJmA_nd-C7gIQfSJ7sXo_2-c4XgVnMpTQ/edit?usp=sharing")
        case .sichuanBloodBattle:
            ("variant.sc", "https://worldmahjongtour.live/tournament-rules-sichuan-mahjong/")
        case .sichuanBloodFlow:
            ("variant.flow", "https://hi8.com/g/sichuanmajiang/guize")
        case .taiwanese16:
            ("variant.tw", "https://mahjongmasters.com/zh/rules/")
        case .zungJung:
            ("variant.zj", "https://www.zj-mahjong.info/zj33_rules_eng.html")
        case .singapore:
            ("variant.sg", "https://singaporemahjong.com/rules/")
        case .shanghaiKnocking:
            ("variant.sh", "https://hi8.com/g/shanghaimajiang")
        case .dutchNTS:
            ("variant.nts", "https://mahjongbond.org/spelregels/")
        case .hangzhou:
            ("variant.hz", "https://wap.gameabc.com/rule/329/nMah2.html")
        case .tianjin:
            ("variant.tj", "https://game.haiyong.site/tjmj/rules.html")
        case .harbin:
            ("variant.hb", "https://www.jj.cn/news/320/20111024100300019327.shtml")
        case .changsha:
            ("variant.cs", "https://hi8.com/g/changshamajiang")
        case .riichi:
            ("variant.riichi", "https://www.worldriichi.org/wrc-rules")
        case .sanma:
            ("variant.sanma", "https://tenhou.net/man/#RULE")
        case .filipinoManila:
            ("variant.manila", "https://mahjlife.com/wp-content/uploads/2023/09/MahjLife_FilipinoMahjongQuickReferenceManilla.pdf")
        case .australianWA:
            ("variant.wa", "https://www.mahjongwa.org.au/2025-rules")
        case .malaysianKL:
            ("variant.kl", "https://jommahjong.com/rules/malaysian-three-player-mahjong")
        case .xiamen:
            ("variant.xm", "https://m.tdqp8.com/Home/Info/10654.html")
        case .vietnameseClassical:
            ("variant.vn", "https://mahjongarchive.com/variant-vietnamese")
        case .britishClassical:
            ("variant.gb", "https://mahjongbritishrules.wordpress.com/the-game/playing-the-game/")
        case .hongKongModern16:
            ("variant.hk16", usesChineseReference
                ? "https://docs.google.com/document/d/11WYyoWnJqe5eYpx-7DHE3OpvSRBwQd2NVcN9Ukcohyc/edit?usp=sharing"
                : "https://docs.google.com/document/d/1_TNf3YYWCCi5Z-SMssIRSB0dRPjfMCvbkTp5cCjLv9A/edit?usp=sharing")
        case .ningbo:
            ("variant.nb", "https://m.tcy365.com/news/d9427.html")
        case .mcr:
            ("variant.mcr", "https://varbergmahjong.se/templates/wmo-mcr-en-2006.pdf")
        case .wuhan:
            ("variant.wh", "https://www.gameabc.com/news/201708/4249.html")
        case .nanchang:
            ("variant.nc", "https://m.tcy365.com/news/d25802.html")
        case .guangdongPushDown:
            ("variant.gd", "https://www.jj.cn/news/320/20111025103000019369.shtml")
        case .americanNMJL:
            ("variant.american", "https://nationalmahjonggleague.org/store.aspx")
        case .wrightPatterson:
            ("variant.wright", "https://wrightpattersonosc.org/mah-jongg.html")
        default:
            ("variant.hk", "https://www.hkmahjong.org/rules?lang=en")
        }
        VStack(alignment: .leading, spacing: 14) {
            guideCard("variant.setup", "\(prefix).deal")
            guideCard("variant.play", "\(prefix).turn")
            guideCard("variant.scoring", "\(prefix).score")
            guideCard("variant.example", "\(prefix).example")
            if ruleset == .vietnameseClassical {
                VStack(alignment: .leading, spacing: 8) {
                    Text(variantText("variant.vn.khung")).font(.headline).foregroundStyle(TeaTheme.brass)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("vietnamese-khung-guide")
                    ForEach(1...8, id: \.self) { rank in
                        let kind = TileKind(.khung, rank)
                        HStack(spacing: 10) {
                            TileFace(kind: kind).frame(width: 24, height: 33).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(kind.spokenName).font(.subheadline.weight(.semibold))
                                Text(variantText("variant.vn.khungUse.\(rank)")).font(.footnote)
                            }
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .teaPanel()
            }
            if ruleset == .australianWA {
                AustralianHandSheets(used: australianUsedHands ?? [])
                if let sheets = URL(string: "https://www.mahjongwa.org.au/2025-gamesscoresheet") {
                    Link(variantText("variant.wa.sheets"), destination: sheets)
                        .foregroundStyle(TeaTheme.brass)
                }
            }
            if let source = URL(string: sourceURL) {
                Link(variantText("variant.reference"), destination: source)
                    .foregroundStyle(TeaTheme.brass)
            }
        }
        .accessibilityIdentifier("regional-rules-guide")
    }

    private func guideCard(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(variantText(title))
                .font(.headline).foregroundStyle(TeaTheme.brass)
                .accessibilityAddTraits(.isHeader)
            Text(variantText(text))
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .teaPanel()
    }
}

@MainActor
func australianHandLabel(_ number: Int) -> String {
    let section = variantText(number <= 16 ? "variant.wa.half" : "variant.wa.limit")
    let index = ((number - 1) % 16 + 1).formatted(.number.locale(GameLanguagePreference.shared.locale))
    return "\(section) · \(index)"
}

private struct AustralianHandSheets: View {
    let used: Set<Int>
    private let closed: Set<Int> = [1, 3, 5, 6, 10, 11, 12, 13, 16, 23, 25, 27]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(variantText("variant.wa.shapeKey"))
            Text(variantText("variant.wa.exposureKey"))
            sheet("variant.wa.half", ranges: 1...16)
            sheet("variant.wa.limit", ranges: 17...32)
        }
        .font(.footnote)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .teaPanel()
        .accessibilityIdentifier("australian-hand-sheets")
    }

    private func sheet(_ title: String, ranges: ClosedRange<Int>) -> some View {
        DisclosureGroup(variantText(title)) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(ranges, id: \.self) { number in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(australianHandLabel(number)).font(.subheadline.weight(.semibold))
                            if used.contains(number) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(TeaTheme.brass)
                                    .accessibilityLabel(variantText("variant.wa.used"))
                            }
                        }
                        Text(variantText("variant.wa.form.\(number)"))
                        let exposure = closed.contains(number) ? "variant.wa.closed"
                            : number >= 29 ? "variant.wa.exposeChows" : "variant.wa.exposePungs"
                        Text(variantText(exposure)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.vertical, 8)
        }
    }
}
