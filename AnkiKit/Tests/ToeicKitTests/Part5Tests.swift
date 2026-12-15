import XCTest
import FSRS
@testable import ToeicKit

final class Part5Tests: XCTestCase {
    private func question(_ id: String, _ type: Part5Type = .pos, answer: Int = 1) -> Part5Question {
        Part5Question(
            id: id, type: type,
            sentence: "The policy will be ------- introduced next month.",
            choices: ["gradual", "gradually", "graduality", "gradualness"],
            answer: answer, ko: "해석", explanation: "해설", notes: ["형", "부", "명", "명"]
        )
    }

    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: 문제집

    func testDecodeKeepsOrderAndOptionalNoteId() throws {
        let json = """
        [{"id":"g01-002","type":"vocab","sentence":"Please ------- the form.","choices":["a","b","c","d"],"answer":2,
          "ko":"해석","explanation":"해설","notes":["가","나","다","라"],"noteId":1767185727824},
         {"id":"g01-001","type":"pos","sentence":"It is ------- good.","choices":["a","b","c","d"],"answer":0,
          "ko":"해석","explanation":"해설","notes":["가","나","다","라"]}]
        """
        let bank = try Part5Bank.decode(Data(json.utf8))
        XCTAssertEqual(bank.questions.map(\.id), ["g01-002", "g01-001"])
        XCTAssertEqual(bank.question("g01-002")?.noteId, 1767185727824)
        XCTAssertNil(bank.question("g01-001")?.noteId)
        XCTAssertEqual(bank.question("g01-002")?.answerText, "c")
        XCTAssertEqual(bank.countsByType, [.vocab: 1, .pos: 1])
    }

    func testDecodeDropsMalformedQuestions() throws {
        let json = """
        [{"id":"x1","type":"pos","sentence":"No blank here.","choices":["a","b","c","d"],"answer":0,
          "ko":"해석","explanation":"해설","notes":["가","나","다","라"]},
         {"id":"x2","type":"pos","sentence":"It is ------- good.","choices":["a","b","c"],"answer":0,
          "ko":"해석","explanation":"해설","notes":["가","나","다"]},
         {"id":"x3","type":"pos","sentence":"It is ------- good.","choices":["a","b","c","d"],"answer":4,
          "ko":"해석","explanation":"해설","notes":["가","나","다","라"]},
         {"id":"ok","type":"pos","sentence":"It is ------- good.","choices":["a","b","c","d"],"answer":3,
          "ko":"해석","explanation":"해설","notes":["가","나","다","라"]}]
        """
        XCTAssertEqual(try Part5Bank.decode(Data(json.utf8)).questions.map(\.id), ["ok"])
    }

    func testBlankParts() {
        let parts = question("q").parts
        XCTAssertEqual(parts.before, "The policy will be ")
        XCTAssertEqual(parts.after, " introduced next month.")
    }

    // MARK: 문제 고르기

    func testPracticeGivesUnseenInOrderThenOldestSeen() {
        let bank = Part5Bank(questions: [question("a"), question("b", .vocab), question("c")])
        XCTAssertEqual(Part5Picker.nextPractice(in: bank, lastSeen: [:])?.id, "a")
        XCTAssertEqual(Part5Picker.nextPractice(in: bank, lastSeen: ["a": t0])?.id, "b")
        XCTAssertEqual(Part5Picker.nextPractice(in: bank, types: [.pos], lastSeen: ["a": t0])?.id, "c")
        let allSeen = ["a": t0.addingTimeInterval(30), "b": t0, "c": t0.addingTimeInterval(10)]
        XCTAssertEqual(Part5Picker.nextPractice(in: bank, lastSeen: allSeen)?.id, "b")
        XCTAssertEqual(Part5Picker.nextPractice(in: bank, lastSeen: allSeen, skipping: ["b"])?.id, "c")
        XCTAssertNil(Part5Picker.nextPractice(in: bank, types: [.relative], lastSeen: [:]))
    }

    func testTestSetFollowsQuotaAndPrefersUnseen() {
        var questions: [Part5Question] = []
        for type in Part5Type.allCases {
            for n in 0..<15 { questions.append(question("\(type.rawValue)-\(n)", type)) }
        }
        let bank = Part5Bank(questions: questions)
        let seen = ["vocab-0": t0, "vocab-1": t0]
        var generator = SeededGenerator(seed: 7)
        let set = Part5Picker.testSet(from: bank, lastSeen: seen, using: &generator)
        XCTAssertEqual(set.count, 30)
        XCTAssertEqual(Set(set.map(\.id)).count, 30)
        for (type, count) in Part5Picker.testQuota {
            XCTAssertEqual(set.filter { $0.type == type }.count, count, "\(type)")
        }
        XCTAssertFalse(set.contains { $0.id == "vocab-0" || $0.id == "vocab-1" })
    }

