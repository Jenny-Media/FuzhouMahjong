import Foundation
import FuzhouCore
import Observation
import SwiftUI

enum GameLanguage: String, CaseIterable, Identifiable {
    case device
    case simplifiedChinese = "zh-Hans"
    case traditionalChinese = "zh-Hant"
    case english = "en"
    case spanish = "es"

    var id: Self { self }

    @MainActor var name: String {
        switch self {
        case .device: localizedString("跟随设备语言")
        case .simplifiedChinese: "简体中文"
        case .traditionalChinese: "繁體中文"
        case .english: "English"
        case .spanish: "Español"
        }
    }
}

@MainActor
@Observable
final class GameLanguagePreference {
    static let shared = GameLanguagePreference()
    private static let storageKey = "app.language"
    private(set) var selection: GameLanguage?

    private init() {
        selection = UserDefaults.standard.string(forKey: Self.storageKey).flatMap(GameLanguage.init(rawValue:))
    }

    var deviceLanguage: GameLanguage {
        Bundle.main.preferredLocalizations.first.flatMap(GameLanguage.init(rawValue:)) ?? .simplifiedChinese
    }

    var activeLanguage: GameLanguage {
        switch selection {
        case .none, .device: deviceLanguage
        case let .some(language): language
        }
    }

    var locale: Locale { locale(basedOn: .current) }

    func locale(basedOn systemLocale: Locale) -> Locale {
        locale(for: selection ?? .device, basedOn: systemLocale)
    }

    func locale(for language: GameLanguage, basedOn systemLocale: Locale) -> Locale {
        guard language != .device else { return systemLocale }
        var components = Locale.Components(locale: systemLocale)
        let languageComponents = Locale.Language.Components(identifier: language.rawValue)
        components.languageComponents.languageCode = languageComponents.languageCode
        components.languageComponents.script = languageComponents.script
        return Locale(components: components)
    }

    func select(_ language: GameLanguage) {
        UserDefaults.standard.set(language.rawValue, forKey: Self.storageKey)
        selection = language
    }
}

// SwiftUI's locale environment handles view labels. Strings assembled in Swift
// need the same locale when they are resolved from the catalog.
@MainActor
func localizedString(_ resource: LocalizedStringResource, locale: Locale? = nil) -> String {
    var resource = resource
    resource.locale = locale ?? GameLanguagePreference.shared.locale
    return String(localized: resource)
}

extension View {
    // Designed for iPad can give presented windows a fresh environment on Mac.
    @MainActor @ViewBuilder
    func mahjongPresentationLanguage() -> some View {
        if ProcessInfo.processInfo.isiOSAppOnMac {
            let language = GameLanguagePreference.shared
            self.environment(language).environment(\.locale, language.locale)
        } else {
            self
        }
    }
}

struct LanguageChooser: View {
    var isOnboarding = false
    @Environment(GameLanguagePreference.self) private var language
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @ScaledMetric(relativeTo: .subheadline) private var welcomeHeight: CGFloat = 22
    @AppStorage(TileFaceStyle.storageKey) private var savedFace = TileFaceStyle.photoMatched
    @AppStorage(TileLabels.storageKey) private var tileLabels = TileLabels.automatic
    @State private var draft: GameLanguage?
    @State private var welcomeLanguage: GameLanguage?
    @State private var choosingFace = false
    @State private var draftFace: TileFaceStyle?

    private var selection: GameLanguage { draft ?? language.selection ?? .device }
    private var resolvedLanguage: GameLanguage { selection == .device ? language.deviceLanguage : selection }
    private var offersFaceComparison: Bool { resolvedLanguage == .english || resolvedLanguage == .spanish }
    private var rotatesWelcome: Bool { isOnboarding && draft == nil && !reduceMotion && phase == .active }
    private var previewLocale: Locale { draft.map { language.locale(for: $0, basedOn: .current) } ?? locale }
    private var welcomeLocale: Locale {
        if rotatesWelcome, let welcomeLanguage { return language.locale(for: welcomeLanguage, basedOn: .current) }
        return previewLocale
    }

