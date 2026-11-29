import SwiftUI

// 月カレンダー（かけら帳1日のページ設計・段階5）: 日付の見出しを押すと出るシート。書いた日（かけらか場所がある日）に印。
// 気分の小さな字は 2026-11-28 に外した（/api/days は mood も返すが読まない）。
// Web の GET /api/days?month=YYYY-MM（src/pages/api/days.ts・src/lib/kakera/day-search.ts の monthDays）を読む。

/// 月カレンダーのシート。押すとその日へ。未来の日は押せない
struct TsukiSheet: View {
    let current: String
    let onPick: (String) -> Void
    @State private var month: String
    @State private var days: [String: DaySummaryRow] = [:]
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    init(current: String, onPick: @escaping (String) -> Void) {
        self.current = current
        self.onPick = onPick
        _month = State(initialValue: Tsuki.monthKey(current))
    }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
    private var today: String { JST.todayKey }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 6) {
                Text(Tsuki.title(month)).font(Theme.mono(17, weight: .medium)).foregroundStyle(Theme.ink)
                    .accessibilityIdentifier("monthTitle")
                Spacer()
                Button { month = Tsuki.shift(month, by: -1) } label: { Image(systemName: "chevron.left").font(.system(size: 13)) }
                    .buttonStyle(GhostButtonStyle(compact: true)).accessibilityLabel("前の月").accessibilityIdentifier("prevMonth")
                Button { month = Tsuki.shift(month, by: 1) } label: { Image(systemName: "chevron.right").font(.system(size: 13)) }
                    .buttonStyle(GhostButtonStyle(compact: true)).disabled(month >= Tsuki.monthKey(today))
                    .accessibilityLabel("次の月").accessibilityIdentifier("nextMonth")
                Button("閉じる") { dismiss() }.buttonStyle(LinkButtonStyle()).padding(.leading, 6)
            }
            .padding(.bottom, 14)
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(Array(["日", "月", "火", "水", "木", "金", "土"].enumerated()), id: \.offset) { _, w in
                    Text(w).sectionHeading().frame(maxWidth: .infinity).padding(.bottom, 6)
                }
                ForEach(Array(Tsuki.cells(month).enumerated()), id: \.offset) { _, d in
                    if let d { cell(d) } else { Color.clear.frame(height: 52) }
                }
            }
            Rule().padding(.top, 6)
            HStack(spacing: 14) {
                HStack(spacing: 5) { Circle().fill(Theme.ink).frame(width: 4, height: 4); Text("書いた日") }
            }
            .font(Theme.gothic(11)).foregroundStyle(Theme.muted).padding(.top, 8)
            if let error { Text(error).font(Theme.gothic(12)).foregroundStyle(Theme.accent).padding(.top, 8) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18).padding(.top, 22)
        .background(Theme.paper.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .task(id: month) {
            let target = month
            do {
                let rows = try await API.shared.days(month: target)
                if target == month { days = Dictionary(uniqueKeysWithValues: rows.map { ($0.date, $0) }); error = nil }
            } catch {
                if target == month { days = [:]; self.error = error.localizedDescription }
            }
        }
    }

    private func cell(_ d: String) -> some View {
        let future = d > today
        let s = days[d]
        let isCurrent = d == current
        // 型チェックを軽くするため、数字と読み上げの文言を先に作る（中身は同じ）
        let dayNumber: Int = Int(d.suffix(2)) ?? 0
        let spoken: String = "\(dayNumber)日" + (s?.written == true ? "・書いた日" : "")
        return Button {
            onPick(d)
            dismiss()
        } label: {
            VStack(spacing: 3) {
                Text("\(dayNumber)")
                    .font(Theme.mono(14, weight: d == today ? .semibold : .regular))
                    .foregroundStyle(future ? Theme.line : Theme.ink)
                HStack(spacing: 2) {
                    if s?.written == true { Circle().fill(Theme.ink).frame(width: 4, height: 4) }
                }
                .frame(height: 12)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(isCurrent ? Theme.ink : .clear, lineWidth: Theme.hairline))
            .overlay(alignment: .bottom) {
                if d == today { Rectangle().fill(Theme.accent).frame(width: 14, height: 1.5).padding(.bottom, 2) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(future)
        .accessibilityLabel(spoken)
        .accessibilityIdentifier("cal-\(d)")
    }
}