    func testTestSetFillsFromSeenAndOtherTypesWhenShort() {
        // 어휘 2개(둘 다 푼 적 있음)와 품사 40개뿐인 문제집
        var questions = [question("v-old", .vocab), question("v-new", .vocab)]
        for n in 0..<40 { questions.append(question("p-\(n)", .pos)) }
        let bank = Part5Bank(questions: questions)
        var generator = SeededGenerator(seed: 1)
        let set = Part5Picker.testSet(
            from: bank, lastSeen: ["v-old": t0, "v-new": t0.addingTimeInterval(60)], using: &generator)
        XCTAssertEqual(set.count, 30)
        XCTAssertEqual(Set(set.map(\.id)).count, 30)
        XCTAssertTrue(set.contains { $0.id == "v-old" })
        XCTAssertTrue(set.contains { $0.id == "v-new" })
    }

    // MARK: 오답 복습

    func testWrongAnswerCreatesReviewDueAboutADayLater() throws {
        let fsrs = Part5Scheduler.makeFSRS(enableFuzz: false)
        XCTAssertNil(Part5Scheduler.update(card: nil, correct: true, now: t0, fsrs: fsrs))
        let card = try XCTUnwrap(Part5Scheduler.update(card: nil, correct: false, now: t0, fsrs: fsrs))
        let days = card.due.timeIntervalSince(t0) / 86400
        XCTAssertGreaterThanOrEqual(days, 1)
        XCTAssertLessThanOrEqual(days, 2)
        XCTAssertEqual(card.reps, 1)
    }

    func testReviewIntervalsGrowWhenRightAndShrinkWhenWrong() throws {
        let fsrs = Part5Scheduler.makeFSRS(enableFuzz: false)
        var card = try XCTUnwrap(Part5Scheduler.update(card: nil, correct: false, now: t0, fsrs: fsrs))
        var now = card.due
        card = try XCTUnwrap(Part5Scheduler.update(card: card, correct: true, now: now, fsrs: fsrs))
        let firstGap = card.due.timeIntervalSince(now)
        now = card.due
        card = try XCTUnwrap(Part5Scheduler.update(card: card, correct: true, now: now, fsrs: fsrs))
        let secondGap = card.due.timeIntervalSince(now)
        XCTAssertGreaterThan(secondGap, firstGap)
        now = card.due
        card = try XCTUnwrap(Part5Scheduler.update(card: card, correct: false, now: now, fsrs: fsrs))
        XCTAssertLessThan(card.due.timeIntervalSince(now), secondGap)
        XCTAssertEqual(card.lapses, 1)
    }

    // MARK: 기록

    func testStatsUseFirstTryPerQuestionAndCountTodaySeparately() {
        let dayStart = t0.addingTimeInterval(3600)
        let attempts = [
            Part5AttemptInfo(questionId: "a", type: .pos, correct: false, seconds: 20, answeredAt: t0),
            Part5AttemptInfo(questionId: "a", type: .pos, correct: true, seconds: 10, answeredAt: dayStart.addingTimeInterval(5)),
            Part5AttemptInfo(questionId: "b", type: .vocab, correct: true, seconds: 400, answeredAt: dayStart.addingTimeInterval(10)),
        ]
        let stats = Part5Stats.compute(attempts, dayStart: dayStart)
        XCTAssertEqual(stats.seenCount, 2)
        XCTAssertEqual(stats.firstTry.count, 2)
        XCTAssertEqual(stats.firstTry.correct, 1)
        XCTAssertEqual(stats.byType[.pos]?.accuracy, 0)
        XCTAssertEqual(stats.byType[.vocab]?.averageSeconds, 120, "한 문제는 최대 2분으로 센다")
        XCTAssertEqual(stats.today.count, 2)
        XCTAssertEqual(stats.today.correct, 2)
    }

    func testFormat() {
        XCTAssertEqual(Part5Format.percent(0.834), "83%")
        XCTAssertEqual(Part5Format.percent(nil), "-")
        XCTAssertEqual(Part5Format.seconds(14.4), "14초")
        XCTAssertEqual(Part5Format.seconds(75), "1분 15초")
        XCTAssertEqual(Part5Format.seconds(600), "10분")
    }
}

/// 테스트용 고정 난수
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