    var body: some View {
        Group {
            if choosingFace {
                TileFaceComparison(choices: faceChoices, back: { choosingFace = false }, finish: saveSelection)
                    .environment(\.locale, language.locale(for: resolvedLanguage, basedOn: locale))
            } else {
                languagePage
            }
        }
        .modifier(HingeSafeContent())
        .foregroundStyle(TeaTheme.ink)
        .teaBackdrop()
        .onChange(of: offersFaceComparison) {
            if !offersFaceComparison { draftFace = nil }
        }
    }

    private func saveSelection() {
        if offersFaceComparison, let draftFace { savedFace = draftFace }
        language.select(selection)
        if !isOnboarding { dismiss() }
    }

    @ViewBuilder private var faceChoices: some View {
        if savedFace == .minimal || savedFace == .traditional {
            let keepingFace = draftFace == nil
            Button { draftFace = nil } label: {
                HStack(spacing: 8) {
                    Text("继续使用「\(Text(savedFace.title))」")
                        .font(.subheadline.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: keepingFace ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(keepingFace ? TeaTheme.brass : TeaTheme.muted)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(minHeight: TeaTheme.hitTarget)
                .teaPanel(emphasized: keepingFace)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(keepingFace ? .isSelected : [])
            .accessibilityIdentifier("language-tile-current")
        }
        TileFaceCards(selection: draftFace ?? savedFace, choose: { draftFace = $0 })
            .environment(\.showsTileLabels, tileLabels.isVisible(for: resolvedLanguage))
    }

    private var languagePage: some View {
        ScrollViewReader { scroll in
            languageForm
                .onChange(of: draft) {
                    guard !isOnboarding, offersFaceComparison, textSize < .xxLarge else { return }
                    // Reveal both examples if the pinned footer covers part of the row.
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                        scroll.scrollTo("language-tile-section")
                    }
                }
        }
    }

    private var languageForm: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 7) {
                        Image(systemName: "globe")
                        Text(verbatim: localizedString("欢迎", locale: welcomeLocale))
                            .contentTransition(.opacity)
                    }
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .frame(minHeight: welcomeHeight)
                    .foregroundStyle(TeaTheme.brass)
                    .accessibilityHidden(true)
                    Text("选择游戏语言")
                        .font(TeaTheme.display)
                        .accessibilityAddTraits(.isHeader)
                    Text(verbatim: localizedString("菜单、玩法说明和计分会使用你选择的语言。", locale: previewLocale))
                        .foregroundStyle(TeaTheme.muted)
                        .accessibilityIdentifier("language-preview")
                }

                VStack(spacing: 0) {
                    ForEach(GameLanguage.allCases) { option in
                        if option != .device { Divider().padding(.horizontal, 14) }
                        languageRow(option)
                    }
                }
                .teaPanel()

                if !isOnboarding && offersFaceComparison {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("牌面（可选）")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("language-tile-heading")
                        faceChoices
                    }
                    .id("language-tile-section")
                    .environment(\.locale, language.locale(for: resolvedLanguage, basedOn: locale))
                }

                VStack(alignment: .leading, spacing: 7) {
                    Label("随时点首页的地球图标，或在游戏设置中切换。", systemImage: "arrow.left.arrow.right")
                    Text("存档和昵称会保留。")
                    Text("iOS 提示和 App Store 使用各自的语言设置。")
                }
                .font(.footnote)
                .foregroundStyle(TeaTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: 460, alignment: .leading)
            .padding(TeaTheme.gutter)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 10) {
                if !isOnboarding {
                    Button { dismiss() } label: {
                        if textSize.isAccessibilitySize {
                            Image(systemName: "xmark")
                        } else {
                            Text("取消")
                        }
                    }
                    .buttonStyle(TeaButtonStyle(prominent: false))
                    .accessibilityLabel("取消")
                    .accessibilityIdentifier("language-cancel")
                }
                Button {
                    if isOnboarding && offersFaceComparison {
                        choosingFace = true
                    } else {
                        saveSelection()
                    }
                } label: {
                    Text(isOnboarding ? "继续" : "保存").frame(maxWidth: .infinity)
                }
                .buttonStyle(TeaButtonStyle())
                .accessibilityIdentifier("language-confirm")
            }
            .frame(maxWidth: 460)
            .padding(.horizontal, TeaTheme.gutter)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .teaFooter()
        }
        .task(id: rotatesWelcome) {
            guard rotatesWelcome else { return }
            let languages = GameLanguage.allCases.filter { $0 != .device }
            var index = languages.firstIndex(of: language.activeLanguage) ?? 0
            welcomeLanguage = languages[index]
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2.8)) } catch { return }
                guard !Task.isCancelled else { return }
                index = (index + 1) % languages.count
                withAnimation(.easeInOut(duration: 0.35)) { welcomeLanguage = languages[index] }
            }
        }
    }

    private func languageRow(_ option: GameLanguage) -> some View {
        let selected = option == selection
        return Button { draft = option } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: option.name).font(.body.weight(.medium))
                    if option == .device {
                        Text(verbatim: language.deviceLanguage.name)
                            .font(.footnote)
                            .foregroundStyle(TeaTheme.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.body.weight(.medium))
                    .foregroundStyle(selected ? TeaTheme.brass : TeaTheme.muted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minHeight: TeaTheme.hitTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("language-option-\(option.rawValue)")
    }
}

