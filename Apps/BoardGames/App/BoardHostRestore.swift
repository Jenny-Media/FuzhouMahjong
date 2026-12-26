import PlayTogetherKit
import SwiftUI

/// Load from the containing screen. SwiftUI can omit an empty section from a lazy list,
/// so a lifecycle callback on the section itself may never run.
struct BoardHostSave {
    private(set) var saved: NearbySavedHost?
    private(set) var issue: NearbyRoomError?

    var action: LocalizedStringKey {
        guard issue == nil, let saved else { return "重试" }
        switch saved.phase {
        case .lobby: return "返回房间"
        case .playing: return "继续对弈"
        case .paused: return "恢复房间"
        case .finished: return "查看上局结果"
        }
    }

    var needsReview: Bool { saved != nil || issue != nil }

    @MainActor func canResume(authorizeHost: () -> Bool) -> Bool {
        guard let saved, issue == nil else { return false }
        return saved.phase != .lobby || authorizeHost()
    }

    var canDiscard: Bool {
        if let issue { return issue == .invalidCheckpoint || issue == .incompatibleCheckpoint }
        return saved != nil
    }

    @MainActor mutating func refresh(_ session: GroupSession) {
        self = BoardHostSave()
        do { saved = try session.savedHost() } catch { failed(error) }
    }

    mutating func failed(_ error: Error) {
        issue = error as? NearbyRoomError ?? .checkpointFailed
    }

    /// Never apply an old confirmation to a different room or a more recent move.
    @MainActor mutating func matches(_ preview: BoardHostSave, in session: GroupSession) -> Bool {
        refresh(session)
        return canDiscard && preview.canDiscard && saved?.id == preview.saved?.id
            && saved?.revision == preview.saved?.revision && issue == preview.issue
    }
}

struct BoardHostRestore: View {
    let session: GroupSession
    @Binding var state: BoardHostSave
    let authorizeHost: @MainActor () -> Bool
    let replacement: HomeRules
    let resumed: () -> Void
    let create: (_ replacing: Bool) -> Void
    @State private var pendingDiscard: BoardHostSave?
    @State private var changed = false

    var body: some View {
        let preview = state
        Section {
            if let saved = preview.saved {
                let game = GroupSetup(advertisement: saved.gameID)
                HStack(spacing: 12) {
                    if let game {
                        BoardIllustration(game: game.title)
                            .frame(width: 78, height: 66).clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        if let game {
                            Text(game.summary).font(.headline)
                        }
                        Text(verbatim: saved.name + " · " + NearbyService.shortCode(for: saved.id))
                            .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                if preview.issue == nil {
                    if !saved.gameID.hasPrefix("room.") {
                        Text("旧版房间沿用原有规则。结束后可创建新房间。").font(.subheadline)
                    } else if saved.phase == .lobby || saved.phase == .finished {
                        Text("想和原来的棋友玩别的游戏？返回房间后选择“更换游戏”。").font(.subheadline)
                    } else {
                        Text("恢复房间可继续本局。若想更换游戏，请先结束本局。").font(.subheadline)
                    }
                    Button {
                        guard state.matches(preview, in: session) else { changed = true; return }
                        guard state.canResume(authorizeHost: authorizeHost) else { return }
                        do {
                            try session.restoreHost()
                            resumed()
                        } catch { state.failed(error) }
                    } label: {
                        Label(preview.action, systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("resume-host")
                }
            }
            if let issue = preview.issue {
                switch issue {
                case .invalidCheckpoint, .incompatibleCheckpoint:
                    Text("无法读取存档。请更新应用再试，或放弃这局棋。")
                case .checkpointExists:
                    Text("这个棋局已在另一个窗口打开。")
                default:
                    Text("暂时无法恢复棋局。请解锁设备并检查本地网络后重试。")
                }
                Button("重试") { state.refresh(session) }
                    .accessibilityIdentifier("retry-host")
            }
            LabeledContent("新房间") { Text(replacement.summary) }
            if !preview.needsReview {
                Button("创建房间") { if authorizeHost() { create(false) } }
                    .accessibilityIdentifier("retry-create-room")
            }
            if preview.canDiscard {
                Button("结束原房间并新建", role: .destructive) {
                    pendingDiscard = preview
                }
                .accessibilityIdentifier("discard-host")
                .alert("放弃后所有棋手都不能再继续这局棋。",
                       isPresented: Binding(get: { pendingDiscard != nil },
                                            set: { if !$0 { pendingDiscard = nil } }),
                       presenting: pendingDiscard) { target in
                    Button("结束原房间并新建", role: .destructive) {
                        guard state.matches(target, in: session) else { changed = true; return }
                        if authorizeHost() { create(true) }
                    }
                    .accessibilityIdentifier("confirm-discard-host")
                    Button("取消", role: .cancel) {}
                } message: { target in
                    if let saved = target.saved, let game = GroupSetup(advertisement: saved.gameID) {
                        Text("\(Text(game.summary)) · \(NearbyService.shortCode(for: saved.id))")
                    }
                }
            }
        }
        .alert("存档已变更或暂时不可用，请重新选择。", isPresented: $changed) {
            Button("关闭", role: .cancel) {}
        }
    }
}
