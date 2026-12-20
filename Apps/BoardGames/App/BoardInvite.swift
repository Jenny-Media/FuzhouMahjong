import Foundation

enum BoardInvite {
    private static let publicScheme = "board-games"
    private static let registeredScheme: String? = {
        let types = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]]
        return (types?.first?["CFBundleURLSchemes"] as? [String])?.first?.lowercased()
    }()

    static func url(for id: UUID) -> String {
        "\(publicScheme)://join/\(id.uuidString)"
    }

    static func id(from url: URL) -> UUID? {
        // QR codes use the public scheme. A QA install registers its own suffixed scheme.
        guard let scheme = url.scheme?.lowercased(),
              scheme == publicScheme || scheme == registeredScheme,
              let id = UUID(uuidString: url.lastPathComponent),
              url.absoluteString.lowercased() == "\(scheme)://join/\(id.uuidString.lowercased())"
        else { return nil }
        return id
    }
}
