import CoreLocation
import CryptoKit
import Foundation
import MapKit

// Houmon.swift から、画面に依らない決まり・データの形を分けたもの（中身は元のまま）。
// アプリと Mac の swift test（ios/Package.swift・make unit）の両方がこのファイルをそのまま使う

/// 溜めておく訪問（送れるまで端末の UserDefaults に置く）
struct PendingVisit: Codable, Hashable {
    let id: String
    let at: String
    let lat: Double
    let lng: Double
    var name: String?
}

enum Houmon {
    /// 同じ訪問とみなす鍵: 到着の分＋位置（小数3桁・約100m）
    static func key(arrival: Date, coordinate: CLLocationCoordinate2D) -> String {
        let minute = Int((arrival.timeIntervalSince1970 / 60).rounded(.down))
        return String(format: "%d|%.3f|%.3f", minute, coordinate.latitude, coordinate.longitude)
    }

    /// 鍵から決まる ULID（時刻の部分は到着の分・残りは鍵のハッシュ）。同じ訪問は何度作っても同じ id
    /// （秒まで入れると、同じ訪問が数秒ずれて届いたときに別の id になる）
    static func visitID(arrival: Date, coordinate: CLLocationCoordinate2D) -> String {
        let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
        let minute = (arrival.timeIntervalSince1970 / 60).rounded(.down) * 60
        var ms = UInt64(max(0, minute * 1000))
        var time = [Character](repeating: "0", count: 10)
        for i in stride(from: 9, through: 0, by: -1) {
            time[i] = alphabet[Int(ms % 32)]
            ms /= 32
        }
        let digest = SHA256.hash(data: Data(key(arrival: arrival, coordinate: coordinate).utf8))
        let rest = digest.prefix(16).map { alphabet[Int($0 % 32)] }
        return String(time + rest)
    }

    /// 地名: 施設名があれば施設名、無ければ短い住所か市区町村。どれも無ければ nil（送る側で「訪れた場所」）
    static func placeName(_ item: MKMapItem?) -> String? {
        guard let item else { return nil }
        for s in [item.name, item.address?.shortAddress, item.addressRepresentations?.cityWithContext] {
            if let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { return s }
        }
        return nil
    }

    static let fallbackName = "訪れた場所"
}

extension Notification.Name {
    /// 場所が足された（自動記録を送り終えた）。1日のページが読み直す
    static let kakeraPlacesChanged = Notification.Name("kakeraPlacesChanged")
}
