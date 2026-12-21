import FuzhouCore
import SwiftUI

@MainActor
extension FuzhouRuleset {
    var title: String { title(locale: nil) }

    func title(locale: Locale?) -> String {
        switch self {
        case .pureSuit: localizedString("清一色加分", locale: locale)
        case .oldThree: localizedString("清一色不加分", locale: locale)
        case .legacy: localizedString("旧版存档规则", locale: locale)
        case .hongKongClassical: variantText("variant.hk.title", locale: locale)
        case .sichuanBloodBattle: variantText("variant.sc.title", locale: locale)
        case .sichuanBloodFlow: variantText("variant.flow.title", locale: locale)
        case .taiwanese16: variantText("variant.tw.title", locale: locale)
        case .zungJung: variantText("variant.zj.title", locale: locale)
        case .singapore: variantText("variant.sg.title", locale: locale)
        case .shanghaiKnocking: variantText("variant.sh.title", locale: locale)
        case .dutchNTS: variantText("variant.nts.title", locale: locale)
        case .hangzhou: variantText("variant.hz.title", locale: locale)
        case .tianjin: variantText("variant.tj.title", locale: locale)
        case .harbin: variantText("variant.hb.title", locale: locale)
        case .changsha: variantText("variant.cs.title", locale: locale)
        case .riichi: variantText("variant.riichi.title", locale: locale)
        case .sanma: variantText("variant.sanma.title", locale: locale)
        case .filipinoManila: variantText("variant.manila.title", locale: locale)
        case .australianWA: variantText("variant.wa.title", locale: locale)
        case .malaysianKL: variantText("variant.kl.title", locale: locale)
        case .xiamen: variantText("variant.xm.title", locale: locale)
        case .guangdongPushDown: variantText("variant.gd.title", locale: locale)
        case .nanchang: variantText("variant.nc.title", locale: locale)
        case .wuhan: variantText("variant.wh.title", locale: locale)
        case .mcr: variantText("variant.mcr.title", locale: locale)
        case .ningbo: variantText("variant.nb.title", locale: locale)
        case .vietnameseClassical: variantText("variant.vn.title", locale: locale)
        case .britishClassical: variantText("variant.gb.title", locale: locale)
        case .hongKongModern16: variantText("variant.hk16.title", locale: locale)
        case .americanNMJL: variantText("variant.american.title", locale: locale)
        case .wrightPatterson: variantText("variant.wright.title", locale: locale)
        }
    }

    func displayTitle(houseRules: FuzhouHouseRules?) -> String {
        houseRules.map { $0.name.isEmpty ? localizedString("自定义规则预览") : $0.name } ?? title
    }

    var summary: String {
        switch self {
        case .pureSuit: localizedString("抢金、三金倒、金雀、清一色加分")
        case .oldThree: localizedString("抢金、三金倒、金雀加分")
        case .legacy: localizedString("早期单机牌局沿用的玩法")
        case .hongKongClassical: variantText("variant.hk.summary")
        case .sichuanBloodBattle: variantText("variant.sc.summary")
        case .sichuanBloodFlow: variantText("variant.flow.summary")
        case .taiwanese16: variantText("variant.tw.summary")
        case .zungJung: variantText("variant.zj.summary")
        case .singapore: variantText("variant.sg.summary")
        case .shanghaiKnocking: variantText("variant.sh.summary")
        case .dutchNTS: variantText("variant.nts.summary")
        case .hangzhou: variantText("variant.hz.summary")
        case .tianjin: variantText("variant.tj.summary")
        case .harbin: variantText("variant.hb.summary")
        case .changsha: variantText("variant.cs.summary")
        case .riichi: variantText("variant.riichi.summary")
        case .sanma: variantText("variant.sanma.summary")
        case .filipinoManila: variantText("variant.manila.summary")
        case .australianWA: variantText("variant.wa.summary")
        case .malaysianKL: variantText("variant.kl.summary")
        case .xiamen: variantText("variant.xm.summary")
        case .guangdongPushDown: variantText("variant.gd.summary")
        case .nanchang: variantText("variant.nc.summary")
        case .wuhan: variantText("variant.wh.summary")
        case .mcr: variantText("variant.mcr.summary")
        case .ningbo: variantText("variant.nb.summary")
        case .vietnameseClassical: variantText("variant.vn.summary")
        case .britishClassical: variantText("variant.gb.summary")
        case .hongKongModern16: variantText("variant.hk16.summary")
        case .americanNMJL: variantText("variant.american.summary")
        case .wrightPatterson: variantText("variant.wright.summary")
        }
    }
}

