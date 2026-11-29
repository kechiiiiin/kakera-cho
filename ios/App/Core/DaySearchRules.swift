import Foundation

// DaySearch.swift から、画面に依らない決まり・データの形を分けたもの（中身は元のまま）。
// アプリと Mac の swift test（ios/Package.swift・make unit）の両方がこのファイルをそのまま使う

struct KakeraHit: Decodable, Hashable { let id: String; let writtenAt: String; let excerpt: String }
struct PlaceHit: Decodable, Hashable { let id: String; let at: String; let name: String }

/// 検索の一行（かけらか場所）
struct DayHit: Identifiable, Hashable {
    enum Kind: Hashable { case kakera, basho }
    let id: String
    let kind: Kind
    /// +09:00 付き
    let at: String
    let text: String

    var day: String { String(at.prefix(10)) }
    var time: String { String(at.dropFirst(11).prefix(5)) }

    /// 新しい順に1本にする
    static func merge(kakera: [KakeraHit], places: [PlaceHit]) -> [DayHit] {
        (kakera.map { DayHit(id: "k-\($0.id)", kind: .kakera, at: $0.writtenAt, text: $0.excerpt) }
            + places.map { DayHit(id: "b-\($0.id)", kind: .basho, at: $0.at, text: $0.name) })
            .sorted { $0.at != $1.at ? $0.at > $1.at : $0.id < $1.id }
    }
}
