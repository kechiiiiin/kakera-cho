import XCTest
@testable import Kakera

/// 日記に出す通信が失敗しても、サーバでは公開済みのことがある不具合の受け入れ条件：
/// 押した時刻（requestedAt）より後に published_at があれば公開済み、前なら未公開、nikki が無ければ未公開。
final class PublishRecoveryTests: XCTestCase {
    private func nikki(publishedAt: Date, slug: String = "s") -> Nikki {
        Nikki(katachiId: "k1", slug: slug, publishedAt: JST.writtenAt(publishedAt), updatedAt: JST.writtenAt(publishedAt))
    }

    func testRewriteUpdatesOnlyUpdatedAtIsPublished() {
        // 書き足し: published_at は最初の公開の日時のまま、updated_at だけが進む
        let requestedAt = Date()
        let n = Nikki(katachiId: "k1", slug: "s", publishedAt: JST.writtenAt(requestedAt.addingTimeInterval(-86400)),
                      updatedAt: JST.writtenAt(requestedAt.addingTimeInterval(40)))
        XCTAssertTrue(PublishRecovery.isPublished(n, after: requestedAt))
    }

    func testSmallClockSkewStillPublished() {
        // 端末の時計が 30秒進んでいても、公開済みと読む
        let requestedAt = Date()
        XCTAssertTrue(PublishRecovery.isPublished(nikki(publishedAt: requestedAt.addingTimeInterval(-30)), after: requestedAt))
    }

    func testPublishedAfterRequestedAtIsPublished() {
        let requestedAt = Date()
        let publishedAt = requestedAt.addingTimeInterval(5)
        XCTAssertTrue(PublishRecovery.isPublished(nikki(publishedAt: publishedAt), after: requestedAt))
    }

    func testPublishedBeforeRequestedAtIsNotPublished() {
        let requestedAt = Date()
        let publishedAt = requestedAt.addingTimeInterval(-300)
        XCTAssertFalse(PublishRecovery.isPublished(nikki(publishedAt: publishedAt), after: requestedAt))
    }

    func testPublishedExactlyAtRequestedAtIsPublished() {
        // written_at の形は秒までなので、比較は秒の粒度に揃えてから同じ瞬間を作る
        let requestedAt = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
        XCTAssertTrue(PublishRecovery.isPublished(nikki(publishedAt: requestedAt), after: requestedAt))
    }

    func testNoNikkiIsNotPublished() {
        let requestedAt = Date()
        XCTAssertFalse(PublishRecovery.isPublished(nil, after: requestedAt))
    }

    func testUnparsablePublishedAtIsNotPublished() {
        let requestedAt = Date()
        let broken = Nikki(katachiId: "k1", slug: "s", publishedAt: "not-a-date", updatedAt: "not-a-date")
        XCTAssertFalse(PublishRecovery.isPublished(broken, after: requestedAt))
    }
}
