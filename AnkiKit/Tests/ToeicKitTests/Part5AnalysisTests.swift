import XCTest
@testable import ToeicKit

final class Part5AnalysisTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func tally(_ correct: Int, of count: Int, seconds: Double = 10) -> Part5Tally {
        var tally = Part5Tally()
        for index in 0..<count { tally.add(correct: index < correct, seconds: seconds) }
        return tally
    }

    private func attempt(_ id: String, _ correct: Bool, at minutes: Double, type: Part5Type = .pos, skill: Part5Skill? = nil) -> Part5AttemptInfo {
        Part5AttemptInfo(questionId: id, type: type, correct: correct, seconds: 15,
                         answeredAt: t0.addingTimeInterval(minutes * 60), skill: skill)
    }

    // MARK: 세부 유형

    func testEverySkillBelongsToItsType() {
        for type in Part5Type.allCases {
            XCTAssertFalse(Part5Skill.skills(of: type).isEmpty, "\(type)")
        }
        XCTAssertEqual(Part5Skill.conjunctiveAdverb.type, .prepconj)
        XCTAssertEqual(Part5Skill.allCases.count, 29)
    }

    func testQuestionSkillIgnoresUnknownOrMismatchedValues() throws {
        func decode(_ type: String, _ skill: String) throws -> Part5Question {
            let json = """
            [{"id":"q","type":"\(type)","sentence":"It is ------- good.","choices":["a","b","c","d"],"answer":0,
              "ko":"해석","explanation":"해설","notes":["가","나","다","라"],"skill":"\(skill)"}]
            """
            return try XCTUnwrap(Part5Bank.decode(Data(json.utf8)).questions.first)
        }
        XCTAssertEqual(try decode("pos", "pos.adverb").skill, .posAdverb)
        XCTAssertNil(try decode("pos", "pos.unknown").skill, "모르는 값이어도 파일은 읽힌다")
        XCTAssertNil(try decode("pos", "verb.tense").skill, "유형과 맞지 않는 값은 무시")
    }

    func testStatsCountSkillsOnFirstTryOnly() {
        let attempts = [
            attempt("a", false, at: 0, skill: .posAdverb),
            attempt("a", true, at: 10, skill: .posAdverb),
            attempt("b", true, at: 1, skill: .posNoun),
            attempt("c", true, at: 2),
        ]
        let stats = Part5Stats.compute(attempts, dayStart: t0)
        XCTAssertEqual(stats.bySkill[.posAdverb], tally(0, of: 1, seconds: 15))
        XCTAssertEqual(stats.bySkill[.posNoun]?.count, 1)
        XCTAssertEqual(stats.bySkill.count, 2, "세부 유형이 없는 문제는 세지 않는다")
    }

    func testPracticeCanBeLimitedToSkills() {
        func q(_ id: String, _ skill: Part5Skill?) -> Part5Question {
            Part5Question(id: id, type: .pos, sentence: "It is ------- good.", choices: ["a", "b", "c", "d"], answer: 0,
                          ko: "", explanation: "", notes: ["", "", "", ""], skill: skill)
        }
        let bank = Part5Bank(questions: [q("a", .posNoun), q("b", nil), q("c", .posAdverb), q("d", .posAdverb)])
        XCTAssertEqual(Part5Picker.nextPractice(in: bank, skills: [.posAdverb], lastSeen: [:])?.id, "c")
        XCTAssertEqual(Part5Picker.nextPractice(in: bank, skills: [.posAdverb], lastSeen: ["c": t0])?.id, "d")
        XCTAssertNil(Part5Picker.nextPractice(in: bank, skills: [.verbMood], lastSeen: [:]))
    }

    // MARK: 약점

    func testWeakSpotsNeedEnoughAttemptsAndSkipStrongSkills() {
        let spots = Part5Analysis.weakSpots([
            .posAdverb: tally(4, of: 10),       // 40%
            .verbVoice: tally(0, of: 2),        // 너무 적게 풂
            .conjunction: tally(19, of: 20),    // 95% → 약점 아님
            .verbTense: tally(6, of: 10),       // 60%
            .relativeWhose: tally(3, of: 5),    // 60%지만 적게 풂 → (3+1)/(5+2) = 0.571 < (6+1)/(10+2) = 0.583
        ])
        XCTAssertEqual(spots.map(\.skill), [.posAdverb, .relativeWhose, .verbTense])
    }

    func testWeakSpotsLimit() {
        let spots = Part5Analysis.weakSpots([
            .posAdverb: tally(1, of: 10), .posNoun: tally(2, of: 10), .posVerb: tally(3, of: 10), .posAdjective: tally(4, of: 10),
        ], limit: 2)
        XCTAssertEqual(spots.map(\.skill), [.posAdverb, .posNoun])
    }

    func testRepeatedMissesAreQuestionsWrongTwiceOrMore() {
        let attempts = [
            attempt("a", false, at: 0), attempt("a", false, at: 50),
            attempt("b", false, at: 10), attempt("b", true, at: 20), attempt("b", false, at: 60),
            attempt("c", false, at: 30),
        ]
        XCTAssertEqual(Part5Analysis.repeatedMisses(Part5QuestionSummary.summarize(attempts).values), ["b", "a"])
    }

    func testUnresolvedMissesAreQuestionsWhoseLastAnswerWasWrong() {
        let attempts = [
            attempt("a", false, at: 0, type: .vocab), attempt("a", true, at: 5, type: .vocab),
            attempt("b", false, at: 10, type: .vocab),
            attempt("c", true, at: 1, type: .vocab), attempt("c", false, at: 20, type: .vocab),
            attempt("d", false, at: 30, type: .pos),
        ]
        let summaries = Part5QuestionSummary.summarize(attempts).values
        XCTAssertEqual(Part5Analysis.unresolvedMisses(summaries, type: .vocab), ["c", "b"])
        XCTAssertEqual(Part5Analysis.unresolvedMisses(summaries), ["d", "c", "b"])
    }

    func testSummaryKeepsFirstAndLastEvenOutOfOrder() throws {
        let attempts = [
            attempt("a", true, at: 30), attempt("a", false, at: 0), attempt("a", false, at: 10), attempt("a", true, at: 20),
        ]
        let summary = try XCTUnwrap(Part5QuestionSummary.summarize(attempts)["a"])
        XCTAssertEqual(summary.attempts, 4)
        XCTAssertEqual(summary.wrongCount, 2)
        XCTAssertFalse(summary.firstCorrect)
        XCTAssertEqual(summary.firstAt, t0)
        XCTAssertTrue(summary.lastCorrect)
        XCTAssertEqual(summary.lastAt, t0.addingTimeInterval(30 * 60))
        XCTAssertEqual(summary.lastWrongAt, t0.addingTimeInterval(10 * 60))
    }

    func testStatsFromSummariesMatchStatsFromAttempts() {
        let attempts = [
            attempt("a", false, at: 0, skill: .posAdverb), attempt("a", true, at: 100, skill: .posAdverb),
            attempt("b", true, at: 50, type: .vocab, skill: .vocabNoun), attempt("c", false, at: 120, type: .verb),
        ]
        let dayStart = t0.addingTimeInterval(90 * 60)
        var today = Part5Tally()
        today.add(correct: true, seconds: 15)
        today.add(correct: false, seconds: 15)
        XCTAssertEqual(Part5Stats.compute(summaries: Part5QuestionSummary.summarize(attempts).values, today: today),
                       Part5Stats.compute(attempts, dayStart: dayStart))
    }

    func testRecentFirstTriesUseLatestFirstAnswers() {
        var attempts: [Part5AttemptInfo] = []
        for n in 0..<10 { attempts.append(attempt("old\(n)", false, at: Double(n))) }
        for n in 0..<5 { attempts.append(attempt("new\(n)", true, at: Double(100 + n))) }
        attempts.append(attempt("old0", true, at: 200))   // 다시 푼 것은 세지 않는다
        let recent = Part5Analysis.recentFirstTries(Part5QuestionSummary.summarize(attempts).values, count: 6)
        XCTAssertEqual(recent.count, 6)
        XCTAssertEqual(recent.correct, 5)
    }
}
