import PlayTogetherKit
import SwiftUI

/// Each app supplies its terminology and translations from its own string catalog.
public enum LobbyLabel {
    case nickname, nicknamePlaceholder, host, hostHint, hostFailed
    case joinSection, codePlaceholder, join, invalidCode, joinFailed, searchingNearby
    case full, returningOnly, approvalRequired
    case receivedInvite, roomCode(String), searchingInvite, inviteUnavailable, searchAgain, dismissInvite
    case connecting, awaitingApproval, cancel, ended, rejected, connectionFailed, browse
    case replacementNumber(Int)
    case localNetworkHint, openSettings, reconnect, reconnecting
    case players, emptySeat, offline, you, start, startFailed, waitingForHost
    case releaseOfflineSeat, releaseWarning, release, inviteCode(String), approve, decline, seatChanged
    case invite, share, qrCode, qrHint, qrFailed
    case scan, openingCamera, viewfinder, scanHint, invalidInvite, close
    case cameraDenied, cameraDeniedHint, cameraUnavailable, cameraUnavailableHint
}

public typealias LobbyLabels = @MainActor (LobbyLabel) -> LocalizedStringResource

public extension RoomAdmission {
    var lobbyHint: LobbyLabel? {
        switch self {
        case .open: nil
        case .full: .full
        case .returning: .returningOnly
        case .replacement: .approvalRequired
        }
    }
}

struct LobbyProgress: View {
    let title: LocalizedStringResource
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            Label(title, systemImage: "hourglass")
        } else {
            ProgressView(title)
        }
    }
}
