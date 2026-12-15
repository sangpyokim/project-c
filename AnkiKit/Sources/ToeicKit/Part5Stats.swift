import Foundation

/// 기록 집계에 쓰는 답 하나
public struct Part5AttemptInfo: Sendable, Equatable {
    public var questionId: String
    public var type: Part5Type
    public var correct: Bool
    public var seconds: Double
    public var answeredAt: Date
    public var skill: Part5Skill?

    public init(questionId: String, type: Part5Type, correct: Bool, seconds: Double, answeredAt: Date, skill: Part5Skill? = nil) {
        self.questionId = questionId
        self.type = type
        self.skill = skill
        self.correct = correct
        self.seconds = seconds
        self.answeredAt = answeredAt
    }
}

/// 문제 하나의 풀이 요약. 기록(답)이 아무리 쌓여도 문제마다 한 줄이라
/// 이것만 읽으면 정답률·약점·또 틀린 문제를 바로 계산할 수 있다.
public struct Part5QuestionSummary: Sendable, Equatable {
    public var questionId: String
    public var type: Part5Type
    public var skill: Part5Skill?
    public var firstAt: Date
    public var firstCorrect: Bool
    public var firstSeconds: Double
    public var lastAt: Date
    public var lastCorrect: Bool
    public var lastWrongAt: Date?
    public var attempts: Int
    public var wrongCount: Int

    public init(questionId: String, type: Part5Type, skill: Part5Skill?, firstAt: Date, firstCorrect: Bool, firstSeconds: Double,
                lastAt: Date, lastCorrect: Bool, lastWrongAt: Date?, attempts: Int, wrongCount: Int) {
        self.questionId = questionId
        self.type = type
        self.skill = skill
        self.firstAt = firstAt
        self.firstCorrect = firstCorrect
        self.firstSeconds = firstSeconds
        self.lastAt = lastAt
        self.lastCorrect = lastCorrect
        self.lastWrongAt = lastWrongAt
        self.attempts = attempts
        self.wrongCount = wrongCount
    }

    /// 처음 푼 답으로 만든다.
    public init(first attempt: Part5AttemptInfo) {
        self.init(questionId: attempt.questionId, type: attempt.type, skill: attempt.skill,
                  firstAt: attempt.answeredAt, firstCorrect: attempt.correct, firstSeconds: attempt.seconds,
                  lastAt: attempt.answeredAt, lastCorrect: attempt.correct,
                  lastWrongAt: attempt.correct ? nil : attempt.answeredAt, attempts: 1, wrongCount: attempt.correct ? 0 : 1)
    }

    /// 답 하나를 더한다 (시간 순서가 뒤섞여 들어와도 처음·마지막을 맞게 고른다).
    public mutating func add(_ attempt: Part5AttemptInfo) {
        attempts += 1
        if !attempt.correct {
            wrongCount += 1
            lastWrongAt = max(lastWrongAt ?? .distantPast, attempt.answeredAt)
        }
        if attempt.answeredAt < firstAt {
            firstAt = attempt.answeredAt
            firstCorrect = attempt.correct
            firstSeconds = attempt.seconds
        }
        if attempt.answeredAt >= lastAt {
            lastAt = attempt.answeredAt
            lastCorrect = attempt.correct
        }
    }

    /// 답 기록 전체를 문제별 요약으로 묶는다.
    public static func summarize(_ attempts: [Part5AttemptInfo]) -> [String: Part5QuestionSummary] {
        var result: [String: Part5QuestionSummary] = [:]
        for attempt in attempts {
            if result[attempt.questionId] == nil {
                result[attempt.questionId] = Part5QuestionSummary(first: attempt)
            } else {
                result[attempt.questionId]!.add(attempt)
            }
        }
        return result
    }
}

/// 정답률과 평균 시간
public struct Part5Tally: Sendable, Equatable {
    public var count = 0
    public var correct = 0
    public var totalSeconds = 0.0

    public init() {}

    /// 화면을 켜 두고 자리를 비운 시간이 평균을 망치지 않게 한 문제는 최대 2분으로 센다.
    public static let maxSecondsPerQuestion = 120.0

    public mutating func add(correct isCorrect: Bool, seconds: Double) {
        count += 1
        if isCorrect { correct += 1 }
        totalSeconds += min(max(seconds, 0), Self.maxSecondsPerQuestion)
    }

    public var accuracy: Double? { count > 0 ? Double(correct) / Double(count) : nil }
    public var averageSeconds: Double? { count > 0 ? totalSeconds / Double(count) : nil }
}

public struct Part5Stats: Sendable, Equatable {
    /// 문제마다 처음 풀었을 때 기준 (실력을 보려고 다시 푼 기록은 뺀다)
    public var firstTry = Part5Tally()
    public var byType: [Part5Type: Part5Tally] = [:]
    public var bySkill: [Part5Skill: Part5Tally] = [:]
    /// 오늘 푼 모든 답 (다시 푼 것 포함)
    public var today = Part5Tally()
    /// 한 번이라도 푼 문제 수
    public var seenCount = 0

    public init() {}

    /// 문제별 요약과 오늘 숫자로 계산한다 (앱에서 쓰는 길: 기록 전체를 읽지 않는다).
    public static func compute<S: Sequence>(summaries: S, today: Part5Tally) -> Part5Stats where S.Element == Part5QuestionSummary {
        var stats = Part5Stats()
        stats.today = today
        for summary in summaries {
            stats.firstTry.add(correct: summary.firstCorrect, seconds: summary.firstSeconds)
            stats.byType[summary.type, default: Part5Tally()].add(correct: summary.firstCorrect, seconds: summary.firstSeconds)
            if let skill = summary.skill {
                stats.bySkill[skill, default: Part5Tally()].add(correct: summary.firstCorrect, seconds: summary.firstSeconds)
            }
            stats.seenCount += 1
        }
        return stats
    }

    /// 답 기록 전체로 계산한다.
    public static func compute(_ attempts: [Part5AttemptInfo], dayStart: Date) -> Part5Stats {
        var today = Part5Tally()
        for attempt in attempts where attempt.answeredAt >= dayStart {
            today.add(correct: attempt.correct, seconds: attempt.seconds)
        }
        return compute(summaries: Part5QuestionSummary.summarize(attempts).values, today: today)
    }
}

/// 화면에 쓰는 숫자 표기
public enum Part5Format {
    /// 0.834 → "83%"
    public static func percent(_ value: Double?) -> String {
        guard let value else { return "-" }
        return "\(Int((value * 100).rounded()))%"
    }

    /// 14.4 → "14초", 75 → "1분 15초"
    public static func seconds(_ value: Double?) -> String {
        guard let value else { return "-" }
        let total = Int(value.rounded())
        if total < 60 { return "\(total)초" }
        let seconds = total % 60
        return seconds == 0 ? "\(total / 60)분" : "\(total / 60)분 \(seconds)초"
    }
}
