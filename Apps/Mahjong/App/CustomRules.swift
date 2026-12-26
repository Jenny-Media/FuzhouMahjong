import Foundation
import FuzhouCore
import Observation
import SwiftUI

@MainActor
@Observable
final class RulesetLibrary {
    static let maximumPresets = 5
    private static let key = "table.custom-rulesets.v1"
    private let defaults: UserDefaults
    private(set) var presets: [FuzhouHouseRules]
    var canAddPreset: Bool { presets.count < Self.maximumPresets }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        presets = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([FuzhouHouseRules].self, from: $0) } ?? []
    }

    func preset(for selection: String) -> FuzhouHouseRules? {
        guard let id = UUID(uuidString: selection) else { return nil }
        return presets.first { $0.id == id }
    }

    func nameError(for rules: FuzhouHouseRules) -> String? {
        let name = rules.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return localizedString("请给这套规则起个名字。") }
        if name.count > 32 { return localizedString("规则名称最多 32 个字符。") }
        if presets.contains(where: { $0.id != rules.id && $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            return localizedString("已有一套同名规则，请换个名字。")
        }
        return nil
    }

    func save(_ draft: FuzhouHouseRules) -> Bool {
        guard nameError(for: draft) == nil else { return false }
        var rules = draft
        rules.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        var updated = presets
        if let index = updated.firstIndex(where: { $0.id == rules.id }) {
            updated[index] = rules
        } else {
            guard canAddPreset else { return false }
            updated.append(rules)
        }
        return persist(updated)
    }

    func delete(_ id: UUID) -> Bool {
        persist(presets.filter { $0.id != id })
    }

    private func persist(_ updated: [FuzhouHouseRules]) -> Bool {
        guard let data = try? JSONEncoder().encode(updated) else { return false }
        defaults.set(data, forKey: Self.key)
        presets = updated
        return true
    }
}

@MainActor
extension FuzhouHouseRules.DiscardPayment {
    var title: String {
        self == .discarder ? localizedString("放炮的人付分") : localizedString("其余三家各付分")
    }

    var ruleDescription: String {
        self == .discarder ? localizedString("接炮胡时放炮的人付分") : localizedString("接炮胡时其余三家各付分")
    }
}

@MainActor
extension FuzhouHouseRules.Flush {
    var title: String {
        switch self {
        case .disabled: localizedString("不加分")
        case .wildcard: localizedString("金可代牌")
        case .faceValue: localizedString("金按牌面")
        }
    }
}

@MainActor
extension FuzhouHouseRules.GoldIndicators {
    var title: String {
        switch self {
        case .suitedOnly: localizedString("万、筒、条")
        case .includeWinds: localizedString("万筒条与风牌")
        case .includeDragons: localizedString("万筒条与中发白")
        case .includeHonors: localizedString("万筒条与所有字牌")
        }
    }

    var explanation: String {
        switch self {
        case .suitedOnly:
            localizedString("只有万、筒、条可以翻成金牌。翻到其他牌时，庄家将它收作花牌，再翻一张。")
        case .includeWinds:
            localizedString("东、南、西、北都可以翻成金牌。例如翻到东，另外三张东就是金牌。其他字牌仍要补花。")
        case .includeDragons:
            localizedString("中、发、白都可以翻成金牌。例如翻到发，另外三张发就是金牌。其他字牌仍要补花。")
        case .includeHonors:
            localizedString("东南西北和中发白都可以翻成金牌。例如翻到东，另外三张东就是金牌。其他字牌仍要补花。")
        }
    }
}

@MainActor
extension FuzhouHouseRules {
    var summary: String {
        let dealer = keepDealerOnDraw ? localizedString("流局连庄") : localizedString("流局换庄")
        let payment = discardPayment.ruleDescription
        let gold = localizedString("\(goldIndicators.title)可翻成金")
        let pureSuit = flush == .disabled ? localizedString("清一色不加分")
            : localizedString("清一色时\(flush.title)")
        let bonuses = stackBonuses ? localizedString("特殊加分可叠加")
            : localizedString("特殊加分只取最高的一项")
        return localizedString("\(dealer)。\(payment)。\(gold)。\(pureSuit)。\(bonuses)")
    }
}

