import SwiftUI

struct LineupSeats: View {
    @Binding var draft: LineupDraft
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("上场棋手 · \(draft.setup.players - draft.vacancies) / \(draft.setup.players)")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if draft.title == .junqi {
                Text("军棋需要房主上场。").font(.footnote)
            } else if draft.waiting.contains(where: { $0.number == 0 }) {
                Text("房主休息，仍可管理房间。").font(.footnote)
            }
            if draft.teamGame { Text("1、3 号同队，2、4 号同队。").font(.footnote) }
            ForEach(Array(draft.slots.enumerated()), id: \.offset) { index, slot in
                if let member = draft.person(at: slot) {
                    row(member, position: index)
                } else {
                    Label {
                        seat(index)
                        Text("空位")
                    } icon: { Image(systemName: "circle.dashed") }
                    .foregroundStyle(.secondary)
                    .frame(minHeight: 44)
                    .accessibilityElement(children: .combine)
                }
            }
            ForEach(0..<draft.setup.computers, id: \.self) { index in
                Label("电脑 \(index + 1)", systemImage: "desktopcomputer")
                    .frame(minHeight: 44)
            }
            if !draft.waiting.isEmpty {
                Text("等候下一局").font(.headline).accessibilityAddTraits(.isHeader)
                if draft.vacancies == 0 && draft.setup.computers == 0 && draft.waiting.contains(where: \.eligible) {
                    Text("先点选一位上场棋手，再换人。").font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(draft.waiting) { member in row(member, position: nil) }
            }
            let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            layout {
                Button { draft.recommend() } label: {
                    Label("优先等候者", systemImage: "clock")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("lineup-recommend")
                Button { draft.recommend(random: true) } label: {
                    Label("随机选择", systemImage: "shuffle")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("lineup-shuffle")
            }
            .font(.subheadline.weight(.medium))
        }
    }

    @ViewBuilder private func seat(_ index: Int) -> some View {
        if draft.teamGame {
            if index.isMultiple(of: 2) { Text("甲队 · \(index + 1) 号位") }
            else { Text("乙队 · \(index + 1) 号位") }
        } else {
            Text("棋手 \(index + 1)")
        }
    }

    private func row(_ member: LineupMember, position: Int?) -> some View {
        let chosen = position != nil
        let mustPlay = member.number == 0 && draft.title == .junqi
        let selectable = chosen || (member.eligible && (draft.vacancies > 0 || draft.setup.computers > 0))
        return HStack(spacing: 4) {
            Button { draft.toggle(member.id) } label: {
                HStack {
                    Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: member.label).font(.body.weight(.medium))
                            .fixedSize(horizontal: false, vertical: true)
                        Group {
                            if member.number == 0 { Text("你 · 房主") }
                            if let position { seat(position) }
                            else { Text("等候下一局") }
                            if member.offline { Text("断线 · 保留座位") }
                            else if member.resting { Text("这局休息") }
                            else if member.requested { Text("想上场").foregroundStyle(.tint) }
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!selectable || mustPlay)
            .accessibilityAddTraits(chosen ? .isSelected : [])
            .accessibilityIdentifier("lineup-member-\(member.number)")
            if let position, position > 0 {
                Button { draft.moveUp(member.id) } label: {
                    Image(systemName: "arrow.up").frame(width: 44, height: 44)
                }
                .accessibilityLabel("将\(member.label)上移一位")
                .accessibilityIdentifier("lineup-up-\(member.number)")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }
}

#Preview("Teams and waiting players") {
    ScrollView {
        LineupSeats(draft: .constant(LineupDraft(
            setup: GroupSetup(.junqi, variant: .teamHidden), mode: .players,
            people: (0..<6).map {
                LineupMember(id: UUID(), number: $0, label: "Player \($0 + 1)", offline: $0 == 5, requested: $0 == 4)
            }
        )))
        .padding()
    }
}

#Preview("Open seats") {
    ScrollView {
        LineupSeats(draft: .constant(LineupDraft(
            setup: GroupSetup(.star, players: 4), mode: .players,
            people: [LineupMember(id: UUID(), number: 0, label: "Host")]
        )))
        .padding()
    }
}
