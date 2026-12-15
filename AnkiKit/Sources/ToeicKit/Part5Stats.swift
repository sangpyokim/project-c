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

    public static func compute(_ attempts: [Part5AttemptInfo], dayStart: Date) -> Part5Stats {
        var stats = Part5Stats()
        var firstSeen: [String: Part5AttemptInfo] = [:]
        for attempt in attempts {
            if attempt.answeredAt >= dayStart {
                stats.today.add(correct: attempt.correct, seconds: attempt.seconds)
            }
            if let existing = firstSeen[attempt.questionId], existing.answeredAt <= attempt.answeredAt { continue }
            firstSeen[attempt.questionId] = attempt
        }
        for attempt in firstSeen.values {
            stats.firstTry.add(correct: attempt.correct, seconds: attempt.seconds)
            stats.byType[attempt.type, default: Part5Tally()].add(correct: attempt.correct, seconds: attempt.seconds)
            if let skill = attempt.skill {
                stats.bySkill[skill, default: Part5Tally()].add(correct: attempt.correct, seconds: attempt.seconds)
            }
        }
        stats.seenCount = firstSeen.count
        return stats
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
