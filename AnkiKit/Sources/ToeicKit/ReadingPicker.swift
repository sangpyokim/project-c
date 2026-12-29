import Foundation

/// 연습할 지문을 고르는 조건
public struct ReadingFilter: Sendable, Hashable {
    /// nil이 아니면 이 유형의 문제가 든 세트만 (약점 집중 연습)
    public var skills: Set<ReadingSkill>?
    public var layout: ReadingLayout?
    public var kind: PassageKind?
    public var advancedOnly: Bool

    public init(skills: Set<ReadingSkill>? = nil, layout: ReadingLayout? = nil, kind: PassageKind? = nil, advancedOnly: Bool = false) {
        self.skills = skills
        self.layout = layout
        self.kind = kind
        self.advancedOnly = advancedOnly
    }

    public static let all = ReadingFilter()

    func matches(_ set: ReadingSet) -> Bool {
        if advancedOnly && !set.isAdvanced { return false }
        if let layout, set.layout != layout { return false }
        if let kind, !set.passages.contains(where: { $0.kind == kind }) { return false }
        if let skills, skillCount(in: set, skills) == 0 { return false }
        return true
    }

    func skillCount(in set: ReadingSet, _ skills: Set<ReadingSkill>) -> Int {
        set.questions.reduce(0) { $0 + (($1.skill.map(skills.contains) ?? false) ? 1 : 0) }
    }
}

/// 실전 한 회의 구성
public struct ReadingTestPlan: Sendable, Hashable, Identifiable {
    public var id: String
    public var part: ReadingPart
    public var title: String
    public var detail: String
    /// 단일 지문 세트마다 원하는 문제 수 (Part 6은 지문마다 4)
    public var singleQuestionCounts: [Int]
    public var doubles: Int
    public var triples: Int
    public var timeLimit: TimeInterval

    public var setCount: Int { singleQuestionCounts.count + doubles + triples }
    /// 문제집이 넉넉할 때의 문제 수 (이중·삼중 지문은 세트마다 5문제)
    public var questionCount: Int { singleQuestionCounts.reduce(0, +) + (doubles + triples) * 5 }

    /// Part 6 실전: 지문 4개 16문제, 8분
    public static let part6 = ReadingTestPlan(
        id: "p6", part: .part6, title: "실전 16문제", detail: "지문 4개를 8분 안에 풀고 한 번에 채점",
        singleQuestionCounts: [4, 4, 4, 4], doubles: 0, triples: 0, timeLimit: 8 * 60)
    /// Part 7 미니 실전: 단일 5 + 이중 1 + 삼중 1 = 24문제, 25분
    public static let part7Mini = ReadingTestPlan(
        id: "p7mini", part: .part7, title: "미니 실전 24문제", detail: "단일 5 · 이중 1 · 삼중 1세트를 25분 안에",
        singleQuestionCounts: [2, 2, 3, 3, 4], doubles: 1, triples: 1, timeLimit: 25 * 60)
    /// Part 7 실전: 단일 10 + 이중 2 + 삼중 3 = 54문제, 55분
    public static let part7Full = ReadingTestPlan(
        id: "p7full", part: .part7, title: "실전 54문제", detail: "실제 시험과 같은 15세트를 55분 안에",
        singleQuestionCounts: [2, 2, 2, 2, 3, 3, 3, 4, 4, 4], doubles: 2, triples: 3, timeLimit: 55 * 60)

    public static func plans(for part: ReadingPart) -> [ReadingTestPlan] {
        part == .part6 ? [.part6] : [.part7Mini, .part7Full]
    }

    public static func plan(id: String) -> ReadingTestPlan? {
        [part6, part7Mini, part7Full].first { $0.id == id }
    }
}

/// 다음에 풀 지문 세트를 고른다.
public enum ReadingPicker {
    /// 연습: 안 푼 세트를 문제집 순서대로 낸다. 다 풀었으면 가장 오래전에 푼 세트를 낸다.
    /// 유형을 골랐으면 안 푼 세트 중 그 유형 문제가 많은 세트부터 낸다.
    /// - Parameters:
    ///   - lastSeen: 세트 ID → 마지막으로 푼 시각
    ///   - skipping: 이번에 이미 낸 세트
    public static func nextPractice(
        in bank: ReadingBank,
        part: ReadingPart,
        filter: ReadingFilter = .all,
        lastSeen: [String: Date],
        skipping: Set<String> = []
    ) -> ReadingSet? {
        var bestUnseen: (set: ReadingSet, score: Int)?
        var oldest: (set: ReadingSet, seen: Date)?
        for set in bank.sets where set.partID == part.rawValue {
            if skipping.contains(set.id) || !filter.matches(set) { continue }
            if let seen = lastSeen[set.id] {
                if oldest == nil || seen < oldest!.seen { oldest = (set, seen) }
            } else {
                guard let skills = filter.skills else { return set }
                let score = filter.skillCount(in: set, skills)
                if bestUnseen == nil || score > bestUnseen!.score { bestUnseen = (set, score) }
            }
        }
        return bestUnseen?.set ?? oldest?.set
    }

    /// 실전: 구성에 맞춰 안 푼 세트부터 고른다. 실제 시험처럼 단일 지문(문제 수가 적은 것부터), 이중, 삼중 순서로 낸다.
    /// 같은 크기의 세트 중 미풀이, 오래전에 푼 순으로 고른다. 그 크기가 부족할 때만 다른 크기로 대체한다.
    public static func testSets(from bank: ReadingBank, plan: ReadingTestPlan, lastSeen: [String: Date]) -> [ReadingSet] {
        let pool = bank.sets(of: plan.part)
        var used = Set<String>()

        func take(from candidates: [ReadingSet], preferring wanted: (ReadingSet) -> Bool) -> ReadingSet? {
            let free = candidates.filter { !used.contains($0.id) }
            let unseen = free.filter { lastSeen[$0.id] == nil }
            let seen = free.filter { lastSeen[$0.id] != nil }.sorted { lastSeen[$0.id]! < lastSeen[$1.id]! }
            let choice = unseen.first(where: wanted) ?? seen.first(where: wanted) ?? unseen.first ?? seen.first
            if let choice { used.insert(choice.id) }
            return choice
        }

        var result: [ReadingSet] = []
        let singles = pool.filter { $0.layout == .single }
        var pickedSingles: [ReadingSet] = []
        for count in plan.singleQuestionCounts {
            if let set = take(from: singles, preferring: { $0.questions.count == count }) { pickedSingles.append(set) }
        }
        // 안정 정렬: 문제 수가 같으면 고른 순서 그대로
        result += pickedSingles.enumerated()
            .sorted { ($0.element.questions.count, $0.offset) < ($1.element.questions.count, $1.offset) }
            .map(\.element)
        for (layout, count) in [(ReadingLayout.double, plan.doubles), (.triple, plan.triples)] {
            let candidates = pool.filter { $0.layout == layout }
            for _ in 0..<count {
                if let set = take(from: candidates, preferring: { _ in true }) { result.append(set) }
            }
        }
        return result
    }
}
