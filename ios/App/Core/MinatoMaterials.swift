import Foundation
import Observation

// Materials.swift から、画面に依らない決まり・データの形を分けたもの（中身は元のまま）。
// アプリと Mac の swift test（ios/Package.swift・make unit）の両方がこのファイルをそのまま使う

/// 港（minato）の材料: その日の分を読んで、種類ごとの塊（付箋）で並べる。押すと書きかけのかけらになる
@MainActor
@Observable
final class MinatoMaterials {
    private(set) var groups: [MaterialGroup] = []
    private(set) var status: [MaterialStatus] = []
    private(set) var error: String?
    private(set) var loaded = false
    private(set) var collecting = false
    /// 「今すぐ集める」の結果のうち、うまくいかなかったもの（小さく理由を出す）
    private(set) var collectNotes: [String] = []
    private(set) var collectedDay: String?
    private var day = ""

    /// 並べる順（本人の挙げた順）。ここに無いものは後ろに港の順で
    nonisolated static let order = ["tayori", "nobu", "health", "weather", "ambient", "hevy"]

    /// かけら帳の画面には出さない出どころ。港の収集は続ける（啓輔さん「やりとりは消してOK」2026-11-29・
    /// Mac の作業は 2026-11-30「思い出す材料を一覧に混ぜる」で画面に出さないことにした）
    nonisolated static let hidden: Set<String> = ["vault-log", "ambient"]

    static func title(_ g: MaterialGroup) -> String {
        switch g.source {
        case "tayori": return "読んだ記事"
        case "nobu": return "本"
        case "health": return "からだ帳"
        case "weather": return "天気"
        case "ambient": return "Mac の作業"
        case "hevy": return "筋トレ（Hevy）"
        default: return g.label
        }
    }

    var sortedGroups: [MaterialGroup] { Self.sortedGroups(groups) }

    /// 港の最後の集めで error になった出どころ（材料が欠けている理由）。かけら帳に出さない出どころは除く
    var errors: [MaterialStatus] { Self.errors(status) }

    nonisolated static func sortedGroups(_ groups: [MaterialGroup]) -> [MaterialGroup] {
        groups.filter { !$0.items.isEmpty && !Self.hidden.contains($0.source) }.sorted { a, b in
            (Self.order.firstIndex(of: a.source) ?? 99) < (Self.order.firstIndex(of: b.source) ?? 99)
        }
    }

    nonisolated static func errors(_ status: [MaterialStatus]) -> [MaterialStatus] {
        status.filter { $0.status == "error" && !Self.hidden.contains($0.source) }
    }

    func load(_ day: String) async {
        if self.day != day {
            self.day = day
            groups = []
            status = []
            loaded = false
            error = nil
            if collectedDay != day { collectNotes = [] }
        }
        guard API.shared.isConfigured(.minato) else {
            loaded = true
            return
        }
        do {
            let r = try await API.shared.materials(on: day)
            guard r.date == self.day else { return }
            groups = r.groups
            status = r.status
            error = nil
        } catch {
            guard day == self.day else { return }
            groups = []
            self.error = error.localizedDescription
        }
        loaded = true
    }

    /// 今すぐ集める → 読み込み直す
    func collectNow() async {
        let target = day
        collecting = true
        defer { collecting = false }
        do {
            let r = try await API.shared.collect(on: target)
            collectedDay = target
            collectNotes = r.results.filter { $0.status != "ok" }.map { res in
                let what = res.status == "skipped" ? "見送り" : "失敗"
                return "\(res.label): \(what)" + (res.reason.map { "（\($0)）" } ?? "")
            }
        } catch {
            collectedDay = target
            collectNotes = ["集められませんでした: \(error.localizedDescription)"]
        }
        await load(target)
    }

    // MARK: その日の一行（歩数）

    /// 例「19,138歩」。無ければ nil。
    /// 天気・気温は出さない（かけら帳1日のページ設計・2026-11-28 啓輔さん）。港の天気の材料はそのまま「思い出す材料」に残る
    var daySummary: String? {
        guard let day = groups.first(where: { $0.source == "health" })?.items.first(where: { $0.detail["kind"]?.string == "day" }),
              let steps = day.detail["metrics"]?.array.first(where: { $0["metric"]?.string == "steps" })?["value"]?.number else { return nil }
        return "\(Self.grouped(Int(steps.rounded())))歩"
    }

    private static func grouped(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        return f.string(from: NSNumber(value: n)) ?? String(n)
    }

    // MARK: 材料 → かけら

    /// 一覧に出す小さな添え書き
    nonisolated static func sub(_ m: Material) -> String? {
        switch m.source {
        case "tayori": return m.detail["feed_title"]?.string
        case "health":
            if let k = m.detail["kcal"]?.number { return "\(Int(k.rounded()))kcal" }
            return nil
        case "hevy":
            let names = m.detail["exercises"]?.array.compactMap { $0["title"]?.string } ?? []
            return names.isEmpty ? nil : names.prefix(4).joined(separator: "・") + (names.count > 4 ? " ほか" : "")
        default: return nil
        }
    }

    nonisolated static func displayTitle(_ m: Material) -> String {
        return m.title
    }

    /// 書きかけの本文
    nonisolated static func body(_ m: Material) -> String {
        switch m.source {
        case "tayori":
            // 第一弾と同じ: URL を一行に置き（リンクカードになる）、便りのコメントがあれば添える
            var b = m.url ?? m.title
            if let c = m.detail["comment"]?.string { b += "\n\n" + c }
            return b + "\n"
        case "hevy":
            let lines = (m.detail["exercises"]?.array ?? []).compactMap { e -> String? in
                guard let t = e["title"]?.string else { return nil }
                let sets = e["sets"]?.array.count ?? 0
                return sets > 0 ? "- \(t)（\(sets)セット）" : "- \(t)"
            }
            return ([m.title] + lines).joined(separator: "\n") + "\n"
        default:
            var b = displayTitle(m)
            if let u = m.url { b += "\n" + u }
            return b + "\n"
        }
    }
}
