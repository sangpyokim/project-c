import Foundation

/// 다음에 풀 문제를 고른다.
public enum Part5Picker {
    /// 실전 30문제의 유형 구성 (실제 시험처럼 어휘·품사가 대부분)
    public static let testQuota: [(type: Part5Type, count: Int)] = [
        (.vocab, 11), (.pos, 8), (.verb, 3), (.prepconj, 3), (.verbal, 2),
        (.pronoun, 1), (.relative, 1), (.comparison, 1),
    ]
    public static let testSize = 30

    /// 연습: 안 푼 문제를 문제집 순서대로 낸다. 다 풀었으면 가장 오래전에 푼 문제를 낸다.
    /// - Parameters:
    ///   - types: nil이면 모든 유형
    ///   - skills: nil이 아니면 이 세부 유형만 (약점 집중 연습)
    ///   - lastSeen: 문제 ID → 마지막으로 푼 시각
    ///   - skipping: 이번에 이미 낸 문제
    public static func nextPractice(
        in bank: Part5Bank,
        types: Set<Part5Type>? = nil,
        skills: Set<Part5Skill>? = nil,
        lastSeen: [String: Date],
        skipping: Set<String> = []
    ) -> Part5Question? {
        var oldest: (question: Part5Question, seen: Date)?
        for question in bank.questions {
            if let types, !types.contains(question.type) { continue }
            if let skills, !(question.skill.map(skills.contains) ?? false) { continue }
            if skipping.contains(question.id) { continue }
            guard let seen = lastSeen[question.id] else { return question }
            if oldest == nil || seen < oldest!.seen { oldest = (question, seen) }
        }
        return oldest?.question
    }

    /// 실전: 유형 구성에 맞춰 안 푼 문제부터 30개를 골라 섞는다.
    /// 어떤 유형의 문제가 모자라면 오래전에 푼 문제, 그래도 모자라면 다른 유형으로 채운다.
    public static func testSet<G: RandomNumberGenerator>(
        from bank: Part5Bank,
        lastSeen: [String: Date],
        using generator: inout G
    ) -> [Part5Question] {
        var picked: [Part5Question] = []
        var used = Set<String>()
        func take(_ pool: [Part5Question], _ count: Int) {
            guard count > 0 else { return }
            let unseen = pool.filter { lastSeen[$0.id] == nil && !used.contains($0.id) }
            var chosen = Array(unseen.prefix(count))
            if chosen.count < count {
                let seen = pool
                    .filter { lastSeen[$0.id] != nil && !used.contains($0.id) }
                    .sorted { lastSeen[$0.id]! < lastSeen[$1.id]! }
                chosen += seen.prefix(count - chosen.count)
            }
            for question in chosen { used.insert(question.id) }
            picked += chosen
        }
        for (type, count) in testQuota {
            take(bank.questions.filter { $0.type == type }, count)
        }
        take(bank.questions, testSize - picked.count)
        picked.shuffle(using: &generator)
        return picked
    }

    public static func testSet(from bank: Part5Bank, lastSeen: [String: Date]) -> [Part5Question] {
        var generator = SystemRandomNumberGenerator()
        return testSet(from: bank, lastSeen: lastSeen, using: &generator)
    }
}
