import Foundation

// Tsuki.swift から、画面に依らない決まり・データの形を分けたもの（中身は元のまま）。
// アプリと Mac の swift test（ios/Package.swift・make unit）の両方がこのファイルをそのまま使う

/// その月の日ごと（Web の DaySummary のうち使う分。mood は読まない）
struct DaySummaryRow: Decodable, Hashable {
    let date: String
    let kakera: Int
    let places: Int

    var written: Bool { kakera + places > 0 }
}

enum Tsuki {
    /// 'YYYY-MM'
    static func monthKey(_ day: String) -> String { String(day.prefix(7)) }

    static func shift(_ month: String, by n: Int) -> String {
        let parts = month.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2 else { return month }
        let total = parts[0] * 12 + (parts[1] - 1) + n
        return String(format: "%04d-%02d", total / 12, total % 12 + 1)
    }

    /// 月の升目（日曜はじまり）。前の空き升は nil
    static func cells(_ month: String) -> [String?] {
        guard let first = JST.dayRange("\(month)-01")?.start else { return [] }
        let weekday = JST.calendar.component(.weekday, from: first) // 1 = 日
        let days = JST.calendar.range(of: .day, in: .month, for: first)?.count ?? 30
        return Array(repeating: nil, count: weekday - 1) + (1...days).map { String(format: "%@-%02d", month, $0) }
    }

    static func title(_ month: String) -> String {
        let p = month.split(separator: "-")
        guard p.count == 2, let m = Int(p[1]) else { return month }
        return "\(p[0])年\(m)月"
    }
}
