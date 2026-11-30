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
        guard let selection, selection != .device else { return systemLocale }
        var components = Locale.Components(locale: systemLocale)
        let language = Locale.Language.Components(identifier: selection.rawValue)
        components.languageComponents.languageCode = language.languageCode
        components.languageComponents.script = language.script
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
func localizedString(_ resource: LocalizedStringResource) -> String {
    var resource = resource
    resource.locale = GameLanguagePreference.shared.locale
    return String(localized: resource)
}

struct LanguageChooser: View {
    var isOnboarding = false
    @Environment(GameLanguagePreference.self) private var language
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var draft: GameLanguage?

    private var selection: GameLanguage { draft ?? language.selection ?? .device }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "globe")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(TeaTheme.brass)
                        .accessibilityHidden(true)
                    Text("选择游戏语言")
                        .font(TeaTheme.display)
                        .accessibilityAddTraits(.isHeader)
                    Text("菜单、玩法说明和计分会使用你选择的语言。")
                        .foregroundStyle(TeaTheme.muted)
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