struct RuleGuide: View {
    let showsCloseButton: Bool
    let ruleset: FuzhouRuleset
    let houseRules: FuzhouHouseRules?
    let resetsStreakOnPassingDraw: Bool
    let australianUsedHands: Set<Int>?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var lesson = RuleLesson.turn
    @State private var claim = Claim.chow
    @State private var phase = 0
    @State private var replay = 0
    @State private var showsRulesetDetails = false
    @State private var showsGesturePractice = false
    @AccessibilityFocusState private var lessonFocused: Bool

    init(startingAt lesson: RuleLesson = .turn, showsCloseButton: Bool = false,
         ruleset: FuzhouRuleset = .pureSuit, houseRules: FuzhouHouseRules? = nil, resetsStreakOnPassingDraw: Bool = true,
         australianUsedHands: Set<Int>? = nil) {
        self.showsCloseButton = showsCloseButton
        self.ruleset = ruleset
        self.houseRules = houseRules
        self.resetsStreakOnPassingDraw = resetsStreakOnPassingDraw
        self.australianUsedHands = australianUsedHands
        _lesson = State(initialValue: lesson)
    }

    var body: some View {
        if ruleset.isFuzhou {
            fuzhouGuide
        } else {
            RulesetDetailsPage(ruleset: ruleset, houseRules: nil, showsCloseButton: showsCloseButton,
                               australianUsedHands: australianUsedHands)
        }
    }

