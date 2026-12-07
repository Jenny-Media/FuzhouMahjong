import FuzhouCore
import SwiftUI

@MainActor
func variantText(_ key: String) -> String {
    localizedString(LocalizedStringResource(String.LocalizationValue(key), table: "Variants"))
}

struct RegionalRulesGuide: View {
    let ruleset: FuzhouRuleset

    var body: some View {
        let (prefix, sourceURL) = switch ruleset {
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
        default:
            ("variant.hk", "https://www.hkmahjong.org/rules?lang=en")
        }
        VStack(alignment: .leading, spacing: 14) {
            guideCard("variant.setup", "\(prefix).deal")
            guideCard("variant.play", "\(prefix).turn")
            guideCard("variant.scoring", "\(prefix).score")
            guideCard("variant.example", "\(prefix).example")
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
