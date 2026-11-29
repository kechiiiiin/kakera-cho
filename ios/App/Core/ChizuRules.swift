import CoreLocation
import Foundation
import MapKit

// Chizu.swift から、画面に依らない決まり・データの形を分けたもの（中身は元のまま）。
// アプリと Mac の swift test（ios/Package.swift・make unit）の両方がこのファイルをそのまま使う

/// 地図のピン（一覧の行と同じ番号）
struct ChizuPin: Identifiable, Hashable {
    let number: Int
    /// 一覧の行の id（TimelineItem.id・写真はまとまりの id「photos-最初の1枚の ref」）
    let itemID: String
    let lat: Double
    let lng: Double
    let title: String

    var id: String { itemID }
    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lng) }
}

/// 地図にだけ出す小さな点（番号なし）: 名前が住所の形の自動記録（Basho.isAddressOnly）。一覧の行にはならない
struct ChizuDot: Identifiable, Hashable {
    let id: String
    let lat: Double
    let lng: Double

    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lng) }
}

enum Chizu {
    /// 名前が住所の形の自動記録（座標があるものだけ）を、番号なしの小さな点として地図に残す
    static func dots(_ basho: [Basho]) -> [ChizuDot] {
        basho.filter { Basho.isAddressOnly(name: $0.name, source: $0.source) }.compactMap { b in
            guard let lat = b.lat, let lng = b.lng else { return nil }
            return ChizuDot(id: b.id, lat: lat, lng: lng)
        }
    }

    /// 一覧の並び（時刻順）のまま、座標のある行に 1 から番号を振る。写真はまとまりに1つ
    /// （まとまりの中で最初に位置のある写真。2026-11-29「写真をもっと大きく」）。
    /// 予定は位置が無くても場所の文字をジオコーディングした座標（geocoded・場所の文字 → 座標）があれば使う
    static func pins(_ items: [TimelineItem], geocoded: [String: GeoPoint] = [:]) -> [ChizuPin] {
        var out: [ChizuPin] = []
        for row in DayPage.rows(items) {
            switch row {
            case .item(let item):
                guard let (p, title) = point(item, geocoded: geocoded) else { continue }
                out.append(ChizuPin(number: out.count + 1, itemID: item.id, lat: p.lat, lng: p.lng, title: title))
            case .photos(let ps):
                guard let first = ps.first(where: { $0.location != nil }), let l = first.location else { continue }
                out.append(ChizuPin(number: out.count + 1, itemID: row.id, lat: l.coordinate.latitude, lng: l.coordinate.longitude,
                                     title: "写真 \(JST.time(first.shownAt))"))
            }
        }
        return out
    }

    private static func point(_ item: TimelineItem, geocoded: [String: GeoPoint]) -> (GeoPoint, String)? {
        switch item {
        case .basho(let b):
            guard let lat = b.lat, let lng = b.lng else { return nil }
            return (GeoPoint(lat: lat, lng: lng), b.name)
        case .photo:
            return nil // 写真は rows() で .photos のまとまりになるので、ここには来ない（まとまりは呼び出し側で扱う）
        case .yotei(let y):
            if let l = y.yotei.location { return (GeoPoint(l.coordinate), y.yotei.title) }
            if let name = y.yotei.locationName, let g = geocoded[name] { return (g, y.yotei.title) }
            return nil
        case .kakera:
            return nil
        }
    }

    /// Google マップの経由地の上限（API の決まり）
    static let maxWaypoints = 9
    /// 移動の手段（電車と徒歩の暮らしに合わせて transit。Google マップ側で変えられる）
    static let travelMode = "transit"

    /// 「Google マップでルート」の URL。ピンが2つ未満なら nil。経由地は9まで（多ければ均等に間引く）
    static func googleMapsURL(_ pins: [ChizuPin]) -> URL? {
        guard pins.count >= 2, let first = pins.first, let last = pins.last else { return nil }
        let middle = Array(pins.dropFirst().dropLast())
        var c = URLComponents(string: "https://www.google.com/maps/dir/")!
        c.queryItems = [
            URLQueryItem(name: "api", value: "1"),
            URLQueryItem(name: "origin", value: latLng(first)),
            URLQueryItem(name: "destination", value: latLng(last)),
            URLQueryItem(name: "waypoints", value: thin(middle, to: maxWaypoints).map(latLng).joined(separator: "|")),
            URLQueryItem(name: "travelmode", value: travelMode),
        ]
        return c.url
    }

    /// 均等に間引く（先頭と末尾は残す）
    static func thin<T>(_ list: [T], to n: Int) -> [T] {
        guard list.count > n, n > 0 else { return list }
        if n == 1 { return [list[list.count / 2]] }
        return (0..<n).map { i in list[Int((Double(i) * Double(list.count - 1) / Double(n - 1)).rounded())] }
    }

    private static func latLng(_ p: ChizuPin) -> String { String(format: "%.6f,%.6f", p.lat, p.lng) }
}

/// 座標（緯度・経度）。ジオコーディングの控えにも使う
struct GeoPoint: Hashable {
    let lat: Double
    let lng: Double

    init(lat: Double, lng: Double) { self.lat = lat; self.lng = lng }
    init(_ c: CLLocationCoordinate2D) { self.init(lat: c.latitude, lng: c.longitude) }
}

/// 予定の場所の文字 → 座標の控え（メモリだけ・取れなかったものも覚えて引き直さない）
@MainActor
enum YoteiGeocodeCache {
    private static var cache: [String: GeoPoint?] = [:]

    static func known(_ names: [String]) -> [String: GeoPoint] {
        var out: [String: GeoPoint] = [:]
        for n in names { if let g = cache[n] ?? nil { out[n] = g } }
        return out
    }

    /// まだ引いていない名前だけ引く
    static func lookup(_ names: [String]) async -> [String: GeoPoint] {
        for n in Set(names) where cache[n] == nil {
            let c = await BashoGeocoder.coordinate(for: n)
            cache[n] = .some(c.map { GeoPoint(lat: $0.lat, lng: $0.lng) })
        }
        return known(names)
    }
}
