import SwiftUI

// MARK: - 画面の部品

/// 材料の塊の見出し（写真・行った場所・読んだ記事…）。罫は引かず、見出しの黒字と塊の間の余白だけで区切る（2026-11-24 本人「区切りの印象が強い」→ 4案から A「余白だけ」）。
/// 見出しは黒 12.5pt 600・件数は灰の等幅。塊と塊の間は 30pt 空ける
struct NoteHeading: View {
    let title: String
    var count: Int? = nil
    var note: String? = nil
    /// 塊の上の余白。大きな節の罫の直後の最初の塊（写真）だけ詰める
    var top: CGFloat = 30

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title).font(Theme.gothic(12.5, weight: .semibold)).foregroundStyle(Theme.ink)
                if let count, count > 0 {
                    Text("\(count)").font(Theme.mono(11)).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 4)
                if let note {
                    Text(note).font(Theme.gothic(10.5)).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
            .padding(.top, 10).padding(.bottom, 8)
        }
        .padding(.top, top)
    }
}

/// 材料の一行（時刻・題・添え書き・使った印）。.frag-row と同じ形
struct MaterialLine: View {
    let time: Date?
    let title: String
    var sub: String? = nil
    var extra: String? = nil
    var used = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if let time {
                Text(JST.time(time))
                    .font(Theme.mono(11))
                    .foregroundStyle(Theme.muted)
                    .frame(width: 36, alignment: .leading)
                    .padding(.top, 3)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Theme.gothic(15)).foregroundStyle(used ? Theme.muted : Theme.ink).lineLimit(2).lineSpacing(4)
                    .multilineTextAlignment(.leading)
                if sub != nil || used {
                    HStack(spacing: 8) {
                        if let sub { Text(sub).font(Theme.gothic(11.5)).lineLimit(1) }
                        if used { UsedBadge() }
                    }
                    .foregroundStyle(Theme.muted)
                }
                if let extra {
                    Text(extra).font(Theme.gothic(12)).foregroundStyle(Theme.muted).lineLimit(3).lineSpacing(3)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12).padding(.horizontal, 2)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// 「かけらにした」印（灰の等幅のラベル）
struct UsedBadge: View {
    var body: some View {
        Text("かけらにした").font(Theme.mono(10.5)).foregroundStyle(Theme.muted).lineLimit(1).fixedSize()
    }
}

/// 港の一つの塊（見出し＋罫で区切った行）。長い塊は畳む
struct MaterialGroupNote: View {
    let group: MaterialGroup
    let used: UsedMarks
    let onMake: (Material) -> Void
    @State private var expanded = false

    private static let foldAt = 6

    var body: some View {
        let items = expanded ? group.items : Array(group.items.prefix(Self.foldAt))
        VStack(alignment: .leading, spacing: 0) {
            NoteHeading(title: MinatoMaterials.title(group), count: group.items.count)
            ForEach(items) { m in
                Button { onMake(m) } label: {
                    MaterialLine(time: m.occurredDate, title: MinatoMaterials.displayTitle(m), sub: MinatoMaterials.sub(m),
                                 extra: m.source == "tayori" ? m.detail["comment"]?.string : nil, used: used.isUsed(m))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("material-\(m.source)-\(m.externalId)")
                .ruledRow(last: m.id == items.last?.id)
            }
            if group.items.count > Self.foldAt {
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { expanded.toggle() }
                } label: {
                    if expanded {
                        Text("畳む")
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("ほかも見る")
                            Text("\(group.items.count - Self.foldAt)").font(Theme.mono(11)).foregroundStyle(Theme.muted)
                        }
                    }
                }
                .buttonStyle(LinkButtonStyle())
            }
        }
    }
}

/// 「思い出す材料」の見出しと「今すぐ集める」
struct MaterialsHeader: View {
    let minato: MinatoMaterials
    let canCollect: Bool
    let onCollect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            MajorHead(title: "思い出す材料", top: 52) {
                if minato.collecting {
                    HStack(spacing: 4) { ProgressView().controlSize(.mini); Text("集めています") }
                        .font(Theme.gothic(11)).foregroundStyle(Theme.muted)
                        .frame(minHeight: 36)
                } else {
                    Button("今すぐ集める", action: onCollect)
                        .buttonStyle(GhostButtonStyle())
                        .disabled(!canCollect)
                        .accessibilityIdentifier("collectNow")
                }
            }
            ForEach(minato.collectNotes, id: \.self) { n in
                Text(n).font(Theme.gothic(11)).foregroundStyle(Theme.muted).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(minato.errors, id: \.source) { s in
                Text("\(s.label): 前の集めで失敗" + (s.reason.map { "（\($0)）" } ?? ""))
                    .font(Theme.gothic(11)).foregroundStyle(Theme.accent)
                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