    private var fuzhouGuide: some View {
        let frames = lesson.frames(claim: claim)
        let title = ruleset.displayTitle(houseRules: houseRules)
        let wide = verticalSizeClass == .compact && !typeSize.isAccessibilitySize
        let layout = wide
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 20))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 16))

        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("玩法 · \(title)")
                    .font(.caption.weight(.semibold)).foregroundStyle(TeaTheme.brass)
                    .accessibilityIdentifier("active-ruleset")
                Text(lesson.title).font(TeaTheme.display)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("rule-lesson-title")
                    .accessibilityFocused($lessonFocused)
                if !frames.isEmpty {
                    let frame = frames[reduceMotion ? frames.count - 1 : min(phase, frames.count - 1)]
                    layout {
                        VStack(alignment: .trailing, spacing: 6) {
                            if lesson == .claims {
                                Picker("吃、碰、杠示例", selection: $claim) {
                                    ForEach(Claim.allCases, id: \.self) { Text($0.title).tag($0) }
                                }
                                .pickerStyle(.segmented)
                                .accessibilityIdentifier("rule-claim-picker")
                            }
                            RuleDiagram(frame: frame, description: frames[frames.count - 1].description)
                                .id(Example(lesson: lesson, claim: claim))
                            if !reduceMotion {
                                Button("重播", systemImage: "arrow.counterclockwise") { replay += 1 }
                                    .buttonStyle(TeaButtonStyle(prominent: false))
                                    .accessibilityIdentifier("rule-replay")
                            }
                        }
                        .frame(maxWidth: wide ? 360 : .infinity)

                        VStack(alignment: .leading, spacing: 10) {
                            Text(lesson.explanation(claim: claim, ruleset: ruleset, indicators: houseRules?.goldIndicators ?? .suitedOnly))
                            if lesson != .gold {
                                Text(lesson.detail(for: ruleset, houseRules: houseRules))
                                    .font(.subheadline).foregroundStyle(TeaTheme.muted)
                            }
                            if lesson == .turn || lesson == .claims {
                                Button("手势练习", systemImage: "hand.draw") { showsGesturePractice = true }
                                    .buttonStyle(TeaButtonStyle(prominent: false))
                                    .accessibilityIdentifier("rule-gesture-practice")
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .teaPanel()
                    }
                }
                if lesson == .gold {
                    robGoldExample
                    Text(lesson.detail(for: ruleset, houseRules: houseRules))
                        .font(.subheadline).foregroundStyle(TeaTheme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .teaPanel()
                }
            }
            .padding(TeaTheme.gutter)
            .frame(maxWidth: 790)
            .frame(maxWidth: .infinity)
        }
        .id(lesson)
        .teaBackdrop()
        .navigationTitle("玩法教程")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsCloseButton {
                ToolbarItem(placement: .topBarLeading) { Button("完成") { dismiss() } }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu("玩法目录", systemImage: "list.bullet") {
                    ForEach(RuleLesson.allCases, id: \.self) { page in
                        Button(page.title) { open(page) }
                    }
                    Button("手势练习", systemImage: "hand.draw") { showsGesturePractice = true }
                        .accessibilityIdentifier("rule-contents-gesture-practice")
                    Button("规则详情") { showsRulesetDetails = true }
                        .accessibilityIdentifier("tutorial-ruleset-details")
                }
                .accessibilityIdentifier("rule-contents")
            }
        }
        .navigationDestination(isPresented: $showsRulesetDetails) {
            RulesetDetailsPage(ruleset: ruleset, houseRules: houseRules, resetsStreakOnPassingDraw: resetsStreakOnPassingDraw)
        }
        .fullScreenCover(isPresented: $showsGesturePractice) { GesturePractice() }
        .safeAreaInset(edge: .bottom, spacing: 0) { navigation }
        .modifier(HingeSafeContent())
        .task(id: Playback(example: Example(lesson: lesson, claim: claim), replay: replay,
                           reduceMotion: reduceMotion)) {
            phase = 0
            await Task.yield()
            guard !Task.isCancelled else { return }
            lessonFocused = true
            guard !reduceMotion, frames.count > 1 else { return }
            for next in 1..<frames.count {
                do { try await Task.sleep(for: .milliseconds(760)) }
                catch { return }
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.38)) { phase = next }
            }
        }
    }

    private var robGoldExample: some View {
        let legacy = ruleset == .legacy
        let reveal = RuleTile(1, .circles, 2, gold: true)
        let trade = RuleTile(2, .bamboo, 9)
        let claimed = RuleTile(3, .circles, 2, gold: true, highlighted: true)
        let hand = [claimed, RuleTile(4, .circles, 3), RuleTile(5, .circles, 4)]
        let top = legacy
            ? RuleLane("开出的二筒", [reveal])
            : RuleLane("翻出二筒，庄家换出九条", groups: [[reveal], [trade]])
        let frame = RuleFrame(top: top, bottom: RuleLane("用二、三、四筒组成顺子", hand))

        return VStack(alignment: .leading, spacing: 10) {
            Text("抢金示例")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("rob-gold-example")
            RuleDiagram(frame: frame, description: frame.description)
                .accessibilityIdentifier("rob-gold-diagram")
            Text(legacy
                 ? localizedString("其他四组和一对已经凑齐。庄家和闲家都可以直接拿翻出的二筒，与手里的三筒、四筒组成最后一组。")
                 : localizedString("其他四组和一对已经凑齐。庄家打出九条，换进翻出的二筒，与手里的三筒、四筒组成最后一组。闲家直接拿翻出的二筒。"))
                .font(.subheadline)
        }
        .padding(16)
        .teaPanel()
    }

    private var navigation: some View {
        Group {
            if typeSize.isAccessibilitySize {
                navigationButtons.labelStyle(.iconOnly)
            } else {
                navigationButtons.labelStyle(.titleOnly)
            }
        }
        .lineLimit(2)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, TeaTheme.gutter)
        .padding(.vertical, 6)
        .teaFooter()
    }

    private var navigationButtons: some View {
        HStack(spacing: 8) {
            if let previous = RuleLesson(rawValue: lesson.rawValue - 1) {
                Button("上一步", systemImage: "chevron.backward") { open(previous) }
                    .buttonStyle(TeaButtonStyle(prominent: false))
                    .accessibilityIdentifier("rule-previous")
            }
            Spacer(minLength: 0)
            if let next = RuleLesson(rawValue: lesson.rawValue + 1) {
                Button("下一步", systemImage: "chevron.forward") { open(next) }
                    .buttonStyle(TeaButtonStyle())
                    .accessibilityIdentifier("rule-next")
            } else {
                Button("规则详情", systemImage: "list.bullet.rectangle") { showsRulesetDetails = true }
                    .buttonStyle(TeaButtonStyle())
                    .accessibilityIdentifier("rule-next")
            }
        }
    }

    private func open(_ page: RuleLesson) {
        lessonFocused = false
        phase = 0
        lesson = page
    }

    private struct Example: Hashable {
        let lesson: RuleLesson
        let claim: Claim
    }

    private struct Playback: Hashable {
        let example: Example
        let replay: Int
        let reduceMotion: Bool
    }
}

private struct RuleDiagram: View {
    let frame: RuleFrame
    let description: String
    @Namespace private var tileMotion
    @ScaledMetric(relativeTo: .caption) private var diagramHeight: CGFloat = 166

