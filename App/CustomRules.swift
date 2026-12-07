import Foundation
import FuzhouCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

@MainActor
@Observable
final class RulesetLibrary {
    static let maximumPresets = 5
    private static let key = "table.custom-rulesets.v1"
    private let defaults: UserDefaults
    private static let handListKeys: [ListedMahjongHandList.Edition: String] = [
        .nationalMahJonggLeague: "table.american-hand-list.v1",
        .wrightPatterson: "table.wright-patterson-hand-list.v1",
    ]
    private var handLists: [ListedMahjongHandList.Edition: ListedMahjongHandList]
    private(set) var presets: [FuzhouHouseRules]
    var canAddPreset: Bool { presets.count < Self.maximumPresets }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        handLists = Self.handListKeys.compactMapValues {
            defaults.data(forKey: $0).flatMap { try? ListedMahjongHandList.read($0) }
        }
        presets = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([FuzhouHouseRules].self, from: $0) } ?? []
    }

    func handList(for ruleset: FuzhouRuleset) -> ListedMahjongHandList? {
        ruleset.handListEdition.flatMap { handLists[$0] }.flatMap { list in
            list.edition == ruleset.handListEdition ? list : nil
        }
    }

    func importHandList(_ url: URL, for ruleset: FuzhouRuleset) throws {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let list = try ListedMahjongHandList.read(data)
        guard list.edition == ruleset.handListEdition, let key = Self.handListKeys[list.edition] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        defaults.set(data, forKey: key)
        handLists[list.edition] = list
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
    @Binding var selectedCustomID: String
    @Environment(RulesetLibrary.self) private var library
    @State private var showsLibrary = false
    @State private var showsVariants = false
    @State private var importsHandList = false
    @State private var handListError = false
    @State private var invalidHandTemplate: Int?

    @State private var lastFuzhouRules = FuzhouRuleset.pureSuit

    private var pureSuitBonus: Binding<Bool> {
        Binding(get: { selection == .pureSuit }, set: { selection = $0 ? .pureSuit : .oldThree })
    }

    var body: some View {
        let custom = selection.isFuzhou ? library.preset(for: selectedCustomID) : nil
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(TeaTheme.muted)
                .accessibilityHidden(true)
            Button { showsVariants = true } label: {
                HStack {
                    Text(selection.isFuzhou ? variantText("variant.fuzhou") : selection.title)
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
            .accessibilityValue(selection.isFuzhou ? variantText("variant.fuzhou") : selection.title)
            .accessibilityIdentifier("variant-picker")

            if selection.isFuzhou && custom == nil {
                Toggle("清一色加分", isOn: pureSuitBonus)
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: TeaTheme.hitTarget)
                    .accessibilityIdentifier("pure-suit-bonus")
            }

            if selection.isFuzhou {
                customRulesMenu(custom)
            } else if selection.handListEdition != nil {
                VStack(alignment: .leading, spacing: 6) {
                    if let card = library.handList(for: selection) {
                        Text(card.printing).font(.subheadline.weight(.semibold))
                            .accessibilityIdentifier("imported-hand-list-printing")
                    } else {
                        Text(variantText("variant.list.required")).font(.footnote)
                    }
                    Button { importsHandList = true } label: {
                        Label(variantText("variant.list.import"), systemImage: "square.and.arrow.down")
                            .frame(minHeight: TeaTheme.hitTarget)
                    }
                    .accessibilityIdentifier("import-mahjong-hand-list")
                }
            }

            RulesetDetailsButton(ruleset: selection, houseRules: custom, resetsStreakOnPassingDraw: true)
        }
        .padding(12)
        .teaPanel(corner: TeaTheme.controlCorner)
        .onAppear {
            if selection == .legacy { selection = .pureSuit }
        }
        .fullScreenCover(isPresented: $showsVariants) {
            RulesetCatalog(selection: $selection, lastFuzhouRules: $lastFuzhouRules)
        }
        .fullScreenCover(isPresented: $showsLibrary) {
            CustomRulesLibrary(template: selection) { selectedCustomID = $0.uuidString }
        }
        .fileImporter(isPresented: $importsHandList, allowedContentTypes: [.json]) { result in
            invalidHandTemplate = nil
            do { try library.importHandList(result.get(), for: selection) }
            catch ListedMahjongHandList.Invalid.template(let index) {
                invalidHandTemplate = index
                handListError = true
            }
            catch { handListError = true }
        }
        .alert(variantText("variant.list.invalid"), isPresented: $handListError) {
            Button("完成", role: .cancel) {}
        } message: {
            if let invalidHandTemplate {
                Text(String(format: variantText("variant.list.invalidTemplate"),
                            locale: GameLanguagePreference.shared.locale, invalidHandTemplate + 1))
            }
        }
    }

    private func customRulesMenu(_ custom: FuzhouHouseRules?) -> some View {
        Menu {
                if custom != nil {
                    Button("使用标准规则") { selectedCustomID = "" }
                        .accessibilityIdentifier("use-standard-rules")
                }
                ForEach(library.presets) { preset in
                    Button {
                        selectedCustomID = preset.id.uuidString
                    } label: {
                        if preset.id == custom?.id { Label(preset.name, systemImage: "checkmark") }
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

private struct RulesetCatalog: View {
    @Binding var selection: FuzhouRuleset
    @Binding var lastFuzhouRules: FuzhouRuleset
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @FocusState private var searchFocused: Bool

    var body: some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let fuzhou = variantText("variant.fuzhou")
        let includesFuzhou = query.isEmpty || fuzhou.localizedStandardContains(query)
        let matches = (FuzhouRuleset.regionalRulesets + FuzhouRuleset.importedRulesets).filter {
            query.isEmpty || $0.title.localizedStandardContains(query)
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
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(variantText("variant.searchClear"))
                    }
                }
                .padding(.horizontal, 12)
                .frame(minHeight: TeaTheme.hitTarget)
                .background(.fill.tertiary, in: .rect(cornerRadius: 12))
                .padding([.horizontal, .bottom])
                List {
                    if includesFuzhou {
                        choice(fuzhou, selected: selection.isFuzhou, id: "choose-fuzhou-variant") {
                            if !selection.isFuzhou { selection = lastFuzhouRules }
                        }
                    }
                    ForEach(matches, id: \.self) { rules in
                        choice(rules.title, selected: selection == rules, id: "choose-\(rules.rawValue)") {
                            if selection.isFuzhou { lastFuzhouRules = selection }
                            selection = rules
                        }
                    }
                }
                .listStyle(.plain)
                .scrollDismissesKeyboard(.interactively)
                .accessibilityIdentifier("variant-catalog")
                .overlay {
                    if !includesFuzhou && matches.isEmpty {
                        ContentUnavailableView {
                            Label(variantText("variant.searchEmpty"), systemImage: "magnifyingglass")
                        }
                    }
                }
            }
            .modifier(HingeSafeContent())
            .navigationTitle(variantText("variant.picker"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }

    private func choice(_ title: String, selected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
            dismiss()
        } label: {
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
        .accessibilityIdentifier(id)
    }
}

#Preview("Mahjong ruleset catalog") {
    RulesetCatalog(selection: .constant(.pureSuit), lastFuzhouRules: .constant(.pureSuit))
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
