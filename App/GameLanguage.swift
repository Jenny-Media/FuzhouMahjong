import Foundation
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

struct LanguageChooser: View {
    var isOnboarding = false
    @Environment(GameLanguagePreference.self) private var language
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @ScaledMetric(relativeTo: .subheadline) private var welcomeHeight: CGFloat = 22
    @State private var draft: GameLanguage?
    @State private var welcomeLanguage: GameLanguage?

    private var selection: GameLanguage { draft ?? language.selection ?? .device }
    private var rotatesWelcome: Bool { isOnboarding && draft == nil && !reduceMotion && phase == .active }
    private var previewLocale: Locale { draft.map { language.locale(for: $0, basedOn: .current) } ?? locale }
    private var welcomeLocale: Locale {
        if rotatesWelcome, let welcomeLanguage { return language.locale(for: welcomeLanguage, basedOn: .current) }
        return previewLocale
    }

    var body: some View {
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
                    language.select(selection)
                    if !isOnboarding { dismiss() }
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
        .modifier(HingeSafeContent())
        .foregroundStyle(TeaTheme.ink)
        .teaBackdrop()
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
