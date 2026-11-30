import Foundation

// 書く欄（App/MarkdownEditor.swift）の挿入位置・写真の高さの決め方のうち、画面に依らない部分だけを
// ここに純関数として置く（UIKit を持ち込まない・Tests/BlockInsertRulesTests.swift・PhotoPreviewRulesTests.swift で確かめる）。

// MARK: - ブロックの挿入（insertBlock）

/// 行として独立させてブロック（区切り線・埋め込みの URL・写真の記法）を入れる計画。
/// カーソルの行が空ならその行に、空でなければ次の行に（位置は UTF-16 の単位・NSRange で扱う）
enum BlockInsertRules {
    struct Plan: Equatable {
        /// 置き換える範囲
        let replace: NSRange
        /// 置き換える文字
        let text: String
        /// 入れたあとのカーソル位置
        let select: NSRange
    }

    /// - Parameters:
    ///   - lineStart: カーソルの行の開始位置（UTF-16）
    ///   - lineText: カーソルの行の文字列（末尾の改行は含まない）
    ///   - hadNewline: その行がもともと改行で終わっていたか（本文の最後の行なら false）
    ///   - block: 入れるブロック
    static func plan(lineStart: Int, lineText: String, hadNewline: Bool, block: String) -> Plan {
        let blockLen = (block as NSString).length
        if lineText.trimmingCharacters(in: .whitespaces).isEmpty {
            let at = NSRange(location: lineStart, length: (lineText as NSString).length)
            let text = block + (hadNewline ? "" : "\n")
            return Plan(replace: at, text: text, select: NSRange(location: lineStart + blockLen + 1, length: 0))
        } else {
            let end = lineStart + (lineText as NSString).length
            let text = "\n" + block + (hadNewline ? "" : "\n")
            return Plan(replace: NSRange(location: end, length: 0), text: text, select: NSRange(location: end + (text as NSString).length, length: 0))
        }
    }
}

// MARK: - 写真の行の高さ（MarkdownStyler.photoHeight）

/// 写真の行の下に空ける高さの決め方。幅いっぱい・縦横比（高さ÷幅）を保ちつつ、
/// 書く欄の見える高さ（キーボードが出ていれば狭くなる）の上限の内側に収める
/// （貼った・選んだ直後、画像の上に大きな空白を作らないため・2026-11-30）。
enum PhotoPreviewRules {
    /// 縦長を正方形で切る既定の縦横比（アスペクト比が分かるまでの仮の値）
    static let defaultAspect = 0.75
    /// 見える高さに対する上限の割合
    static let visibleHeightCap = 0.6

    static func height(width: Double, aspect: Double?, visibleHeight: Double?) -> Double {
        guard width > 0 else { return 0 }
        let byAspect = width * min(aspect ?? defaultAspect, 1.0)
        guard let visible = visibleHeight, visible > 0 else { return byAspect }
        return min(byAspect, max(1, visible * visibleHeightCap))
    }
}

// MARK: - 画像の寸法（上げる前に縦横比を決める）

/// JPEG・PNG の先頭を読んで画素の幅・高さを返す（画像を展開しない）。読めなければ nil。
/// Web の src/lib/image/dimensions.ts と同じ決まり（SOF の区画・PNG の IHDR）。EXIF の向きは見ない
/// （アプリが上げる JPEG は JPEG.make が向きを画素に焼き、EXIF を落としている）
enum ImageSize {
    static func of(_ data: Data) -> (width: Int, height: Int)? {
        let b = [UInt8](data.prefix(256 * 1024))
        if b.count >= 24, b[0] == 0x89, b[1] == 0x50, b[2] == 0x4E, b[3] == 0x47 {
            let w = Int(b[16]) << 24 | Int(b[17]) << 16 | Int(b[18]) << 8 | Int(b[19])
            let h = Int(b[20]) << 24 | Int(b[21]) << 16 | Int(b[22]) << 8 | Int(b[23])
            return w > 0 && h > 0 ? (w, h) : nil
        }
        guard b.count >= 4, b[0] == 0xFF, b[1] == 0xD8 else { return nil }
        var i = 2
        while i + 3 < b.count {
            guard b[i] == 0xFF else { i += 1; continue }
            var m = b[i + 1]
            var j = i + 1
            while m == 0xFF, j + 1 < b.count { j += 1; m = b[j] } // 埋めの FF
            i = j - 1
            if m == 0xD8 || m == 0x01 || (0xD0...0xD7).contains(m) { i += 2; continue }
            if m == 0xD9 || m == 0xDA { return nil } // 画素の前に SOF が無かった
            guard i + 3 < b.count else { return nil }
            let len = Int(b[i + 2]) << 8 | Int(b[i + 3])
            if (0xC0...0xCF).contains(m), m != 0xC4, m != 0xC8, m != 0xCC {
                guard i + 8 < b.count else { return nil }
                let h = Int(b[i + 5]) << 8 | Int(b[i + 6])
                let w = Int(b[i + 7]) << 8 | Int(b[i + 8])
                return w > 0 && h > 0 ? (w, h) : nil
            }
            guard len >= 2 else { return nil }
            i += 2 + len
        }
        return nil
    }
}
