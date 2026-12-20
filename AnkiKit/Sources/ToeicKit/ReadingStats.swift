import Foundation

/// 틀린 문제에서 근거 문장을 찾아 본 결과
public enum ReadingEvidenceResult: Int, Sendable, Hashable {
    /// 근거가 아닌 곳을 눌렀다 → 지문에서 답이 있는 곳을 못 찾은 것
    case missed = 0
    /// 근거 문장을 찾았다 → 찾고도 해석이나 바꿔 쓴 표현에서 틀린 것
    case found = 1
}

/// 기록 집계에 쓰는 답 하나
public struct ReadingAttemptInfo: Sendable, Equatable {
    public var questionId: String
    public var correct: Bool
    /// 세트를 푼 시간을 문제 수로 나눈 값
    public var seconds: Double
    public var answeredAt: Date
    public var evidence: ReadingEvidenceResult?

    public init(questionId: String, correct: Bool, seconds: Double, answeredAt: Date, evidence: ReadingEvidenceResult? = nil) {
        self.questionId = questionId
        self.correct = correct
        self.seconds = seconds
        self.answeredAt = answeredAt
        self.evidence = evidence
    }
}

/// 문제 하나의 풀이 요약 (문제마다 한 줄). 유형·지문 종류는 문제 파일 쪽 값을 쓴다.
public struct ReadingQuestionSummary: Sendable, Equatable {
    public var questionId: String
    public var firstAt: Date
    public var firstCorrect: Bool
    public var firstSeconds: Double
    /// 처음 틀렸을 때 근거 문장을 찾았는지 (찾아 보지 않았으면 nil)
    public var firstEvidence: ReadingEvidenceResult?
    public var lastAt: Date
    public var lastCorrect: Bool
    public var lastWrongAt: Date?
    public var attempts: Int
    public var wrongCount: Int

    public init(questionId: String, firstAt: Date, firstCorrect: Bool, firstSeconds: Double, firstEvidence: ReadingEvidenceResult?,
                lastAt: Date, lastCorrect: Bool, lastWrongAt: Date?, attempts: Int, wrongCount: Int) {
        self.questionId = questionId
        self.firstAt = firstAt
        self.firstCorrect = firstCorrect
        self.firstSeconds = firstSeconds
        self.firstEvidence = firstEvidence
        self.lastAt = lastAt
        self.lastCorrect = lastCorrect
        self.lastWrongAt = lastWrongAt
        self.attempts = attempts
        self.wrongCount = wrongCount
    }

    public init(first attempt: ReadingAttemptInfo) {
        self.init(questionId: attempt.questionId, firstAt: attempt.answeredAt, firstCorrect: attempt.correct,
                  firstSeconds: attempt.seconds, firstEvidence: attempt.evidence,
                  lastAt: attempt.answeredAt, lastCorrect: attempt.correct,
                  lastWrongAt: attempt.correct ? nil : attempt.answeredAt, attempts: 1, wrongCount: attempt.correct ? 0 : 1)
    }

    public mutating func add(_ attempt: ReadingAttemptInfo) {
        attempts += 1
        if !attempt.correct {
            wrongCount += 1
            lastWrongAt = max(lastWrongAt ?? .distantPast, attempt.answeredAt)
        }
        if attempt.answeredAt < firstAt {
            firstAt = attempt.answeredAt
            firstCorrect = attempt.correct
            firstSeconds = attempt.seconds
            firstEvidence = attempt.evidence
        }
        if attempt.answeredAt >= lastAt {
            lastAt = attempt.answeredAt
            lastCorrect = attempt.correct
        }
    }
}

/// 한 파트의 정답률·시간 집계 (문제마다 처음 풀었을 때 기준)
public struct ReadingStats: Sendable, Equatable {
    public var firstTry = Part5Tally()
    public var bySkill: [ReadingSkill: Part5Tally] = [:]
    public var byKind: [PassageKind: Part5Tally] = [:]
    public var byLayout: [ReadingLayout: Part5Tally] = [:]
    /// 한 번이라도 푼 문제 수와 세트 수
    public var seenQuestions = 0
    public var seenSets = 0
    /// 처음 틀린 문제 중 근거 문장을 찾은 수 / 못 찾은 수
    public var evidenceFound = 0
    public var evidenceMissed = 0

    public init() {}

    public static func compute<S: Sequence>(summaries: S, bank: ReadingBank, part: ReadingPart) -> ReadingStats
    where S.Element == ReadingQuestionSummary {
        var stats = ReadingStats()
        var sets = Set<String>()
        for summary in summaries {
            guard let (set, question) = bank.question(summary.questionId), set.part == part else { continue }
            let correct = summary.firstCorrect, seconds = summary.firstSeconds
            stats.firstTry.add(correct: correct, seconds: seconds)
            if let skill = question.skill {
                stats.bySkill[skill, default: Part5Tally()].add(correct: correct, seconds: seconds)
            }
            if let kind = set.kind(of: question) {
                stats.byKind[kind, default: Part5Tally()].add(correct: correct, seconds: seconds)
            }
            stats.byLayout[set.layout, default: Part5Tally()].add(correct: correct, seconds: seconds)
            stats.seenQuestions += 1
            sets.insert(set.id)
            switch summary.firstEvidence {
            case .found: stats.evidenceFound += 1
            case .missed: stats.evidenceMissed += 1
            case nil: break
            }
        }
        stats.seenSets = sets.count
        return stats
    }
}

/// 약한 유형 하나
public struct ReadingWeakSpot: Sendable, Equatable, Identifiable {
    public var skill: ReadingSkill
    public var tally: Part5Tally
    public var id: ReadingSkill { skill }

    public init(skill: ReadingSkill, tally: Part5Tally) {
        self.skill = skill
        self.tally = tally
    }
}

public enum ReadingAnalysis {
    /// 유형마다 이만큼은 풀어야 약점 순위에 넣는다. 지문 문제는 유형별 문제 수가 적어서 Part 5(5문제)보다 낮게 잡는다.
    public static let minimumAttempts = 4
    public static let strongAccuracy = 0.9

    /// 약한 유형 (처음 풀었을 때 기준). 적게 푼 유형이 우연히 낮게 나오지 않게 (맞힌 수 + 1) / (푼 수 + 2)로 줄을 세운다.
    public static func weakSpots(_ bySkill: [ReadingSkill: Part5Tally], limit: Int = 3,
                                 minimumAttempts: Int = minimumAttempts) -> [ReadingWeakSpot] {
        let candidates = bySkill
            .filter { $0.value.count >= minimumAttempts && ($0.value.accuracy ?? 1) < strongAccuracy }
            .map { ReadingWeakSpot(skill: $0.key, tally: $0.value) }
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

    /// 마지막 답이 틀린 문제 ID (최근 것부터)
    public static func unresolvedMisses<S: Sequence>(_ summaries: S, limit: Int = 50) -> [String]
    where S.Element == ReadingQuestionSummary {
        summaries
            .filter { !$0.lastCorrect }
            .sorted { ($0.lastAt, $1.questionId) > ($1.lastAt, $0.questionId) }
            .prefix(limit)
            .map(\.questionId)
    }
}