struct RulesetPicker: View {
    let title: LocalizedStringKey
    @Binding var selection: FuzhouRuleset
    @Binding var selectedCustom: FuzhouHouseRules?
    let rememberedFuzhouRules: FuzhouRuleset
    @Environment(RulesetLibrary.self) private var library
    @State private var showsLibrary = false
    @State private var showsVariants = false

    @AppStorage(DefaultRulesetSetting.storageKey) private var defaultRuleset: FuzhouRuleset?
    @State private var draftFuzhouRules: FuzhouRuleset?

    private var pureSuitBonus: Binding<Bool> {
        Binding(get: { selection == .pureSuit }, set: { enabled in
            let ruleset: FuzhouRuleset = enabled ? .pureSuit : .oldThree
            draftFuzhouRules = ruleset
            selection = ruleset
        })
    }

    var body: some View {
        let custom = selection.isFuzhou ? selectedCustom : nil
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(TeaTheme.muted)
                .accessibilityHidden(true)
            Button { showsVariants = true } label: {
                HStack {
                    Text(selection.catalogTitle)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.caption).accessibilityHidden(true)
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: TeaTheme.hitTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(variantText("variant.picker"))
            .accessibilityValue(selection.catalogTitle)
            .accessibilityIdentifier("variant-picker")

            if selection.isFuzhou && custom == nil {
                Toggle("清一色加分", isOn: pureSuitBonus)
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: TeaTheme.hitTarget)
                    .accessibilityIdentifier("pure-suit-bonus")
            }

            if selection.isFuzhou {
                customRulesMenu(custom)
            }

            RulesetDetailsButton(ruleset: selection, houseRules: custom, resetsStreakOnPassingDraw: true)
        }
        .padding(12)
        .teaPanel(corner: TeaTheme.controlCorner)
        .onAppear {
            if selection != selection.newTableSelection { selection = selection.newTableSelection }
        }
        .fullScreenCover(isPresented: $showsVariants) {
            RulesetCatalog(selection: selection, purpose: catalogPurpose, select: selectRuleset)
        }
        .fullScreenCover(isPresented: $showsLibrary) {
            CustomRulesLibrary(template: selection) { selectedCustom = library.preset(for: $0.uuidString) }
                .environment(library)
                .mahjongPresentationLanguage()
        }
    }

    private var catalogPurpose: RulesetCatalog.Purpose {
        guard let defaultRuleset else { return .game }
        let usesPreset = selection.isFuzhou && selectedCustom != nil
        return .gameWithDefault(defaultRuleset, selected: selection == defaultRuleset && !usesPreset) {
            if defaultRuleset.isFuzhou {
                draftFuzhouRules = defaultRuleset
                selection = defaultRuleset
                selectedCustom = nil
            } else {
                selectRuleset(defaultRuleset)
            }
        }
    }

    private func selectRuleset(_ ruleset: FuzhouRuleset) {
        if ruleset.isFuzhou {
            if !selection.isFuzhou { selection = draftFuzhouRules ?? rememberedFuzhouRules }
        } else {
            selection = ruleset
        }
    }

    private func customRulesMenu(_ custom: FuzhouHouseRules?) -> some View {
        Menu {
                if custom != nil {
                    Button("使用标准规则") { selectedCustom = nil }
                        .accessibilityIdentifier("use-standard-rules")
                }
                ForEach(library.presets) { preset in
                    Button {
                        selectedCustom = preset
                    } label: {
                        if preset == custom { Label(preset.name, systemImage: "checkmark") }
                        else { Text(preset.name) }
                    }
                    .accessibilityIdentifier("select-custom-\(preset.id.uuidString)")
                }
                Button("管理自定义规则", systemImage: "slider.horizontal.3") { showsLibrary = true }
                    .accessibilityIdentifier("manage-custom-rules")
            } label: {
                HStack {
                    Label(custom?.name ?? localizedString("自定义规则"),
                          systemImage: custom == nil ? "slider.horizontal.3" : "checkmark.circle.fill")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.caption)
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: TeaTheme.hitTarget)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("custom-rules-menu")
    }
}

@MainActor
private extension FuzhouRuleset {
    var catalogTitle: String { isFuzhou ? variantText("variant.fuzhou") : title }

    var defaultTitle: String {
        guard isFuzhou else { return catalogTitle }
        return "\(catalogTitle) · \(variantText(self == .oldThree ? "variant.default.bonusOff" : "variant.default.bonusOn"))"
    }
}

