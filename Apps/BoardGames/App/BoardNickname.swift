import Foundation
import PlayTogetherUI

enum BoardNickname {
    static let storageKey = "board.nickname"
    static let limit = 12
    private static let legacyLimit = 18
    private static let byteLimit = 240

    static func prepareStoredName(in defaults: UserDefaults = .standard, language: GameLanguage = .current) {
        let stored = defaults.string(forKey: storageKey) ?? ""
        guard roomName(stored).isEmpty else { return }
        let pool = Suggestions(language: language)
        if let suggestion = (pool.names + pool.familyTitles).randomElement() {
            defaults.set(suggestion, forKey: storageKey)
        }
    }

    /// Older Board versions accepted 18 characters. Retain the same bounds for
    /// existing preferences and for the name sent in the advertisement and join.
    static func clean(_ raw: String) -> String {
        let name = roomName(raw)
        return name.isEmpty ? GameLanguage.text("棋友") : name
    }

    private static func roomName(_ raw: String) -> String {
        var result = ""
        for character in sanitized(raw).prefix(legacyLimit) {
            guard result.utf8.count + character.utf8.count <= byteLimit else { break }
            result.append(character)
        }
        return sanitized(result)
    }

    private static func sanitized(_ raw: String) -> String {
        let scalars = raw.unicodeScalars.filter { scalar in
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator: false
            default: true
            }
        }
        let name = String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
        // Keep joiners and variation selectors in emoji, but reject them on their own.
        let visible = name.unicodeScalars.contains {
            !$0.properties.isDefaultIgnorableCodePoint && !$0.properties.isWhitespace
                && $0.properties.generalCategory != .format && $0.value != 0x2800
        }
        return visible ? name : ""
    }

    /// Validate the entire edit before saving. Calling clean() here would silently
    /// truncate the input or substitute the fallback name for an empty draft.
    struct Draft {
        enum Problem { case empty, tooManyBytes, tooManyCharacters }

        let name: String
        let problem: Problem?

        var isLegacy: Bool { problem == nil && name.count > limit }
        var valueToSave: String? { problem == nil ? name : nil }

        init(_ raw: String, stored: String) {
            name = sanitized(raw)
            if name.isEmpty {
                problem = .empty
            } else if name.utf8.count > byteLimit {
                problem = .tooManyBytes
            } else if name.count > limit && (name.count > legacyLimit || name != sanitized(stored)) {
                problem = .tooManyCharacters
            } else {
                problem = nil
            }
        }
    }

    struct Suggestions {
        let names: [String]
        let familyTitles: [String]
        let columns: Int
        private static let pageSize = 12

        init(language: GameLanguage) {
            switch language {
            case .simplified:
                names = simplifiedNames
                familyTitles = simplifiedFamily
                columns = 4
            case .traditional:
                names = traditionalNames
                familyTitles = traditionalFamily
                columns = 4
            case .english:
                names = englishNames
                familyTitles = ["Mom", "Dad", "Grandma", "Grandpa", "Nana", "Papa", "Sis", "Bro", "Auntie", "Uncle", "Cousin"]
                columns = 3
            case .spanish:
                names = spanishNames
                familyTitles = ["Mamá", "Papá", "Abuela", "Abuelo", "Abue", "Hermana", "Hermano", "Tía", "Tío", "Prima", "Primo"]
                columns = 3
            }
        }

        func batch(stored: String, draft: String, previous: [String] = []) -> [String] {
            let excluded = Set(previous).union([sanitized(stored), sanitized(draft)])
            return Array(names.filter { !excluded.contains($0) }.shuffled().prefix(2 * columns))
        }

        var pageCount: Int { (familyTitles.count + Self.pageSize - 1) / Self.pageSize }

        func familyPage(_ index: Int) -> [String] {
            Array(familyTitles.dropFirst(index * Self.pageSize).prefix(Self.pageSize))
        }
    }

    // Keep these lists in sync with NearbyNickname in the Mahjong app. The apps
    // have separate preferences and independent build targets.
    private static let simplifiedNames = [
        "安", "宝", "彬", "晨", "川", "春", "丹", "冬", "东", "芳", "菲", "飞", "峰", "福", "海", "禾",
        "红", "华", "欢", "杰", "晶", "静", "凯", "康", "兰", "岚", "乐", "林", "琳", "龙", "梅", "米",
        "明", "敏", "楠", "宁", "鹏", "平", "萍", "青", "晴", "秋", "蓉", "荣", "松", "涛", "桃", "田",
        "文", "夏", "晓", "星", "雪", "阳", "宜", "英", "雨", "月", "远", "悦", "云", "珍", "竹", "卓",
    ].flatMap { ["阿\($0)", "小\($0)"] } + [
        "安安", "白白", "冰冰", "晨晨", "东东", "朵朵", "果果", "佳佳", "晶晶", "乐乐", "林林", "玲玲",
        "米米", "明明", "宁宁", "妞妞", "平平", "青青", "晴晴", "双双", "甜甜", "星星", "圆圆", "云云",
    ]

    private static let simplifiedFamily = [
        "哥哥", "姐姐", "弟弟", "妹妹", "爸爸", "妈妈", "爷爷", "奶奶", "外公", "外婆", "姥爷", "姥姥",
        "伯伯", "伯母", "叔叔", "婶婶", "阿姨", "姨妈", "姨父", "舅舅", "舅妈", "姑姑", "姑父", "姑妈",
        "表哥", "表姐", "表弟", "表妹", "堂哥", "堂姐", "堂弟", "堂妹",
    ]
    private static let traditionalNames = [
        "阿安", "阿寶", "阿晨", "阿東", "阿華", "阿傑", "阿凱", "阿蘭", "阿樂", "阿龍", "阿梅", "阿寧",
        "阿晴", "阿榮", "阿文", "阿陽", "阿雲", "小彬", "小春", "小芳", "小飛", "小玲", "小敏", "小雪",
        "安安", "朵朵", "佳佳", "樂樂", "米米", "妞妞", "青青", "甜甜", "星星", "圓圓",
    ]
    private static let traditionalFamily = [
        "哥哥", "姊姊", "弟弟", "妹妹", "爸爸", "媽媽", "爺爺", "奶奶", "外公", "外婆",
        "伯伯", "伯母", "叔叔", "嬸嬸", "阿姨", "姨丈", "舅舅", "舅媽", "姑姑", "姑丈",
        "表哥", "表姊", "表弟", "表妹", "堂哥", "堂姊", "堂弟", "堂妹",
    ]
    private static let englishNames = [
        "Alex", "Ari", "Ash", "Casey", "Charlie", "Dani", "Ellie", "Finn", "Frankie", "Jamie", "Jules", "Kai",
        "Leo", "Max", "Mia", "Nico", "Quinn", "Remy", "Riley", "Robin", "Sam", "Sasha", "Scout", "Theo", "Zoe",
    ]
    private static let spanishNames = [
        "Ale", "Ana", "Beto", "Cami", "Cata", "Dani", "Fede", "Gabi", "Isa", "Javi", "Juan", "Leo",
        "Lola", "Luci", "Lupe", "Luz", "Majo", "Mati", "Nico", "Paco", "Rafa", "Santi", "Sofi", "Tere", "Vale",
    ]
}
