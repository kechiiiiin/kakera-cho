// 検証用の写真（撮影日時と位置を EXIF に入れた JPEG）を作る。make fixture が simctl addmedia で入れる。
// 使い方: swift photos.swift <出力ディレクトリ>
// 位置は駅・公園あたりの公共の場所（自宅の座標は入れない）
import AppKit
import ImageIO
import UniformTypeIdentifiers

let out = CommandLine.arguments[1]
// (ファイル名, EXIF の日時（ローカル時刻）, 色, 緯度, 経度)
let specs: [(String, String, NSColor, Double?, Double?)] = [
    // 2026-11-27（主な日・写真3枚）と、別の日から足す 11/20 の1枚（make shots-photos）
    ("p1-0805", "2026:11:27 08:05:12", .systemTeal, 35.6812, 139.7671),
    ("p2-1230", "2026:11:27 12:30:40", .systemOrange, 35.6586, 139.7454),
    ("p3-1720", "2026:11:27 17:20:00", .systemIndigo, nil, nil),
    ("p4-1120-other", "2026:11:20 10:10:00", .systemGreen, 35.7101, 139.8107),
    // 2026-11-08: 写真のまとまり（1・2・3・4・6枚）
    ("g1-0900", "2026:11:08 09:00:00", .systemTeal, 35.7000, 139.7500),
    ("g2-1000", "2026:11:08 10:00:00", .systemOrange, 35.6900, 139.7600),
    ("g2-1004", "2026:11:08 10:04:00", .systemOrange, 35.6903, 139.7603),
    ("g3-1100", "2026:11:08 11:00:00", .systemIndigo, 35.6800, 139.7700),
    ("g3-1103", "2026:11:08 11:03:00", .systemIndigo, 35.6802, 139.7702),
    ("g3-1106", "2026:11:08 11:06:00", .systemIndigo, 35.6804, 139.7704),
    ("g4-1200", "2026:11:08 12:00:00", .systemGreen, 35.6700, 139.7800),
    ("g4-1202", "2026:11:08 12:02:00", .systemGreen, 35.6702, 139.7802),
    ("g4-1204", "2026:11:08 12:04:00", .systemGreen, 35.6704, 139.7804),
    ("g4-1206", "2026:11:08 12:06:00", .systemGreen, 35.6706, 139.7806),
    ("g6-1300", "2026:11:08 13:00:00", .systemPink, 35.6600, 139.7900),
    ("g6-1302", "2026:11:08 13:02:00", .systemPink, 35.6602, 139.7902),
    ("g6-1304", "2026:11:08 13:04:00", .systemPink, 35.6604, 139.7904),
    ("g6-1306", "2026:11:08 13:06:00", .systemPink, 35.6606, 139.7906),
    ("g6-1308", "2026:11:08 13:08:00", .systemPink, 35.6608, 139.7908),
    ("g6-1310", "2026:11:08 13:10:00", .systemPink, 35.6610, 139.7910),
]
for (name, dt, color, lat, lng) in specs {
    let size = NSSize(width: 1200, height: 900)
    let img = NSImage(size: size)
    img.lockFocus()
    color.setFill(); NSRect(origin: .zero, size: size).fill()
    (name as NSString).draw(at: NSPoint(x: 40, y: 380), withAttributes: [
        .font: NSFont.monospacedSystemFont(ofSize: 90, weight: .bold), .foregroundColor: NSColor.white])
    img.unlockFocus()
    guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { fatalError("画像を作れない") }
    let url = URL(fileURLWithPath: out).appendingPathComponent("\(name).jpg") as CFURL
    guard let dest = CGImageDestinationCreateWithURL(url, UTType.jpeg.identifier as CFString, 1, nil) else { fatalError("書けない") }
    var props: [CFString: Any] = [
        kCGImagePropertyExifDictionary: [
            kCGImagePropertyExifDateTimeOriginal: dt, kCGImagePropertyExifDateTimeDigitized: dt,
            kCGImagePropertyExifOffsetTimeOriginal: "+09:00",
        ],
        kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFDateTime: dt],
    ]
    if let lat, let lng {
        props[kCGImagePropertyGPSDictionary] = [
            kCGImagePropertyGPSLatitude: lat, kCGImagePropertyGPSLatitudeRef: "N",
            kCGImagePropertyGPSLongitude: lng, kCGImagePropertyGPSLongitudeRef: "E",
        ]
    }
    CGImageDestinationAddImage(dest, cg, props as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { fatalError("書き出せない: \(name)") }
}
print("写真 \(specs.count) 枚")