    var body: some View {
        GeometryReader { geometry in
            let width = min(28, max(12, (geometry.size.width - 20) / 10))
            VStack(spacing: 12) {
                lane(frame.top, width: width)
                lane(frame.bottom, width: width)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: diagramHeight)
        .foregroundStyle(TeaTheme.feltInk)
        .modifier(Felt(inlaid: true))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("牌张示例")
        .accessibilityValue(description)
    }

    private func lane(_ lane: RuleLane, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(lane.title).font(.caption.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                ForEach(lane.groups.indices, id: \.self) { index in
                    HStack(spacing: 2) {
                        ForEach(lane.groups[index]) { tile in
                            Group {
                                if let kind = tile.kind {
                                    TileFace(kind: kind, gold: tile.gold, selected: tile.highlighted)
                                } else {
                                    TileBack()
                                }
                            }
                            .frame(width: width, height: width / TileFace.artworkAspectRatio)
                            .matchedGeometryEffect(id: tile.id, in: tileMotion)
                        }
                    }
                }
            }
            .frame(height: width / TileFace.artworkAspectRatio)
            .transition(.opacity)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

enum RuleLesson: Int, CaseIterable, Identifiable {
    var id: Int { rawValue }
    case turn, flowers, claims, gold, winning

    @MainActor var title: String {
        switch self {
        case .turn: localizedString("摸牌与出牌")
        case .flowers: localizedString(.init("ruleLesson.flowers", defaultValue: "补花"))
        case .claims: localizedString("吃、碰、杠")
        case .gold: localizedString("金牌与抢金")
        case .winning: localizedString("怎样胡牌")
        }
    }

    @MainActor fileprivate func explanation(claim: Claim, ruleset: FuzhouRuleset, indicators: FuzhouHouseRules.GoldIndicators) -> String {
        switch self {
        case .turn:
            let deal: String
            if ruleset == .legacy {
                deal = localizedString("开局每人拿 16 张牌，补花、开金后由庄家先摸牌。")
            } else {
                deal = indicators.revealsBeforeFlowers
                    ? localizedString("开局每人拿 16 张牌，庄家再拿一张，叫坎门。先开金，再补花。本局作金的字牌留在手中。")
                    : localizedString("开局每人拿 16 张牌，庄家再拿一张，叫坎门。接着补花，再开金。")
            }
            let turnOrder = localizedString("庄家先出牌，之后按逆时针行牌。上家出牌后，如果没人吃、碰、杠或胡，游戏会自动帮你摸一张。没牌可摸时，这局流局。吃、碰后直接出牌，杠后先补一张。")
            return [deal, turnOrder].joined(separator: "\n\n")
        case .flowers:
            return localizedString("东南西北、中发白、梅兰竹菊、春夏秋冬通常都算花牌。摸到花牌时，先亮出来，再从牌尾补一张。图中亮出的是梅，补到的是三筒。")
        case .claims:
            return claim.explanation
        case .gold:
            return localizedString("开局翻一张牌来定本局的金牌。胡牌时，手里的金牌可以代替别的牌。图中用二筒金代替七万，组成六万、七万、八万的顺子。")
        case .winning:
            return localizedString("普通胡牌需要凑齐五组牌和一对相同的牌。这一对叫将牌。每组可以是同一花色连着的三张牌（顺子）、三张相同的牌（刻子），或者一组杠。")
        }
    }

    @MainActor func detail(for ruleset: FuzhouRuleset, houseRules: FuzhouHouseRules?) -> String {
        let indicators = houseRules?.goldIndicators ?? .suitedOnly
        switch self {
        case .turn:
            let discard = localizedString("点一张牌，再点「出牌」，也可以直接向上滑出。刚摸到的牌还可以斜向桌面中央滑出。")
            return [discard, houseRules?.summary].compactMap { $0 }.joined(separator: "\n\n")
        case .flowers:
            if ruleset == .legacy {
                return localizedString("摸到也算金牌的花牌时，可以留作金牌，也可以选择补花。")
            }
            let turnOrder = localizedString("开局从庄家开始轮流补花。如果补到的还是花牌，等其他玩家补完这一轮再补。")
            let flowerTypes = indicators == .suitedOnly ? localizedString("这套玩法共有 36 张花牌。")
                : localizedString("翻出字牌当金时，同样的字牌留作金牌。")
            return [turnOrder, flowerTypes].joined(separator: "\n\n")
        case .claims:
            let gestures = localizedString("轻点高亮的手牌可以查看牌组。只有一种组合时，向上滑动高亮牌就能吃、碰或杠。有多种组合时，先选牌组。")
            let priority = ruleset == .legacy
                ? localizedString("多人要同一张牌时，先看胡牌，再看碰或杠，最后才是吃。")
                : localizedString("多人要同一张牌时，先看胡牌，再看碰或杠，最后才是吃。有多人要胡时，金雀优先。同等优先级下，按出牌顺序取排在前面的一家。")
            return [gestures, priority].joined(separator: "\n\n")
        case .gold:
            return goldDetail(ruleset: ruleset, indicators: indicators)
        case .winning:
            if ruleset == .legacy {
                return localizedString("已经亮出的牌组也算在五组里。自己摸到胡牌的那张牌叫自摸。用别人刚打出的牌胡牌叫接炮。")
            }
            return localizedString("已经亮出的牌组也算在五组里。自摸时，手里集齐三张金就能直接胡，这叫三金倒。胡牌时用两张金作将牌，叫金雀。点「规则详情」可查看各牌型的加分和计分示例。")
        }
    }

    @MainActor private func goldDetail(ruleset: FuzhouRuleset, indicators: FuzhouHouseRules.GoldIndicators) -> String {
        let legacy = ruleset == .legacy
        let reveal = legacy ? localizedString("翻到梅兰竹菊或春夏秋冬中的一张时，这八张花牌都算金牌。")
            : indicators.explanation
        let use = localizedString("手里的金牌不能用来吃、碰或杠。自己打出金牌后，这局只能自摸。别人打出的金牌也不能拿来胡牌。")
        let claim = localizedString("开金后，如果翻出的牌能按牌面凑齐五组牌和一对将牌，就可以抢金。")
        let swap = legacy ? localizedString("庄家和闲家都把翻出的牌直接加进手牌。")
            : localizedString("庄家要先选一张牌打出，再用翻出的牌补上。闲家直接加上翻出的牌。")
        var paragraphs = [reveal, use, localizedString("\(claim)\(swap)")]
        if indicators != .suitedOnly {
            paragraphs.append(localizedString("翻到字牌作金的这一局没有抢金。"))
        }
        return paragraphs.joined(separator: "\n\n")
    }

    fileprivate func frames(claim: Claim) -> [RuleFrame] {
        switch self {
        case .turn:
            let hand = [RuleTile(1, .characters, 2), RuleTile(2, .characters, 3), RuleTile(3, .circles, 6)]
            let draw = RuleTile(4, .bamboo, 7, highlighted: true)
            return [
                RuleFrame(top: RuleLane("牌山", [RuleTile(4)]), bottom: RuleLane("手牌示例", hand)),
                RuleFrame(top: RuleLane("牌山"), bottom: RuleLane("摸到七条", hand + [draw])),
                RuleFrame(top: RuleLane("打出六筒", [hand[2]]),
                          bottom: RuleLane("留下刚摸的七条", Array(hand.prefix(2)) + [RuleTile(4, .bamboo, 7)]))
            ]
        case .flowers:
            let flower = RuleTile(1, .flower, 1, highlighted: true)
            let hand = [RuleTile(2, .characters, 7), RuleTile(3, .bamboo, 4)]
            return [
                RuleFrame(top: RuleLane("补牌区", [RuleTile(4)]), bottom: RuleLane("摸到梅", hand + [flower])),
                RuleFrame(top: RuleLane("亮出梅", [flower]),
                          bottom: RuleLane("补进三筒", hand + [RuleTile(4, .circles, 3, highlighted: true)]))
            ]
        case .claims:
            return claim.frames
        case .gold:
            let reveal = RuleTile(1, .circles, 2, gold: true)
            let wild = RuleTile(2, .circles, 2, gold: true)
            let six = RuleTile(3, .characters, 6)
            let eight = RuleTile(4, .characters, 8)
            return [
                RuleFrame(top: RuleLane("本局金牌", [reveal]),
                          bottom: RuleLane("手牌示例", [six, eight, wild])),
                RuleFrame(top: RuleLane("本局金牌", [reveal]),
                          bottom: RuleLane("金牌代替七万", [six, wild, eight]))
            ]
        case .winning:
            let top = RuleLane("三组顺子", groups: [
                [RuleTile(1, .characters, 1), RuleTile(2, .characters, 2), RuleTile(3, .characters, 3)],
                [RuleTile(4, .characters, 4), RuleTile(5, .characters, 5), RuleTile(6, .characters, 6)],
                [RuleTile(7, .circles, 7), RuleTile(8, .circles, 8), RuleTile(9, .circles, 9)]
            ])
            let groups = [
                [RuleTile(10, .bamboo, 3), RuleTile(11, .bamboo, 3), RuleTile(12, .bamboo, 3)],
                [RuleTile(13, .bamboo, 6), RuleTile(14, .bamboo, 7), RuleTile(15, .bamboo, 8)]
            ]
            let single = RuleTile(16, .characters, 9)
            let pair = [single, RuleTile(17, .characters, 9, highlighted: true)]
            return [
                RuleFrame(top: top, bottom: RuleLane("还差一张九万配成一对", groups: groups + [[single]])),
                RuleFrame(top: top, bottom: RuleLane("凑齐五组牌和一对将牌", groups: groups + [pair]))
            ]
        }
    }
}

private enum Claim: CaseIterable, Hashable {
    case chow, pung, kong

    @MainActor var title: String {
        switch self {
        case .chow: MeldKind.chow.label
        case .pung: MeldKind.pung.label
        case .kong: MeldKind.openKong.actionLabel
        }
    }

    @MainActor var explanation: String {
        switch self {
        case .chow: localizedString("上家是按出牌顺序排在你前面的一家。只能吃上家刚打出的牌。比如手里有五万和七万，上家打出六万，就可以吃成一组顺子。")
        case .pung: localizedString("手里有两张相同的牌，任意一家刚打出第三张时，你就可以碰。碰完亮出这组牌，再打一张。")
        case .kong: localizedString("手里有三张相同的牌，别人刚打出第四张，可以明杠。自己摸齐四张，可以暗杠。已经碰过一组，再摸到第四张，可以加杠。杠完从牌尾补一张，再出牌。")
        }
    }

    var frames: [RuleFrame] {
        let discard = RuleTile(1, .characters, 6, highlighted: true)
        let hand: [RuleTile]
        let meld: [RuleTile]
        switch self {
        case .chow:
            hand = [RuleTile(2, .characters, 5), RuleTile(3, .characters, 7)]
            meld = [hand[0], discard, hand[1]]
        case .pung:
            hand = [RuleTile(2, .characters, 6), RuleTile(3, .characters, 6)]
            meld = hand + [discard]
        case .kong:
            hand = [RuleTile(2, .characters, 6), RuleTile(3, .characters, 6), RuleTile(4, .characters, 6)]
            meld = hand + [discard]
        }
        var frames = [RuleFrame(top: RuleLane(self == .chow ? "上家打出六万" : "牌友打出六万", [discard]),
                                bottom: RuleLane("手牌示例", hand))]
        frames.append(RuleFrame(top: self == .kong ? RuleLane("从牌尾补一张", [RuleTile(5)]) : RuleLane("拿走打出的牌"),
                                bottom: RuleLane("亮出这一组", meld)))
        if self == .kong {
            frames.append(RuleFrame(top: RuleLane("补进手牌", [RuleTile(5, .circles, 4, highlighted: true)]),
                                    bottom: RuleLane("亮出明杠", meld)))
        }
        return frames
    }
}

private struct RuleTile: Identifiable {
    let id: Int
    var kind: TileKind?
    var gold = false
    var highlighted = false

    init(_ id: Int) { self.id = id }

    init(_ id: Int, _ suit: Suit, _ rank: Int, gold: Bool = false, highlighted: Bool = false) {
        self.id = id
        self.kind = TileKind(suit, rank)
        self.gold = gold
        self.highlighted = highlighted
    }
}

private struct RuleLane {
    let title: LocalizedStringResource
    let groups: [[RuleTile]]

    init(_ title: LocalizedStringResource, _ tiles: [RuleTile] = []) {
        self.init(title, groups: [tiles])
    }

    init(_ title: LocalizedStringResource, groups: [[RuleTile]]) {
        self.title = title
        self.groups = groups
    }
}

private struct RuleFrame {
    let top: RuleLane
    let bottom: RuleLane

    @MainActor var description: String {
        [top, bottom].map { lane in
            let groups = lane.groups.map { group in
                group.compactMap { tile in
                    tile.kind?.accessibilityName(isGold: tile.gold)
                }.formatted(.list(type: .and).locale(GameLanguagePreference.shared.locale))
            }.filter { !$0.isEmpty }
            let title = localizedString(lane.title)
            if groups.isEmpty { return title }
            return localizedString("\(title)，\(groups.formatted(.list(type: .and).locale(GameLanguagePreference.shared.locale)))")
        }.joined(separator: "\n")
    }
}
