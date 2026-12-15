import XCTest
import FSRS
@testable import AnkiKit

final class QueueCardSnapshotTests: XCTestCase {
    private let cards = [
        QueueCard(id: 1767185727823, deckId: 1_700_000_000_001, state: .new,
                  due: Date(timeIntervalSinceReferenceDate: 820_000_000.123456), newPosition: 0),
        QueueCard(id: 1767185727824, deckId: 1_700_000_000_002, state: .review,
                  due: Date(timeIntervalSinceReferenceDate: 820_100_000.5), newPosition: 3155, isSuspended: true),
        QueueCard(id: -5, deckId: 7, state: .relearning, due: Date(timeIntervalSinceReferenceDate: -1.25), newPosition: -1),
    ]

    func testRoundTripKeepsEveryFieldExactly() throws {
        let latest = Date(timeIntervalSinceReferenceDate: 820_200_000.987654321)
        let snapshot = QueueCardSnapshot(cards: cards, latestReview: latest)
        let decoded = try XCTUnwrap(QueueCardSnapshot.decode(snapshot.encoded()))
        XCTAssertEqual(decoded, snapshot)
        XCTAssertEqual(decoded.latestReview?.timeIntervalSinceReferenceDate.bitPattern, latest.timeIntervalSinceReferenceDate.bitPattern)
        XCTAssertEqual(snapshot.encoded().count, 21 + 34 * cards.count)
    }

    func testRoundTripWithoutReviewsAndWithoutCards() throws {
        XCTAssertEqual(QueueCardSnapshot.decode(QueueCardSnapshot(cards: cards, latestReview: nil).encoded())?.latestReview, nil)
        XCTAssertEqual(QueueCardSnapshot.decode(QueueCardSnapshot(cards: [], latestReview: nil).encoded())?.cards, [])
    }

    func testBrokenFilesAreRejected() {
        let data = QueueCardSnapshot(cards: cards, latestReview: Date()).encoded()
        XCTAssertNil(QueueCardSnapshot.decode(data.dropLast()), "잘린 파일")
        XCTAssertNil(QueueCardSnapshot.decode(Data()), "빈 파일")
        var wrongMagic = data
        wrongMagic[0] = UInt8(ascii: "X")
        XCTAssertNil(QueueCardSnapshot.decode(wrongMagic))
        var wrongVersion = data
        wrongVersion[4] = 99
        XCTAssertNil(QueueCardSnapshot.decode(wrongVersion))
        var wrongState = data
        wrongState[21 + 16] = 200
        XCTAssertNil(QueueCardSnapshot.decode(wrongState), "모르는 카드 상태")
    }

    func testMatchesOnlySameCountAndSameLatestReview() {
        let latest = Date(timeIntervalSinceReferenceDate: 820_200_000.5)
        let snapshot = QueueCardSnapshot(cards: cards, latestReview: latest)
        XCTAssertTrue(snapshot.matches(cardCount: 3, latestReview: Date(timeIntervalSinceReferenceDate: 820_200_000.5)))
        XCTAssertFalse(snapshot.matches(cardCount: 4, latestReview: latest), "카드가 늘었다")
        XCTAssertFalse(snapshot.matches(cardCount: 3, latestReview: latest.addingTimeInterval(1)), "그 뒤에 복습했다")
        XCTAssertFalse(snapshot.matches(cardCount: 3, latestReview: latest.addingTimeInterval(-60)), "되돌렸다")
        XCTAssertFalse(snapshot.matches(cardCount: 3, latestReview: nil))
        XCTAssertTrue(QueueCardSnapshot(cards: cards, latestReview: nil).matches(cardCount: 3, latestReview: nil))
    }
}
