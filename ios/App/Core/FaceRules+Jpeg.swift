import Foundation

// Faces.swift から、画面に依らない JPEG の検査（EXIF の有無・落とし方）を分けたもの（中身は元のまま）。
// アプリと Mac の swift test（ios/Package.swift・make unit）の両方がこのファイルをそのまま使う

extension FaceRules {
    /// JPEG か（先頭が SOI）
    static func isJpeg(_ b: Data) -> Bool { b.count > 4 && b[b.startIndex] == 0xFF && b[b.startIndex + 1] == 0xD8 && b[b.startIndex + 2] == 0xFF }

    /// SOS より前の APP1 Exif の区画を落とした JPEG（画素はそのまま）
    static func strippingExif(_ data: Data) -> Data {
        let b = [UInt8](data)
        guard b.count > 4, b[0] == 0xFF, b[1] == 0xD8 else { return data }
        var out: [UInt8] = [0xFF, 0xD8]
        var i = 2
        while i + 4 <= b.count {
            guard b[i] == 0xFF else { break }
            let marker = b[i + 1]
            if marker == 0xDA || marker == 0xD9 { break } // SOS 以降は丸ごと残す
            if marker == 0xFF { out.append(0xFF); i += 1; continue }
            if marker >= 0xD0 && marker <= 0xD7 { out += b[i..<(i + 2)]; i += 2; continue }
            let len = Int(b[i + 2]) << 8 | Int(b[i + 3])
            let end = min(b.count, i + 2 + len)
            let isExif = marker == 0xE1 && len >= 8 && i + 10 <= b.count && Array(b[(i + 4)..<(i + 10)]) == Array("Exif\0\0".utf8)
            if !isExif { out += b[i..<end] }
            i = end
        }
        if i < b.count { out += b[i...] }
        return Data(out)
    }

    /// JPEG に EXIF（APP1 の "Exif\0\0"）が載っているか。SOS までの区画だけ見る（photo-face.ts の hasExif の写し）
    static func hasExif(_ data: Data) -> Bool {
        let b = [UInt8](data)
        guard b.count > 4, b[0] == 0xFF, b[1] == 0xD8, b[2] == 0xFF else { return false }
        var i = 2
        while i + 4 <= b.count {
            if b[i] != 0xFF { return false }
            let marker = b[i + 1]
            if marker == 0xD9 || marker == 0xDA { return false }
            if marker == 0xFF { i += 1; continue }
            if marker >= 0xD0 && marker <= 0xD7 { i += 2; continue }
            let len = Int(b[i + 2]) << 8 | Int(b[i + 3])
            if marker == 0xE1 && len >= 8 && i + 10 <= b.count && Array(b[(i + 4)..<(i + 10)]) == Array("Exif\0\0".utf8) { return true }
            i += 2 + len
        }
        return false
    }
}
