import PlayTogetherAccess
import StoreKit
import SwiftUI

struct BoardPurchaseView: View {
    let access: BoardAccess
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.locale) private var locale

    private var needsProducts: Bool {
        access.tier != .lifetime &&
            (access.lifetimeProduct == nil || (access.trialEligibility == .eligible && access.trialProduct == nil))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    summary
                    if access.tier != .lifetime {
                        offers
                    }
                    feedback
                    Button("恢复购买") { Task { await access.restore() } }
                        .buttonStyle(.bordered)
                        .disabled(access.busy)
                        .accessibilityIdentifier("purchase-restore")
                }
                .controlSize(.large)
                .frame(maxWidth: 520, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(20)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("同桌棋院完整版")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }.accessibilityIdentifier("purchase-close")
                }
            }
        }
        .task(id: phase) {
            guard phase == .active else { return }
            access.refreshClock()
            if access.trialEligibility == .checking { await access.refreshEntitlements() }
            if !Task.isCancelled, needsProducts { await access.loadProducts() }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 14) {
            status
                .font(.headline)
                .accessibilityIdentifier("access-status")
            Label("同屏对弈免费，不限局数。加入朋友的附近棋局和断线重连也免费。", systemImage: "person.2")
            Label("每天可免费新开 \(BoardPolicy.dailyLimit) 局电脑陪练。继续上次的棋局不扣次数。", systemImage: "cpu")
            Divider()
            Label("完整版可创建附近棋局，电脑陪练不限局数。", systemImage: "person.2.wave.2")
                .fontWeight(.semibold)
        }
        .font(.subheadline)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    @ViewBuilder private var status: some View {
        switch access.tier {
        case .free:
            Text("今日剩余免费陪练局数：\(access.remainingPractice)")
        case .trial(let ends):
            let date = ends.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale))
            Text("免费体验将于 \(date) 到期")
        case .lifetime:
            Label("已永久解锁完整版", systemImage: "checkmark.seal.fill")
        }
    }

    @ViewBuilder private var offers: some View {
        if let price = access.lifetimeProduct?.displayPrice {
            VStack(alignment: .leading, spacing: 12) {
                if access.trialEligibility == .eligible, access.trialProduct != nil {
                    Text("确认后可免费体验完整版 14 天。到期后恢复免费版，不会自动扣费。你也可以选择一次支付 \(price) 永久解锁。")
                        .font(.subheadline)
                    Button {
                        Task { await access.purchase(BoardAccess.trialID) }
                    } label: {
                        offerLabel("开始 14 天免费体验", productID: BoardAccess.trialID)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("trial-start")
                }
                Button {
                    Task { await access.purchase(BoardAccess.lifetimeID) }
                } label: {
                    offerLabel("永久解锁 · \(price)", productID: BoardAccess.lifetimeID)
                }
                .buttonStyle(.borderedProminent)
                .tint(.jade)
                .accessibilityIdentifier("lifetime-buy")
                Text("永久解锁只需付费一次，无需订阅。开启体验或购买时需要联网，激活后可离线使用。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .disabled(access.busy || access.loadingProducts)
        }
        if access.trialEligibility == .unverified {
            Text(AccessMessage.trialHistoryUnverified.boardText).font(.subheadline)
        } else if access.trialEligibility == .used, access.tier == .free {
            Text("免费体验已结束。恢复购买不会重新开始计时。").font(.subheadline)
        }
    }

    private func offerLabel(_ title: LocalizedStringKey, productID: String) -> some View {
        VStack {
            Text(title)
            if access.pending.contains(productID) {
                Label("重试", systemImage: "arrow.clockwise").font(.footnote)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var feedback: some View {
        if access.busy {
            ProgressView("正在处理…")
        } else if access.loadingProducts {
            ProgressView("正在获取 App Store 价格…")
        }
        if let message = access.message, message != .trialHistoryUnverified {
            Text(message.boardText).accessibilityIdentifier("purchase-message")
        }
        if !access.offlineCacheAvailable {
            Text("无法在本机保存解锁记录。离线游玩前，请先联网恢复购买。")
                .font(.footnote).foregroundStyle(.secondary)
        }
        if needsProducts && !access.loadingProducts {
            if let message = access.catalogMessage {
                Text(message.boardText).accessibilityIdentifier("purchase-catalog-message")
            }
            Button("重新获取价格") { Task { await access.loadProducts() } }
                .disabled(access.busy)
                .accessibilityIdentifier("purchase-retry")
        }
    }
}

private extension AccessMessage {
    var boardText: LocalizedStringKey {
        switch self {
        case .trialUnavailable: "暂时无法获取免费体验，请稍后重试。"
        case .lifetimePriceUnavailable: "暂时无法获取完整版价格，请检查网络后重试。"
        case .lifetimePriceRequired: "请先联网获取完整版价格，再开启免费体验。"
        case .catalogUnavailable: "暂时无法获取购买信息，请检查网络后重试。"
        case .trialAlreadyUsed: "你已使用过 14 天免费体验。"
        case .trialHistoryUnverified: "无法确认是否用过免费体验，请尝试恢复购买。"
        case .purchaseNotAllowed: "此设备或账号限制了 App 内购买。"
        case .productUnavailable: "此项目暂时无法购买，请重新获取价格。"
        case .storefrontUnavailable: "当前 App Store 地区暂不提供此项目。"
        case .purchaseIncomplete: "购买未完成，请稍后重试。"
        case .pendingApproval: "正在等待购买批准，批准后将自动解锁。"
        case .approvalStatusUnknown: "无法确认上次请求的审批状态，请重试。"
        case .unverified: "无法验证购买记录，请尝试恢复购买。"
        case .updated: "购买记录已更新。"
        case .revoked: "购买已退款或撤销，你可以下完当前这局棋。"
        case .lifetimeRestored: "已恢复完整版。"
        case .trialRestored: "已恢复免费体验。"
        case .nothingToRestore: "没有找到已购买的完整版或仍有效的免费体验。"
        case .restoreFailed: "暂时无法恢复购买，请联网后重试。"
        }
    }
}
