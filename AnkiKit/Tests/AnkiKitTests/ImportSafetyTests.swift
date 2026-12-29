import XCTest
import FSRS
@testable import AnkiKit

/// 재가져오기 실패가 기존 미디어를 망가뜨리지 않는지
final class MediaImportSafetyTests: XCTestCase {
    var cleanup: [URL] = []

    override func tearDownWithError() throws {
        for url in cleanup { try? FileManager.default.removeItem(at: url) }
    }

    private func openPackage(_ options: TestApkg.Options) throws -> ApkgPackage {
        let apkg = try TestApkg.makeLatest(options: options)
        let work = try TestApkg.temporaryDirectory()
        cleanup += [apkg.deletingLastPathComponent(), work]
        return try ApkgReader.open(apkg: apkg, workingDirectory: work)
    }

    /// 이미 앱에 저장돼 있는 정상 미디어 폴더
    private func existingMediaFolder() throws -> URL {
        let dir = try TestApkg.temporaryDirectory()
        cleanup.append(dir)
        try Data("기존 hold".utf8).write(to: dir.appendingPathComponent("hold.mp3"))
        try Data("기존 arrange".utf8).write(to: dir.appendingPathComponent("arrange.mp3"))
        return dir
    }

    private func contents(_ dir: URL) throws -> [String: Data] {
        var result: [String: Data] = [:]
        for name in try FileManager.default.contentsOfDirectory(atPath: dir.path) {
            result[name] = try Data(contentsOf: dir.appendingPathComponent(name))
        }
        return result
    }

    func test_발음_파일이_깨진_덱을_다시_가져와도_기존_파일은_그대로다() throws {
        let media = try existingMediaFolder()
        let before = try contents(media)
        let package = try openPackage(.init(corruptMedia: [0: .truncated]))

        XCTAssertThrowsError(try package.extractMedia(to: media)) { error in
            guard case .corruptMedia(let name, _) = error as? ApkgError else { return XCTFail("\(error)") }
            XCTAssertEqual(name, "hold.mp3")
            XCTAssertTrue(error.localizedDescription.contains("hold.mp3"), error.localizedDescription)
            XCTAssertTrue(error.localizedDescription.contains("기존 파일은 그대로"), error.localizedDescription)
        }
        XCTAssertEqual(try contents(media), before, "기존 파일이 바뀌거나 임시 파일이 남으면 안 된다")
    }

    func test_뒤쪽_미디어가_깨져도_앞쪽_기존_파일을_먼저_바꾸지_않는다() throws {
        let media = try existingMediaFolder()
        let before = try contents(media)
        let package = try openPackage(.init(corruptMedia: [2: .truncated]))

        XCTAssertThrowsError(try package.extractMedia(to: media))
        XCTAssertEqual(try contents(media), before)
    }

    func test_압축은_멀쩡하지만_내용이_다른_발음_파일은_SHA1_검증에서_거른다() throws {
        let media = try existingMediaFolder()
        let before = try contents(media)
        let package = try openPackage(.init(corruptMedia: [1: .wrongContent]))

        XCTAssertThrowsError(try package.extractMedia(to: media)) { error in
            guard case .corruptMedia(let name, _) = error as? ApkgError else { return XCTFail("\(error)") }
            XCTAssertEqual(name, "arrange.mp3")
        }
        XCTAssertEqual(try contents(media), before)
    }

    func test_검증을_통과하면_기존_파일을_새_파일로_바꾼다() throws {
        let media = try existingMediaFolder()
        let package = try openPackage(.init())
        XCTAssertEqual(package.media.first?.expectedSize, Fixture.media[0].content.count)
        XCTAssertEqual(package.media.first?.sha1, TestApkg.sha1(Fixture.media[0].content))

        XCTAssertEqual(try package.extractMedia(to: media), 3)
        let after = try contents(media)
        XCTAssertEqual(Set(after.keys), Set(Fixture.media.map(\.name)), "임시 파일이 남으면 안 된다")
        for item in Fixture.media {
            XCTAssertEqual(after[item.name], item.content)
        }
    }

    func test_zstd_파일_풀기에_실패해도_대상_파일은_그대로다() throws {
        let dir = try TestApkg.temporaryDirectory()
        cleanup.append(dir)
        let source = dir.appendingPathComponent("broken.zst")
        let target = dir.appendingPathComponent("target.mp3")
        let compressed = try Zstd.compress(Data(repeating: 9, count: 50_000), includeContentSize: false)
        try compressed.prefix(compressed.count / 2).write(to: source)
        try Data("정상".utf8).write(to: target)

        XCTAssertThrowsError(try Zstd.decompressFile(at: source, to: target))
        XCTAssertEqual(try Data(contentsOf: target), Data("정상".utf8))
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: dir.path)), ["broken.zst", "target.mp3"])
    }
}

/// 정답을 연 시각이 아니라 답한 시각으로 일정을 잡는지
final class AnswerTimingTests: XCTestCase {
    let fsrs = SchedulerFactory.makeFSRS(enableFuzz: false)
    let revealedAt = Date(timeIntervalSince1970: 1_800_000_000)

    func test_정답을_오래_보고_다시를_누르면_누른_시각부터_1분_뒤로_잡는다() throws {
        let card = Card(due: revealedAt)
        let preview = try ReviewScheduling.previewIntervals(card: card, at: revealedAt, fsrs: fsrs)
        XCTAssertEqual(preview[.again] ?? 0, 60, accuracy: 1)

        let answeredAt = revealedAt.addingTimeInterval(65)
        let result = try ReviewScheduling.answer(card: card, rating: .again, answeredAt: answeredAt, fsrs: fsrs)
        XCTAssertEqual(result.card.due, answeredAt.addingTimeInterval(60))
        XCTAssertEqual(result.card.lastReview, answeredAt)
        XCTAssertEqual(result.log.review, answeredAt)
    }

    func test_다시를_누른_카드는_새_카드가_남아_있으면_바로_다시_나오지_않는다() throws {
        let answeredAt = revealedAt.addingTimeInterval(65)
        let result = try ReviewScheduling.answer(card: Card(due: revealedAt), rating: .again, answeredAt: answeredAt, fsrs: fsrs)
        let hierarchy = DeckHierarchy(decks: [QueueDeck(id: 1, name: "D", newCardsPerDay: 20, reviewsPerDay: 200)])
        let cards = [
            QueueCard(id: 1, deckId: 1, state: result.card.state, due: result.card.due),
            QueueCard(id: 2, deckId: 1, state: .new, due: revealedAt, newPosition: 1),
        ]
        let queue = StudyQueueBuilder.build(
            root: 1, hierarchy: hierarchy, cards: cards, doneToday: [],
            now: answeredAt.addingTimeInterval(1), dayEnd: answeredAt.addingTimeInterval(3600)
        )
        XCTAssertEqual(queue.nextCardId, 2, "새 카드가 먼저 나와야 한다")
        XCTAssertEqual(queue.laterLearningDue, result.card.due)
    }
}