private struct TileFaceComparison<Choices: View>: View {
    let choices: Choices
    let back: () -> Void
    let finish: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("选择牌面")
                    .font(TeaTheme.display)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("onboarding-tile-title")
                Text("两种牌面展示的都是八万和西风。")
                    .foregroundStyle(TeaTheme.muted)
                choices
                Text("可随时在设置的「外观」中更换牌面。")
                    .font(.footnote)
                    .foregroundStyle(TeaTheme.muted)
            }
            .frame(maxWidth: 460, alignment: .leading)
            .padding(TeaTheme.gutter)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 10) {
                Button(action: back) {
                    if textSize.isAccessibilitySize {
                        Image(systemName: "chevron.backward")
                    } else {
                        Text("上一步")
                    }
                }
                .buttonStyle(TeaButtonStyle(prominent: false))
                .accessibilityLabel("上一步")
                .accessibilityIdentifier("onboarding-tile-back")
                Button(action: finish) { Text("继续").frame(maxWidth: .infinity) }
                    .buttonStyle(TeaButtonStyle())
                    .accessibilityIdentifier("onboarding-tile-confirm")
            }
            .frame(maxWidth: 460)
            .padding(.horizontal, TeaTheme.gutter)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .teaFooter()
        }
    }
}

private struct TileFaceCards: View {
    let selection: TileFaceStyle
    let choose: (TileFaceStyle) -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.showsTileLabels) private var showsTileLabels
    @Environment(\.locale) private var locale
    @AppStorage("table.tileStyle") private var material = TileMaterialStyle.automatic.rawValue

    var body: some View {
        Group {
            if textSize >= .xxLarge {
                VStack(spacing: 12) { cards }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 12) { cards }.frame(minWidth: 292)
                    VStack(spacing: 12) { cards }
                }
            }
        }
        .environment(\.tileMaterial, TileMaterialStyle(storedValue: material).resolved(for: scheme))
    }

    @ViewBuilder private var cards: some View {
        let west = localizedString(Seat.west.windAbbreviationResource, locale: locale)
        faceCard(.photoMatched, description: showsTileLabels
                 ? "用汉字表示八万和西风，角标分别为 8 和\(west)。" : "用汉字表示八万和西风。")
        faceCard(.numbersAndSymbols, description: "用数字 8 表示八万，用向西的指针表示西风。")
    }

    private func faceCard(_ face: TileFaceStyle, description: LocalizedStringKey) -> some View {
        let selected = selection == face
        return Button { choose(face) } label: {
            VStack(spacing: 12) {
                HStack(spacing: 6) {
                    TileFace(kind: TileKind(.characters, 8))
                    TileFace(kind: TileKind(.wind, 3))
                }
                .aspectRatio(106 / (50 / TileFace.artworkAspectRatio), contentMode: .fit)
                .frame(maxWidth: 106)
                .environment(\.tileFaceStyle, face)
                .accessibilityHidden(true)
                HStack(spacing: 6) {
                    Text(face.title)
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? TeaTheme.brass : TeaTheme.muted)
                        .accessibilityHidden(true)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .teaPanel(emphasized: selected)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(face.title))
        .accessibilityValue(Text(description))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("onboarding-tile-\(face.rawValue)")
    }
}
