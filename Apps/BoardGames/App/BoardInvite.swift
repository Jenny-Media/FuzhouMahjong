import Foundation
import PlayTogetherKit

enum BoardInvite {
    static let service = NearbyService(type: "_boards._tcp", inviteScheme: "board-games")

    private static let registeredScheme: String? = {
        let types = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]]
        return (types?.first?["CFBundleURLSchemes"] as? [String])?.first
    }()

    static func url(for id: UUID) -> String {
        // QR codes are always usable by public builds, even on a QA device.
        service.invitation(for: id)?.absoluteString ?? ""
    }

    static func id(from url: URL) -> UUID? {
        service.roomID(from: url, registeredScheme: registeredScheme)
    }
}
