import PlayTogetherKit
import SwiftUI

/// An unavailable Keychain may become readable after unlocking. Only offer
/// deletion when a save is present or has a known format problem.
struct BoardHostRestore: View {
    let session: GroupSession
    let authorizeHost: @MainActor () -> Bool
    @State private var saved: NearbySavedHost?
    @State private var issue: NearbyRoomError?
    @State private var confirmDiscard = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Section {
            if let saved {
                Label("上次创建的棋局", systemImage: "clock.arrow.circlepath")
                if let game = GroupSetup(advertisement: saved.gameID) { Text(game.summary).font(.headline) }
                Text(verbatim: saved.name + " · " + NearbyService.shortCode(for: saved.id))
                    .font(.subheadline.monospacedDigit())
                Button(saved.phase == .finished ? "查看上次的结果" : "恢复棋局") {
                    guard saved.phase != .lobby || authorizeHost() else { return }
                    do { try session.restoreHost() } catch { failed(error) }
                }
                .accessibilityIdentifier("resume-host")
            }
            if let issue {
                switch issue {
                case .invalidCheckpoint, .incompatibleCheckpoint:
                    Text("无法读取存档。请更新应用再试，或放弃这局棋。")
                case .checkpointExists:
                    Text("这个棋局已在另一个窗口打开。")
                default:
                    Text("暂时无法恢复棋局。请解锁设备并检查本地网络后重试。")
                    Button("重试", action: refresh)
                }
            }
            if saved != nil || issue == .invalidCheckpoint || issue == .incompatibleCheckpoint {
                Button("放弃存档", role: .destructive) { confirmDiscard = true }
                    .accessibilityIdentifier("discard-host")
                    .confirmationDialog("放弃后所有棋手都不能再继续这局棋。", isPresented: $confirmDiscard,
                                        titleVisibility: .visible) {
                        Button("放弃存档", role: .destructive) {
                            do {
                                try session.discardSavedHost()
                                refresh()
                            } catch { failed(error) }
                        }
                        Button("取消", role: .cancel) {}
                    } message: {
                        if let saved, let game = GroupSetup(advertisement: saved.gameID) { Text(game.summary) }
                    }
            }
        }
        .onChange(of: phase, initial: true) { if phase == .active { refresh() } }
    }

    private func refresh() {
        saved = nil
        issue = nil
        do { saved = try session.savedHost() } catch { failed(error) }
    }

    private func failed(_ error: Error) {
        issue = error as? NearbyRoomError ?? .checkpointFailed
    }
}
