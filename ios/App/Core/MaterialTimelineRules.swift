import Foundation

// 思い出す材料をきょうの一覧に混ぜる決まり（かけら帳1日のページ設計「追加: 思い出す材料を一覧に混ぜる」・2026-11-30 啓輔さん決定）。
// 画面に依らない。アプリと Mac の swift test（make unit）の両方がこのファイルをそのまま使う。
//
// - 記事（tayori）・筋トレ（hevy）は材料の時刻の位置に1件ずつ
// - 天気（weather）・からだ帳（health）・本（nobu）は1日分のまとめとして一覧のいちばん上の「終日」に（本は 2026-11-30 追加の決定）
// - Mac の作業（ambient）・vault の log（vault-log）・知らない出どころは混ぜない（港の収集はそのまま）
// - 材料に付けたコメント＝材料に紐づいたかけら（D1 の kakera_material）は、その材料の行のすぐ下に寄せる
// - × で外した材料（D1 の material_hidden・/api/timeline-hidden の kind=material）は出さない

/// 一覧に混ぜる港の材料1件
struct TimelineMaterial: Hashable {
    let material: Material
    /// 一覧で並べる時刻（終日はその日の 0:00）
    let shownAt: Date
    /// 終日の段に置く（1日分のまとめ・時刻の無い材料）
    let isAllDay: Bool

    /// 外す印・紐づけの鍵（「出どころ|id」）
    var ref: String { material.markKey }
    /// 行の札（「記事」「読書」「筋トレ」「天気」「からだ」）
    var fuda: String { MaterialTimeline.fuda(material.source) ?? "" }
}

/// 材料の下に寄せて出すコメント（材料に紐づいたかけら）
struct TimelineComment: Hashable {
    let kakera: Kakera
    let parent: TimelineMaterial
}

enum MaterialTimeline {
    /// 一覧に混ぜる出どころと札。ここに無いもの（ambient・vault-log など）は混ぜない
    static func fuda(_ source: String) -> String? {
        switch source {
        case "tayori": return "記事"
        case "nobu": return "読書"
        case "hevy": return "筋トレ"
        case "weather": return "天気"
        case "health": return "からだ"
        default: return nil
        }
    }

    /// 1日分のまとめとして終日の段に置く出どころ
    static let allDaySources: Set<String> = ["weather", "health", "nobu"]

    /// 終日の段の中の並び（天気→からだ→読書。時刻の無い記事・筋トレは後ろ）
    static let allDayOrder = ["weather", "health", "nobu", "tayori", "hevy"]

    /// その日の材料を一覧の項目にする（混ぜない出どころ・外した材料を除く）
    static func items(_ groups: [MaterialGroup], on day: String, hidden: Set<String>) -> [TimelineMaterial] {
        let dayStart = JST.dayRange(day)?.start ?? .distantPast
        return groups.flatMap(\.items).compactMap { m in
            guard fuda(m.source) != nil, !hidden.contains(m.markKey) else { return nil }
            if !allDaySources.contains(m.source), let at = m.occurredDate {
                return TimelineMaterial(material: m, shownAt: at, isAllDay: false)
            }
            return TimelineMaterial(material: m, shownAt: dayStart, isAllDay: true)
        }
    }

    /// 同じ時刻のときの並びの鍵（終日の段は allDayOrder の順、その中は出どころの中の id）
    static func sortKey(_ t: TimelineMaterial) -> String {
        let i = allDayOrder.firstIndex(of: t.material.source) ?? allDayOrder.count
        return "\(i)|\(t.material.externalId)"
    }

    /// 材料に付けるコメント（かけら）の時刻: 時刻のある材料はその時刻。
    /// 終日の材料（天気・からだ・本）は押した時刻を、その日の同じ時・分に置く（今日なら今）
    static func commentAt(_ t: TimelineMaterial, on day: String, now: Date = JST.now) -> Date {
        if !t.isAllDay { return t.shownAt }
        if day == JST.dayKey(now) { return now }
        let at = DayPage.shownAt(taken: now, on: day)
        let range = DayPage.entryRange(day: day, now: now)
        return min(max(at, range.lowerBound), range.upperBound)
    }
}
