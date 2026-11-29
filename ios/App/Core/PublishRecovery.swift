import Foundation

/// 日記に出す通信が失敗したように見えても、サーバでは公開が済んでいることがある（写真のコピーと astro-blog への
/// 書き込みで 60秒を超え、応答が端末に届く前に切れる）。その判定だけを純関数にして、API から切り離してテストする。
enum PublishRecovery {
    /// 押した時刻（requestedAt）のあとに日記が書かれていれば公開済みとみなす。
    /// 見るのは updated_at（初回は published_at と同じ値・書き足しでは updated_at だけが進む＝src/lib/kakera/db.ts recordNikki）。
    /// 端末とサーバの時計のずれを clockSkew（既定 2分）まで許す。nikki が無い・読めない・それより前なら未公開
    static let clockSkew: TimeInterval = 120
    static func isPublished(_ nikki: Nikki?, after requestedAt: Date) -> Bool {
        guard let nikki, let writtenAt = JST.parse(nikki.updatedAt) else { return false }
        return writtenAt >= requestedAt.addingTimeInterval(-clockSkew)
    }
}
