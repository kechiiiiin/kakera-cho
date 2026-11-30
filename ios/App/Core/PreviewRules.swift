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
