import Foundation
import SwiftData
import ToeicKit

// Part 6·7 기록은 단어장(default.store)·Part 5(part5.store)와 다른 파일(reading.store)에 둔다.
// 지문 풀이 기능 때문에 다른 기록이 바뀌거나 이전(migration)될 일이 없게 하려는 것.

/// 답 하나
@Model
final class ReadingAttempt {
    var questionId: String
    var setId: String
    var partRaw: Int
    var answeredAt: Date
    /// 고른 보기 0~3, 안 푼 문제는 -1
    var chosen: Int
    var correct: Bool
    /// 세트를 푼 시간을 문제 수로 나눈 값
    var seconds: Double
    /// practice / test
    var modeRaw: String
    /// 틀린 문제에서 근거 문장 찾기: -1 안 해 봄, 0 못 찾음, 1 찾음
    var evidenceRaw: Int

    init(questionId: String, setId: String, part: ReadingPart, answeredAt: Date, chosen: Int, correct: Bool,
         seconds: Double, mode: ReadingMode, evidence: ReadingEvidenceResult?) {
        self.questionId = questionId
        self.setId = setId
        self.partRaw = part.rawValue
        self.answeredAt = answeredAt
        self.chosen = chosen
        self.correct = correct
        self.seconds = seconds
        self.modeRaw = mode.rawValue
        self.evidenceRaw = evidence?.rawValue ?? -1
    }
}

/// 문제 하나의 풀이 요약 (문제마다 한 줄). 지문 탭을 열 때는 답 기록 전체가 아니라 이것만 읽는다.
@Model
final class ReadingQuestionState {
    @Attribute(.unique) var questionId: String
    var setId: String
    var firstAt: Date
    var firstCorrect: Bool
    var firstSeconds: Double
    var firstEvidenceRaw: Int
    var lastAt: Date
    var lastCorrect: Bool
    var lastWrongAt: Date?
    /// 마지막으로 고른 보기 (안 풀었으면 -1). 틀린 문제를 다시 볼 때 보여준다.
    var lastChosen: Int
    var attempts: Int
    var wrongCount: Int

    init(_ summary: ReadingQuestionSummary, setId: String, lastChosen: Int) {
        questionId = summary.questionId
        self.setId = setId
        firstAt = summary.firstAt
        firstCorrect = summary.firstCorrect
        firstSeconds = summary.firstSeconds
        firstEvidenceRaw = summary.firstEvidence?.rawValue ?? -1
        lastAt = summary.lastAt
        lastCorrect = summary.lastCorrect
        lastWrongAt = summary.lastWrongAt
        self.lastChosen = lastChosen
        attempts = summary.attempts
        wrongCount = summary.wrongCount
    }

    var summary: ReadingQuestionSummary {
        ReadingQuestionSummary(
            questionId: questionId, firstAt: firstAt, firstCorrect: firstCorrect, firstSeconds: firstSeconds,
            firstEvidence: ReadingEvidenceResult(rawValue: firstEvidenceRaw),
            lastAt: lastAt, lastCorrect: lastCorrect, lastWrongAt: lastWrongAt, attempts: attempts, wrongCount: wrongCount)
    }

    func apply(_ summary: ReadingQuestionSummary, lastChosen: Int) {
        firstAt = summary.firstAt
        firstCorrect = summary.firstCorrect
        firstSeconds = summary.firstSeconds
        firstEvidenceRaw = summary.firstEvidence?.rawValue ?? -1
        lastAt = summary.lastAt
        lastCorrect = summary.lastCorrect
        lastWrongAt = summary.lastWrongAt
        self.lastChosen = lastChosen
        attempts = summary.attempts
        wrongCount = summary.wrongCount
    }
}

/// 실전 한 회
@Model
final class ReadingTestRecord {
    var takenAt: Date
    var planId: String
    var setIds: [String]
    /// 세트 순서대로 이어 붙인 문제별 답, 안 푼 문제는 -1
    var chosen: [Int]
    var correct: Int
    var total: Int
    var seconds: Double

    init(takenAt: Date, planId: String, setIds: [String], chosen: [Int], correct: Int, total: Int, seconds: Double) {
        self.takenAt = takenAt
        self.planId = planId
        self.setIds = setIds
        self.chosen = chosen
        self.correct = correct
        self.total = total
        self.seconds = seconds
    }
}

enum ReadingMode: String, Hashable {
    case practice, test
}

enum ReadingSchema {
    static let models: [any PersistentModel.Type] = [ReadingAttempt.self, ReadingQuestionState.self, ReadingTestRecord.self]

    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(models)
        let configuration: ModelConfiguration
        if inMemory {
            configuration = ModelConfiguration("reading", schema: schema, isStoredInMemoryOnly: true)
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            configuration = ModelConfiguration("reading", schema: schema, url: support.appendingPathComponent("reading.store"))
        }
        return try ModelContainer(for: schema, configurations: configuration)
    }
}
