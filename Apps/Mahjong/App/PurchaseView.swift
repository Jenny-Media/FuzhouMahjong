import FuzhouAccess
import SwiftUI

public enum AccessReason: String, Identifiable {
    case settings, solo, hosting
    public var id: String { rawValue }
    @MainActor var title: String {
        switch self {
        case .settings: localizedString("免费版与完整版")
        case .solo: localizedString("继续玩单机")
        case .hosting: localizedString("创建附近牌桌")
        }
    }
}

extension GameAccess {
    var statusTitle: String {
        switch tier {
        case .lifetime: localizedString("已解锁完整版")
        case .trial: localizedString("14 天免费体验中")
        case .free: trialEligibility == .used ? localizedString("免费体验已结束") : localizedString("免费版")
        }
    }
    var soloAllowanceText: String {
        switch tier {
        case .lifetime:
            localizedString("单机不限局数，也可创建附近牌桌")
        case .trial(let ends):
            localizedString("体验于 \(ends.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: GameLanguagePreference.shared.locale))) 到期")
        case .free:
            localizedString("今天还可新开 \(remainingSoloHands) 局单机。加入牌友的牌桌免费。")
        }
    }
}

@MainActor
private extension GameAccess.Message {
    var localizedText: String {
        switch self {
        case .trialUnavailable: localizedString("暂时无法获取免费体验。请重新获取购买信息。")
        case .lifetimePriceUnavailable: localizedString("暂时无法获取完整版价格。请检查 App Store 账号和地区，再试一次。")
        case .catalogUnavailable: localizedString("暂时无法获取购买信息。请检查网络后重试。")
        case .trialAlreadyUsed: localizedString("你已经开启过 14 天免费体验。恢复购买不会重新开始计时。")
        case .trialHistoryUnverified: localizedString("暂时无法确认这个账号是否用过免费体验。请点「恢复购买」再试一次。")
        case .lifetimePriceRequired: localizedString("请先联网获取完整版价格，再确认开始免费体验。")
        case .purchaseNotAllowed: localizedString("这台设备或账号暂时无法进行 App 内购买。请检查设备上的购买限制。")
        case .productUnavailable: localizedString("App Store 暂时无法提供此项目。请重新获取购买信息。")
        case .storefrontUnavailable: localizedString("你所在的 App Store 地区暂不提供此项目。请检查账号地区。")
        case .purchaseIncomplete: localizedString("购买未完成。请稍后再试。")
        case .pendingApproval: localizedString("正在等待购买批准。批准后会自动解锁。")
        case .approvalStatusUnknown: localizedString("暂时无法确认上次请求的审批状态。你可以再试一次。")
        case .unverified: localizedString("暂时无法确认这笔购买。请重试或点「恢复购买」。")
        case .updated: localizedString("购买记录已更新。")
        case .revoked: localizedString("购买已退款或撤销。你可以打完当前这一局。")
        case .lifetimeRestored: localizedString("已恢复完整版。")
        case .trialRestored: localizedString("已恢复免费体验。")
        case .nothingToRestore: localizedString("没找到完整版购买记录或仍有效的免费体验。")
        case .restoreFailed: localizedString("暂时无法恢复购买。请联网后重试。")
        }
    }
}

// The Mac can present a sheet outside the original SwiftUI environment.
// Pass the same observable purchase manager through every entry point.
struct PurchaseSheet: View {
    let reason: AccessReason
    let access: GameAccess
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        PurchaseView(reason: reason, access: access, close: { dismiss() })
            .mahjongPresentationLanguage()
    }
}

struct PurchaseView: View {
    let reason: AccessReason
    let access: GameAccess
    var close: (() -> Void)? = nil
    @Environment(\.scenePhase) private var scenePhase

