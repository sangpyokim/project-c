import Foundation
import SwiftData
import FSRS
import ToeicKit

// Part 5 기록은 단어장 저장소(default.store)와 다른 파일(part5.store)에 둔다.
// 단어장 학습 기록이 Part 5 기능 때문에 바뀌거나 이전(migration)될 일이 없게 하려는 것.

/// 답 하나
@Model
final class Part5Attempt {
    var questionId: String
    var typeRaw: String
    var answeredAt: Date
    /// 고른 보기 0~3, 실전에서 안 푼 문제는 -1
    var chosen: Int
    var correct: Bool
    var seconds: Double
    /// practice / test / review
    var modeRaw: String

    init(questionId: String, type: Part5Type, answeredAt: Date, chosen: Int, correct: Bool, seconds: Double, mode: Part5Mode) {
        self.questionId = questionId
        self.typeRaw = type.rawValue
        self.answeredAt = answeredAt
        self.chosen = chosen
        self.correct = correct
        self.seconds = seconds
        self.modeRaw = mode.rawValue
    }
}

/// 틀린 문제의 다시 풀기 일정 (FSRS)
@Model
final class Part5ReviewCard {
    @Attribute(.unique) var questionId: String
    var due: Date
    var stability: Double
    var difficulty: Double
    var elapsedDays: Double
    var scheduledDays: Double
    var learningSteps: Int
    var reps: Int
    var lapses: Int
    var stateRaw: Int
    var lastReview: Date?

    init(questionId: String, card: Card) {
        self.questionId = questionId
        due = card.due
        stability = card.stability
        difficulty = card.difficulty
        elapsedDays = card.elapsedDays
        scheduledDays = card.scheduledDays
        learningSteps = card.learningSteps
        reps = card.reps
        lapses = card.lapses
        stateRaw = card.state.rawValue
        lastReview = card.lastReview
    }

    var card: Card {
        Card(due: due, stability: stability, difficulty: difficulty, elapsedDays: elapsedDays,
             scheduledDays: scheduledDays, learningSteps: learningSteps, reps: reps, lapses: lapses,
             state: CardState(rawValue: stateRaw) ?? .review, lastReview: lastReview)
    }

    func apply(_ card: Card) {
        due = card.due
        stability = card.stability
        difficulty = card.difficulty
        elapsedDays = card.elapsedDays
        scheduledDays = card.scheduledDays
        learningSteps = card.learningSteps
        reps = card.reps
        lapses = card.lapses
        stateRaw = card.state.rawValue
        lastReview = card.lastReview
    }
}

/// 실전 한 회
@Model
final class Part5TestRecord {
    var takenAt: Date
    var questionIds: [String]
    /// 문제마다 고른 보기, 안 푼 문제는 -1
    var chosen: [Int]
    var correct: Int
    var seconds: Double

    init(takenAt: Date, questionIds: [String], chosen: [Int], correct: Int, seconds: Double) {
        self.takenAt = takenAt
        self.questionIds = questionIds
        self.chosen = chosen
        self.correct = correct
        self.seconds = seconds
    }
}

enum Part5Mode: String, Hashable {
    case practice, test, review
}

enum Part5Schema {
    static let models: [any PersistentModel.Type] = [Part5Attempt.self, Part5ReviewCard.self, Part5TestRecord.self]

    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(models)
        let configuration: ModelConfiguration
        if inMemory {
            configuration = ModelConfiguration("part5", schema: schema, isStoredInMemoryOnly: true)
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            configuration = ModelConfiguration("part5", schema: schema, url: support.appendingPathComponent("part5.store"))
        }
        return try ModelContainer(for: schema, configurations: configuration)
    }
}
