import Foundation

/// 약한 세부 유형 하나
public struct Part5WeakSpot: Sendable, Equatable, Identifiable {
    public var skill: Part5Skill
    public var tally: Part5Tally
    public var id: Part5Skill { skill }

    public init(skill: Part5Skill, tally: Part5Tally) {
        self.skill = skill
        self.tally = tally
    }
}

/// 약점 분석: 어떤 세부 유형을 자주 틀리는지, 무엇을 또 틀리는지.
public enum Part5Analysis {
    /// 세부 유형마다 이만큼은 풀어야 약점 순위에 넣는다 (몇 문제만 보고 약하다고 하지 않게).
    public static let minimumAttempts = 5
    /// 이 정답률 이상이면 약점으로 보지 않는다.
    public static let strongAccuracy = 0.9
    /// Part 5 목표 풀이 시간: 30문제를 10분에 풀려면 한 문제 20초.
    public static let targetSeconds = 20.0

    /// 약한 세부 유형 (문제마다 처음 풀었을 때 기준).
    /// 적게 푼 유형이 우연히 낮게 나오지 않게 (맞힌 수 + 1) / (푼 수 + 2)로 줄을 세운다.
    public static func weakSpots(
        _ bySkill: [Part5Skill: Part5Tally],
        limit: Int = 3,
        minimumAttempts: Int = minimumAttempts
    ) -> [Part5WeakSpot] {
        let candidates = bySkill
            .filter { $0.value.count >= minimumAttempts && ($0.value.accuracy ?? 1) < strongAccuracy }
            .map { Part5WeakSpot(skill: $0.key, tally: $0.value) }
            .sorted { lhs, rhs in
                let left = smoothed(lhs.tally), right = smoothed(rhs.tally)
                if left != right { return left < right }
                if lhs.tally.count != rhs.tally.count { return lhs.tally.count > rhs.tally.count }
                return lhs.skill.rawValue < rhs.skill.rawValue
            }
        return Array(candidates.prefix(limit))
    }

    static func smoothed(_ tally: Part5Tally) -> Double {
        Double(tally.correct + 1) / Double(tally.count + 2)
    }

    /// 두 번 이상 틀린 문제 ID (마지막으로 틀린 때가 최근인 것부터)
    public static func repeatedMisses(_ attempts: [Part5AttemptInfo], minimumWrong: Int = 2, limit: Int = 20) -> [String] {
        var wrong: [String: (count: Int, last: Date)] = [:]
        for attempt in attempts where !attempt.correct {
            let current = wrong[attempt.questionId]
            wrong[attempt.questionId] = ((current?.count ?? 0) + 1, max(current?.last ?? .distantPast, attempt.answeredAt))
        }
        return wrong
            .filter { $0.value.count >= minimumWrong }
            .sorted { $0.value.last != $1.value.last ? $0.value.last > $1.value.last : $0.key < $1.key }
            .prefix(limit)
            .map(\.key)
    }

    /// 마지막 답이 틀린 문제 ID (아직 못 맞힌 문제, 최근 것부터). type을 주면 그 유형만.
    public static func unresolvedMisses(_ attempts: [Part5AttemptInfo], type: Part5Type? = nil, limit: Int = 30) -> [String] {
        var latest: [String: Part5AttemptInfo] = [:]
        for attempt in attempts {
            if let type, attempt.type != type { continue }
            if let current = latest[attempt.questionId], current.answeredAt > attempt.answeredAt { continue }
            latest[attempt.questionId] = attempt
        }
        return latest.values
            .filter { !$0.correct }
            .sorted { $0.answeredAt != $1.answeredAt ? $0.answeredAt > $1.answeredAt : $0.questionId < $1.questionId }
            .prefix(limit)
            .map(\.questionId)
    }

    /// 처음 푼 답 중 최근 `count`개의 정답률·시간 (요즘 실력)
    public static func recentFirstTries(_ attempts: [Part5AttemptInfo], count: Int = 50) -> Part5Tally {
        var first: [String: Part5AttemptInfo] = [:]
        for attempt in attempts {
            if let current = first[attempt.questionId], current.answeredAt <= attempt.answeredAt { continue }
            first[attempt.questionId] = attempt
        }
        var tally = Part5Tally()
        for attempt in first.values.sorted(by: { $0.answeredAt > $1.answeredAt }).prefix(count) {
            tally.add(correct: attempt.correct, seconds: attempt.seconds)
        }
        return tally
    }
}