    private var catalogIncomplete: Bool {
        guard access.tier != .lifetime else { return false }
        return access.lifetimeProduct == nil || (access.trialEligibility == .eligible && access.trialProduct == nil)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(reason.title).font(TeaTheme.display)
                        .accessibilityAddTraits(.isHeader)
                    Text(access.statusTitle).font(.headline).foregroundStyle(TeaTheme.brass)
                        .accessibilityIdentifier("access-status")
                    Text("免费版也能离线玩单机。").font(.subheadline)
                    Text(access.soloAllowanceText).font(.subheadline).foregroundStyle(TeaTheme.muted)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(Felt(inlaid: true))
                VStack(alignment: .leading, spacing: 16) {
                    feature("单机不限局数", detail: "随时和三位电脑玩家一起打牌。", icon: "person.fill")
                    feature("自己创建牌桌", detail: "你当房主，附近的牌友可以免费加入。", icon: "person.3.fill")
                }
                .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .teaPanel()

                Text("开启体验或购买完整版时需要联网。激活后，已解锁的功能也能离线使用。")
                    .font(.footnote).foregroundStyle(TeaTheme.muted)

                if access.tier == .lifetime {
                    Label("已拥有完整版，无需再次购买", systemImage: "checkmark.seal.fill")
                        .font(.headline).foregroundStyle(TeaTheme.gain)
                        .accessibilityIdentifier("lifetime-owned")
                } else {
                    if access.trialEligibility == .eligible {
                        VStack(alignment: .leading, spacing: 10) {
                            Button {
                                Task { await access.purchase(GameAccess.trialID) }
                            } label: {
                                purchaseLabel(localizedString("开始 14 天免费体验"), for: GameAccess.trialID)
                            }
                            .buttonStyle(TeaButtonStyle(prominent: false))
                            .disabled(access.busy || access.loadingProducts || access.trialProduct == nil || access.lifetimeProduct == nil)
                            .accessibilityIdentifier("trial-start")
                            Text(trialTerms).font(.footnote).foregroundStyle(TeaTheme.muted)
                        }
                    } else if access.trialEligibility == .unverified {
                        Text(GameAccess.Message.trialHistoryUnverified.localizedText)
                            .font(.subheadline).foregroundStyle(TeaTheme.muted)
                            .accessibilityIdentifier("trial-history-status")
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Button {
                            Task { await access.purchase(GameAccess.lifetimeID) }
                        } label: {
                            let title = access.lifetimeProduct.map { localizedString("\($0.displayPrice) · 永久解锁完整版") }
                                ?? localizedString("永久解锁完整版")
                            purchaseLabel(title, for: GameAccess.lifetimeID)
                        }
                        .buttonStyle(TeaButtonStyle())
                        .disabled(access.busy || access.loadingProducts || access.lifetimeProduct == nil)
                        .accessibilityIdentifier("lifetime-buy")
                        Text("只需付一次，无需订阅。购买后，单机不限局数，也可创建附近牌桌。牌友可以免费加入。")
                            .font(.footnote).foregroundStyle(TeaTheme.muted)
                    }
                }
                if !access.offlineCacheAvailable {
                    Text("这台设备未能存下离线解锁记录。准备离线游玩时，请先联网恢复购买，再检查完整版是否可用。")
                        .font(.footnote).foregroundStyle(TeaTheme.muted)
                }
                if access.busy || access.loadingProducts {
                    ProgressView(access.busy ? localizedString("正在处理…") : localizedString("正在获取 App Store 价格…"))
                }
                if let message = access.message, message != .trialHistoryUnverified {
                    Text(message.localizedText).font(.subheadline).foregroundStyle(TeaTheme.muted)
                        .accessibilityIdentifier("purchase-message")
                }
                if catalogIncomplete {
                    if !access.loadingProducts, let message = access.catalogMessage {
                        Text(message.localizedText).font(.subheadline).foregroundStyle(TeaTheme.muted)
                            .accessibilityIdentifier("purchase-catalog-message")
                    }
                    Button("重新获取购买信息") { Task { await access.loadProducts() } }
                        .buttonStyle(TeaButtonStyle(prominent: false))
                        .disabled(access.busy || access.loadingProducts)
                        .accessibilityIdentifier("purchase-retry")
                }
                Button("恢复购买") { Task { await access.restore() } }
                    .buttonStyle(TeaButtonStyle(prominent: false))
                    .disabled(access.busy).accessibilityIdentifier("purchase-restore")
                Text("免费版每天可新开 \(PlayArchive.dailyLimit) 局单机。从发牌到胡牌或流局算一局，继续上次的同一局不扣次数。你也可以免费加入牌友的牌桌、切换牌面和查看玩法指南。")
                    .font(.footnote).foregroundStyle(TeaTheme.muted)
            }
            .padding(TeaTheme.gutter)
            .frame(maxWidth: TeaTheme.contentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier("purchase-scroll")
        .safeAreaInset(edge: .top, spacing: 0) {
            if let close {
                HStack {
                    Text("完整版与免费体验")
                        .font(.subheadline.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("完成", action: close)
                        .buttonStyle(TeaButtonStyle(prominent: false))
                }
                .padding(.horizontal, TeaTheme.gutter)
                .padding(.vertical, 8)
                .frame(maxWidth: TeaTheme.contentWidth)
                .frame(maxWidth: .infinity)
                .background(TeaTheme.canvas)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(TeaTheme.line).frame(height: 1).allowsHitTesting(false)
                }
            }
        }
        .modifier(HingeSafeContent())
        .teaBackdrop()
        .foregroundStyle(TeaTheme.ink)
        .navigationTitle("完整版与免费体验")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            access.refreshClock()
            if catalogIncomplete { await access.loadProducts() }
        }
    }
    private func purchaseLabel(_ title: String, for productID: String) -> some View {
        VStack(spacing: 3) {
            Text(title)
            if access.pending.contains(productID) {
                Label("重试", systemImage: "arrow.clockwise").font(.footnote)
            }
        }
        .frame(maxWidth: .infinity)
    }
    private var trialTerms: String {
        let price = access.lifetimeProduct?.displayPrice ?? localizedString("App Store 显示的价格")
        return localizedString("确认后开始 14 天免费体验。期间单机不限局数，也可以创建附近牌桌。到期不会自动扣费，之后会回到免费版。你可以选择按 \(price) 一次买下完整版。")
    }
    private func feature(_ title: LocalizedStringKey, detail: LocalizedStringKey, icon: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(TeaTheme.brass)
                .frame(width: 34, height: 34)
                .background(TeaTheme.canvas, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(TeaTheme.muted)
            }
        }
    }
}
