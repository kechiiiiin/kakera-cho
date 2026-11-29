import Foundation

// 貼り付け（ペースト）の判定。画面に依らない決まりだけをここに置く（アプリと Mac の swift test の両方が使う）。
// Web 版の決まり（かけらエディタ設計）と同じ: 他所からの貼り付けは文字だけ（書式は持ち込まない）・画像だけの貼り付けは写真に。
// クリップボードに文字と画像が両方あるときは文字を優先する（Web 版と同じ・曖昧にしない）。
enum PasteRule {
    enum Decision: Equatable {
        /// 書式なしの文字をそのまま入れる
        case text(String)
        /// 写真として入れる（枚数）
        case photos(Int)
        /// 何も貼るものが無い（既定の動きに任せる）
        case none
    }

    /// string: クリップボードの文字列（無ければ nil）。imageCount: クリップボードの画像の枚数
    static func decide(string: String?, imageCount: Int) -> Decision {
        if let s = string, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .text(s) }
        if imageCount > 0 { return .photos(imageCount) }
        return .none
    }

    /// 長押しメニューに「ペースト」を出すか（画像だけ・文字だけ・両方のいずれかがあれば出す）
    static func canPaste(hasString: Bool, hasImages: Bool) -> Bool { hasString || hasImages }
}
