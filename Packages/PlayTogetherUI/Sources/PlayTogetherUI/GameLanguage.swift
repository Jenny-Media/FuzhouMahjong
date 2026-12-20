import SwiftUI

/// The app's standard defaults are scoped by bundle identifier. A phone can
/// use different languages for the board, the card table and the system.
public enum GameLanguage: String, CaseIterable, Identifiable, Sendable {
    case simplified = "zh-Hans", traditional = "zh-Hant", english = "en", spanish = "es"

    public var id: String { rawValue }
    public var locale: Locale { Locale(identifier: rawValue) }

    var name: String {
        switch self {
        case .simplified: "简体中文"
        case .traditional: "繁體中文"
        case .english: "English"
        case .spanish: "Español"
        }
    }

    static let key: String = {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "--test-language"), arguments.indices.contains(index + 1),
           let id = UUID(uuidString: arguments[index + 1]) {
            return "game.language.test." + id.uuidString
        }
        if arguments.contains("--isolated-practice") { return "game.language.fixture" }
        #endif
        return "game.language"
    }()

    static var initialChoice: String {
        #if DEBUG
        if key == "game.language.fixture" {
            return system.rawValue
        }
        #endif
        return ""
    }

    static var system: GameLanguage {
        GameLanguage(rawValue: Bundle.main.preferredLocalizations.first ?? "en") ?? .english
    }

    public static var current: GameLanguage {
        GameLanguage(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? system
    }

    // SwiftUI reads the environment. Strings sent to UIKit or stored as
    // participant labels need an explicit bundle as well as a formatting locale.
    private static let bundles = Dictionary(uniqueKeysWithValues: allCases.map { language in
        let url = Bundle.main.url(forResource: language.rawValue, withExtension: "lproj")
        return (language, url.flatMap(Bundle.init(url:)) ?? Bundle.main)
    })

    public static func text(_ key: String.LocalizationValue) -> String {
        let language = current
        return String(localized: key, bundle: bundles[language], locale: language.locale)
    }
}

public struct GameLanguageHost<Content: View>: View {
    public enum Product { case board, cards }
    private let product: Product
    private let content: (URL?) -> Content
    @AppStorage(GameLanguage.key) private var choice = GameLanguage.initialChoice
    @State private var invitation: URL?

    public init(_ product: Product, @ViewBuilder content: @escaping (URL?) -> Content) {
        self.product = product
        self.content = content
    }

    public var body: some View {
        if let language = GameLanguage(rawValue: choice) {
            content(invitation)
                .environment(\.locale, language.locale)
        } else {
            LanguageChooser(cards: product == .cards, selected: nil) { choice = $0.rawValue }
                .onOpenURL { invitation = $0 }
        }
    }
}

public struct GameLanguageButton: View {
    @AppStorage(GameLanguage.key) private var choice = GameLanguage.initialChoice
    @State private var editing = false

    public init() {}

    public var body: some View {
        Button {
            editing = true
        } label: {
            Label("游戏语言", systemImage: "globe")
                .labelStyle(.iconOnly)
                .font(.title3)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityValue(Text(verbatim: GameLanguage.current.name))
        .accessibilityIdentifier("game-language")
        .sheet(isPresented: $editing) {
            LanguageChooser(cards: false, selected: GameLanguage(rawValue: choice)) {
                choice = $0.rawValue
                editing = false
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .onOpenURL { _ in editing = false }
    }
}

private struct LanguageChooser: View {
    let cards: Bool
    let selected: GameLanguage?
    let select: (GameLanguage) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Image(systemName: selected != nil ? "globe" : cards ? "suit.club.fill" : "square.grid.3x3.fill")
                            .font(.system(size: 34, weight: .medium))
                            .foregroundStyle(.tint)
                            .accessibilityHidden(true)
                        Spacer()
                        if selected != nil {
                            Button { dismiss() } label: {
                                Label("关闭", systemImage: "xmark.circle.fill")
                                    .labelStyle(.iconOnly).font(.title2)
                                    .frame(width: 44, height: 44)
                            }
                            .accessibilityIdentifier("language-close")
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("选择游戏语言")
                            .font(.system(.largeTitle, design: .serif).bold())
                            .accessibilityAddTraits(.isHeader)
                        Text("游戏语言可以与设备语言不同。你可以随时在首页更改。")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(spacing: 0) {
                        ForEach(GameLanguage.allCases) { language in
                            Button { select(language) } label: {
                                HStack {
                                    Text(verbatim: language.name)
                                        .font(.title3.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .environment(\.locale, language.locale)
                                    Spacer(minLength: 12)
                                    Image(systemName: selected == language ? "checkmark" : "chevron.forward")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(.tint)
                                        .accessibilityHidden(true)
                                }
                                .padding(.vertical, 16)
                                .padding(.horizontal, 20)
                                .frame(minHeight: 62)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("language-" + language.rawValue)
                            .accessibilityAddTraits(selected == language ? .isSelected : [])
                            if language != GameLanguage.allCases.last { Divider().padding(.leading, 20) }
                        }
                    }
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
                }
                .frame(maxWidth: 460)
                .padding(26)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .tint(colorScheme == .dark ? .mint : Color(red: 0.06, green: 0.38, blue: 0.34))
    }
}