struct FirstRulesetPicker: View {
    let select: (FuzhouRuleset) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showsCatalog = false
    @State private var catalogChoice: FuzhouRuleset?
    @State private var showsRecommendation = false

    private struct FeaturedRuleset: Identifiable {
        let ruleset: FuzhouRuleset
        let detail: String
        let tile: TileKind

        var id: FuzhouRuleset { ruleset }
    }

    private static let featured: [[FeaturedRuleset]] = [
        [
            FeaturedRuleset(ruleset: .pureSuit, detail: "variant.first.fuzhouDetail", tile: TileKind(.circles, 5)),
            FeaturedRuleset(ruleset: .hongKongClassical, detail: "variant.first.hongKongDetail", tile: TileKind(.dragon, 1)),
        ],
        [
            FeaturedRuleset(ruleset: .sichuanBloodBattle, detail: "variant.first.sichuanDetail", tile: TileKind(.bamboo, 3)),
            FeaturedRuleset(ruleset: .riichi, detail: "variant.first.riichiDetail", tile: TileKind(.characters, 8)),
        ],
    ]
    private static let recommendation = FuzhouRuleset.hongKongClassical

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(variantText("variant.first.prompt"))
                .font(TeaTheme.display)
                .foregroundStyle(TeaTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("first-ruleset-prompt")

            featuredRulesets

            VStack(spacing: 10) {
                actionRow(variantText("variant.first.browse"), icon: "magnifyingglass", emphasized: false) {
                    showsCatalog = true
                }
                .accessibilityIdentifier("browse-first-rulesets")
                actionRow(variantText("variant.first.newPlayer"), icon: "book", emphasized: true) {
                    showsRecommendation = true
                }
                .accessibilityIdentifier("recommend-first-ruleset")
            }
        }
        .fullScreenCover(isPresented: $showsCatalog, onDismiss: {
            if let catalogChoice { select(catalogChoice) }
        }) {
            RulesetCatalog(selection: nil, purpose: .game) { catalogChoice = $0 }
        }
        .alert(Self.recommendation.catalogTitle, isPresented: $showsRecommendation) {
            Button(variantText("variant.first.useRecommendation")) { select(Self.recommendation) }
            Button("取消", role: .cancel) {}
        } message: {
            Text(variantText("variant.first.recommendation"))
        }
    }

    @ViewBuilder
    private var featuredRulesets: some View {
        if typeSize >= .xxxLarge {
            VStack(spacing: 12) {
                ForEach(Self.featured.flatMap { $0 }) { card($0) }
            }
        } else {
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                ForEach(Self.featured.indices, id: \.self) { index in
                    GridRow {
                        ForEach(Self.featured[index]) { card($0) }
                    }
                }
            }
        }
    }

    private func card(_ option: FeaturedRuleset) -> some View {
        Button { select(option.ruleset) } label: {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .top) {
                    TileFace(kind: option.tile, gold: option.ruleset == .pureSuit)
                        .frame(width: 31, height: 41)
                        .accessibilityHidden(true)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(TeaTheme.brass)
                        .padding(7)
                        .background(TeaTheme.brass.opacity(0.09), in: Circle())
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(option.ruleset.catalogTitle)
                        .font(.headline)
                        .foregroundStyle(TeaTheme.ink)
                    Text(variantText(option.detail))
                        .font(.footnote)
                        .foregroundStyle(TeaTheme.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .teaPanel()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.ruleset.catalogTitle)
        .accessibilityValue(variantText(option.detail))
        .accessibilityIdentifier("first-ruleset-\(option.ruleset.rawValue)")
    }

    private func actionRow(_ title: String, icon: String, emphasized: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(emphasized ? TeaTheme.brassInk : TeaTheme.brass)
                    .frame(width: 32, height: 32)
                    .background(emphasized ? TeaTheme.brass : TeaTheme.brass.opacity(0.09), in: Circle())
                    .accessibilityHidden(true)
                Text(title).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(TeaTheme.muted)
                    .accessibilityHidden(true)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(TeaTheme.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .teaPanel(corner: TeaTheme.controlCorner, emphasized: emphasized)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct DefaultRulesetSetting: View {
    static let storageKey = "table.defaultRuleset"

    @AppStorage(DefaultRulesetSetting.storageKey) private var ruleset: FuzhouRuleset?
    @State private var showsCatalog = false

    private var selectedTitle: String { ruleset?.defaultTitle ?? variantText("variant.default.lastUsed") }

    var body: some View {
        Button { showsCatalog = true } label: {
            LabeledContent {
                Text(selectedTitle)
            } label: {
                Label(variantText("variant.default.title"), systemImage: "pin")
                    .foregroundStyle(TeaTheme.ink)
            }
        }
        .accessibilityLabel(variantText("variant.default.title"))
        .accessibilityValue(selectedTitle)
        .accessibilityIdentifier("default-ruleset-setting")
        .fullScreenCover(isPresented: $showsCatalog) {
            RulesetCatalog(selection: ruleset, purpose: .defaultSetting(useLastUsed: { ruleset = nil })) {
                ruleset = $0
            }
        }
    }
}

private struct RulesetCatalog: View {
    enum Purpose {
        case game
        case gameWithDefault(FuzhouRuleset, selected: Bool, apply: () -> Void)
        case defaultSetting(useLastUsed: () -> Void)
    }

    let selection: FuzhouRuleset?
    let purpose: Purpose
    let select: (FuzhouRuleset) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var choosesFuzhouScoring = false
    @FocusState private var searchFocused: Bool

    private struct CatalogGroup: Identifiable {
        let id: String
        let rulesets: [FuzhouRuleset]
    }

    private static let groups = [
        CatalogGroup(id: "hongKongTaiwan", rulesets: [.hongKongClassical, .hongKongModern16, .taiwanese16]),
        CatalogGroup(id: "mainlandChina", rulesets: [
            .pureSuit, .sichuanBloodBattle, .sichuanBloodFlow, .shanghaiKnocking, .hangzhou, .tianjin, .harbin,
            .changsha, .xiamen, .guangdongPushDown, .nanchang, .wuhan, .ningbo,
        ]),
        CatalogGroup(id: "japan", rulesets: [.riichi, .sanma]),
        CatalogGroup(id: "southeastAsia", rulesets: [.singapore, .filipinoManila, .malaysianKL, .vietnameseClassical]),
        CatalogGroup(id: "europeAustralia", rulesets: [.dutchNTS, .britishClassical, .australianWA]),
        CatalogGroup(id: "international", rulesets: [.mcr, .zungJung]),
    ]
    private static let choices = groups.flatMap(\.rulesets)

    private static let aliases: [FuzhouRuleset: [String]] = [
        .pureSuit: ["FZ"],
        .hongKongClassical: ["港麻", "港式", "香港清章麻將", "Hong Kong Old Style", "HK"],
        .hongKongModern16: ["港麻", "港式", "港式十六张", "港式十六張", "香港十六张麻将", "香港十六張麻將", "HK"],
        .taiwanese16: ["台麻", "臺灣", "Taiwan", "16张", "16張"],
        .sichuanBloodBattle: ["川麻", "成都", "Chengdu"],
        .sichuanBloodFlow: ["川麻", "成都", "Chengdu", "四川血流成河"],
        .shanghaiKnocking: ["上海麻将", "上海麻將"],
        .harbin: ["哈麻"],
        .changsha: ["湖南", "Hunan"],
        .xiamen: ["闽南", "閩南"],
        .guangdongPushDown: ["Cantonese"],
        .wuhan: ["红中杠", "紅中槓", "武汉红中赖子杠", "武漢紅中賴子槓"],
        .riichi: ["日麻", "立直", "日本立直麻将", "日本立直麻將", "四人立直", "Japanese", "WRC"],
        .sanma: ["日麻", "立直", "三麻", "日式三麻", "三人麻将", "三人麻將", "Japanese", "Riichi"],
        .filipinoManila: ["Philippines"],
        .malaysianKL: ["大马", "大馬", "三麻", "Kuala Lumpur", "KL"],
        .vietnameseClassical: ["越南麻将", "越南麻將", "越式", "Khung"],
        .dutchNTS: ["NTS", "Netherlands"],
        .britishClassical: ["英国古典麻将", "英國古典麻將", "UK", "BMJA", "Goulash"],
        .australianWA: ["Western Australia", "澳大利亚", "澳大利亞", "西澳麻将", "西澳麻將", "MAWA"],
        .mcr: ["国标", "國標", "国标麻将（MCR）", "國標麻將（MCR）", "MCR"],
        .zungJung: ["中庸麻将", "中庸麻將", "ZJ"],
    ]

    private static let searchNames: [FuzhouRuleset: [String]] = {
        let locales = GameLanguage.allCases.filter { $0 != .device }.map { Locale(identifier: $0.rawValue) }
        return Dictionary(uniqueKeysWithValues: choices.map { ruleset in
            let titles = locales.map { locale in
                ruleset.isFuzhou ? variantText("variant.fuzhou", locale: locale) : ruleset.title(locale: locale)
            }
            let names = titles + aliases[ruleset, default: []]
            return (ruleset, names.map(\.precomposedStringWithCompatibilityMapping))
        })
    }()

    var body: some View {
        let words = search.precomposedStringWithCompatibilityMapping
            .split(whereSeparator: \.isWhitespace).map(String.init)
        let results = words.isEmpty ? [] : Self.choices.filter { ruleset in
            words.allSatisfy { word in
                Self.searchNames[ruleset, default: []].contains { $0.localizedStandardContains(word) }
            }
        }

        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").accessibilityHidden(true)
                    TextField(variantText("variant.search"), text: $search)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($searchFocused)
                        .frame(minHeight: TeaTheme.hitTarget)
                        .contentShape(Rectangle())
                        .onTapGesture { searchFocused = true }
                        .accessibilityIdentifier("variant-search")
                    if !search.isEmpty {
                        Button { search = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .frame(minWidth: TeaTheme.hitTarget, minHeight: TeaTheme.hitTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(variantText("variant.searchClear"))
                        .accessibilityIdentifier("variant-search-clear")
                    }
                }
                .padding(.horizontal, 12)
                .frame(minHeight: TeaTheme.hitTarget)
                .background(.fill.tertiary, in: .rect(cornerRadius: 12))
                .padding([.horizontal, .bottom])
                List {
                    if words.isEmpty {
                        preferredChoices
                        ForEach(Self.groups) { group in
                            Section {
                                ForEach(group.rulesets, id: \.self) { choice($0) }
                            } header: {
                                Text(variantText("variant.catalog.\(group.id)"))
                                    .textCase(nil)
                                    .foregroundStyle(TeaTheme.muted)
                                    .accessibilityIdentifier("variant-group-\(group.id)")
                            }
                        }
                    } else {
                        Section {
                            ForEach(results, id: \.self) { choice($0) }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .contentMargins(.top, 0, for: .scrollContent)
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .accessibilityIdentifier("variant-catalog")
                .overlay {
                    if !words.isEmpty && results.isEmpty {
                        ContentUnavailableView {
                            Label(variantText("variant.searchEmpty"), systemImage: "magnifyingglass")
                        }
                    }
                }
            }
            .background(TeaTheme.canvas)
            .modifier(HingeSafeContent())
            .navigationTitle(catalogTitle)
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog(variantText("variant.fuzhou"), isPresented: $choosesFuzhouScoring, titleVisibility: .visible) {
                Button(variantText("variant.default.bonusOn")) { selectAndDismiss(.pureSuit) }
                Button(variantText("variant.default.bonusOff")) { selectAndDismiss(.oldThree) }
                Button("取消", role: .cancel) {}
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }

    private var catalogTitle: String {
        switch purpose {
        case .game, .gameWithDefault: variantText("variant.picker")
        case .defaultSetting: variantText("variant.default.title")
        }
    }

    @ViewBuilder
    private var preferredChoices: some View {
        switch purpose {
        case .gameWithDefault(let ruleset, let selected, let apply):
            Section {
                choiceRow(ruleset.defaultTitle, selected: selected, identifier: "preferred-ruleset-choice") {
                    apply()
                    dismiss()
                }
            } header: {
                Text(variantText("variant.default.title"))
                    .textCase(nil)
            }
        case .game:
            EmptyView()
        case .defaultSetting(let useLastUsed):
            Section {
                choiceRow(variantText("variant.default.lastUsed"),
                          selected: selection == nil, identifier: "default-ruleset-last-used") {
                    useLastUsed()
                    dismiss()
                }
            }
        }
    }

    private func choice(_ ruleset: FuzhouRuleset) -> some View {
        let selected = ruleset.isFuzhou ? selection?.isFuzhou == true : selection == ruleset
        let identifier = ruleset.isFuzhou ? "choose-fuzhou-variant" : "choose-\(ruleset.rawValue)"
        return choiceRow(ruleset.catalogTitle, selected: selected, identifier: identifier) {
            if ruleset.isFuzhou, case .defaultSetting = purpose {
                searchFocused = false
                choosesFuzhouScoring = true
            } else {
                selectAndDismiss(ruleset)
            }
        }
    }

    private func selectAndDismiss(_ ruleset: FuzhouRuleset) {
        select(ruleset)
        dismiss()
    }

    private func choiceRow(_ title: String, selected: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(TeaTheme.brass)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(.primary)
            .frame(minHeight: TeaTheme.hitTarget)
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
        .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12))
        .listRowBackground(TeaTheme.surface.overlay(TeaTheme.brass.opacity(selected ? 0.08 : 0)))
    }
}

#Preview("Mahjong ruleset catalog") {
    RulesetCatalog(selection: .oldThree, purpose: .gameWithDefault(.oldThree, selected: true, apply: {})) { _ in }
}

#Preview("First Mahjong ruleset") {
    FirstRulesetPicker { _ in }
        .padding(TeaTheme.gutter)
        .teaBackdrop()
}

struct RulesetDetailsButton: View {
    let ruleset: FuzhouRuleset
    let houseRules: FuzhouHouseRules?
    let resetsStreakOnPassingDraw: Bool?
    var title = localizedString("规则详情")
    var subtitle: String? = nil
    var identifier = "selected-ruleset-details"
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showsDetails = false

    var body: some View {
        let summary = subtitle ?? houseRules?.summary ?? ruleset.summary
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
        Button { showsDetails = true } label: {
            layout {
                Text(summary)
                    .font(.footnote).foregroundStyle(TeaTheme.muted)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("ruleset-summary")
                if !typeSize.isAccessibilitySize { Spacer(minLength: 2) }
                HStack(spacing: 8) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(TeaTheme.brass)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
            }
            .padding(.vertical, typeSize.isAccessibilitySize ? 5 : 0)
            .frame(maxWidth: .infinity, minHeight: TeaTheme.hitTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title)，\(ruleset.displayTitle(houseRules: houseRules))")
        .accessibilityHint(summary)
        .accessibilityIdentifier(identifier)
        .sheet(isPresented: $showsDetails) {
            NavigationStack {
                RulesetDetailsPage(ruleset: ruleset, houseRules: houseRules,
                                   resetsStreakOnPassingDraw: resetsStreakOnPassingDraw, showsCloseButton: true)
            }
            .mahjongPresentationLanguage()
        }
    }
}

private struct CustomRulesLibrary: View {
    let template: FuzhouRuleset
    let select: (UUID) -> Void
    @Environment(RulesetLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        CustomRulesEditor(rules: FuzhouHouseRules(name: "", flush: template.defaultFlush),
                                          selectOnSave: select)
                    } label: {
                        Label("新建一套规则", systemImage: "plus")
                    }
                    .disabled(!library.canAddPreset)
                    .accessibilityIdentifier("add-custom-rules")
                } footer: {
                    if !library.canAddPreset {
                        Text("最多保存 \(RulesetLibrary.maximumPresets) 套自定义规则。少于 \(RulesetLibrary.maximumPresets) 套时可再新建。")
                            .accessibilityIdentifier("custom-rules-limit")
                    }
                }
                .listRowBackground(TeaTheme.surface)

                if !library.presets.isEmpty {
                    Section("已保存 \(library.presets.count) 套") {
                        ForEach(library.presets) { preset in
                            NavigationLink {
                                CustomRulesEditor(rules: preset)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(preset.name)
                                    Text(preset.summary).font(.footnote).foregroundStyle(TeaTheme.muted)
                                }
                            }
                        }
                    }
                    .listRowBackground(TeaTheme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .teaBackdrop()
            .modifier(HingeSafeContent())
            .navigationTitle("自定义规则")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
    }
}

private struct CustomRulesEditor: View {
    @State var rules: FuzhouHouseRules
    var selectOnSave: ((UUID) -> Void)? = nil
    @Environment(RulesetLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsDelete = false
    @State private var storageError = false

    var body: some View {
        let nameError = library.nameError(for: rules)
        Form {
            Section("名称") {
                TextField("规则名称", text: $rules.name)
                    .accessibilityIdentifier("custom-rules-name")
                if !rules.name.isEmpty, let nameError { Text(nameError).font(.footnote).foregroundStyle(TeaTheme.loss) }
                Button("恢复默认规则设置", systemImage: "arrow.counterclockwise", action: restoreDefaults)
            }
            .listRowBackground(TeaTheme.surface)

            Section {
                Picker("哪些牌可以翻成金", selection: $rules.goldIndicators) {
                    ForEach(FuzhouHouseRules.GoldIndicators.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .accessibilityIdentifier("custom-gold-indicators")
            } header: {
                Text("金牌")
            } footer: {
                Text(rules.goldIndicators.explanation)
                    .accessibilityIdentifier("custom-gold-explanation")
            }
            .listRowBackground(TeaTheme.surface)

            Section {
                Toggle("流局连庄", isOn: $rules.keepDealerOnDraw)
                Picker("接炮胡时谁付分", selection: $rules.discardPayment) {
                    ForEach(FuzhouHouseRules.DiscardPayment.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .accessibilityIdentifier("custom-discard-payment")
            } header: {
                Text("庄家与付分")
            } footer: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(rules.keepDealerOnDraw ? localizedString("流局后庄家继续坐庄，连庄次数加一。")
                         : localizedString("流局后换下家坐庄，连庄次数归零。"))
                    Text(RuleScoringExample.discard(payment: rules.discardPayment))
                        .accessibilityIdentifier("custom-payment-example")
                }
            }
            .listRowBackground(TeaTheme.surface)

            Section {
                Picker("清一色", selection: $rules.flush) {
                    ForEach(FuzhouHouseRules.Flush.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .accessibilityIdentifier("custom-flush-rule")
                Toggle("叠加特殊加分", isOn: $rules.stackBonuses)
            } header: {
                Text("胡牌加分")
            } footer: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(rules.flush.explanation)
                    let odds = FuzhouOpeningOdds(flush: rules.flush, goldIndicators: rules.goldIndicators)
                    if let chance = odds.probability(of: .pureSuit) {
                        Text("起手 17 张成清一色 · \(RuleOdds.rate(chance))")
                            .accessibilityIdentifier("custom-flush-estimate")
                    }
                    Text(RuleScoringExample.bonuses(flush: rules.flush, stacks: rules.stackBonuses))
                        .accessibilityIdentifier("custom-bonus-example")
                }
            }
            .listRowBackground(TeaTheme.surface)

            Section {
                NavigationLink {
                    RulesetDetailsPage(ruleset: .pureSuit, houseRules: rules)
                } label: {
                    Label("预览规则与概率", systemImage: "chart.bar.xaxis")
                }
                .accessibilityIdentifier("custom-rules-reference")
            }
            .listRowBackground(TeaTheme.surface)

            if selectOnSave == nil {
                Section {
                    Button("删除这套规则", role: .destructive) { confirmsDelete = true }
                }
                .listRowBackground(TeaTheme.surface)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollContentBackground(.hidden)
        .teaBackdrop()
        .modifier(HingeSafeContent())
        .navigationTitle(selectOnSave == nil ? localizedString("编辑规则") : localizedString("新建规则"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    guard library.save(rules) else { storageError = true; return }
                    selectOnSave?(rules.id)
                    dismiss()
                }
                .disabled(nameError != nil)
                .accessibilityIdentifier("save-custom-rules")
            }
        }
        .alert("删除这套规则？", isPresented: $confirmsDelete) {
            Button("删除", role: .destructive) {
                if library.delete(rules.id) { dismiss() }
                else { storageError = true }
            }
            Button("取消", role: .cancel) {}
        }
        .alert("未能保存规则更改", isPresented: $storageError) {
            Button("好", role: .cancel) {}
        }
    }

    private func restoreDefaults() {
        let template = FuzhouHouseRules(name: "")
        rules.keepDealerOnDraw = template.keepDealerOnDraw
        rules.discardPayment = template.discardPayment
        rules.flush = template.flush
        rules.stackBonuses = template.stackBonuses
        rules.goldIndicators = template.goldIndicators
    }
}
