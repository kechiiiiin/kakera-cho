import Foundation

/// 日記に出す通信が失敗したように見えても、サーバでは公開が済んでいることがある（写真のコピーと astro-blog への
/// 書き込みで 60秒を超え、応答が端末に届く前に切れる）。その判定だけを純関数にして、API から切り離してテストする。
enum PublishRecovery {
    /// 押した時刻（requestedAt）より後に公開されていれば公開済みとみなす。
    /// nikki が無い・published_at が読めない・押した時刻より前なら未公開
    static func isPublished(_ nikki: Nikki?, after requestedAt: Date) -> Bool {
        guard let nikki, let publishedAt = JST.parse(nikki.publishedAt) else { return false }
        return publishedAt >= requestedAt
    }
}
