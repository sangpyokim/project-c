import Foundation
import SwiftData
import Observation
import os
import AnkiKit
import ToeicKit

/// Part 6·7 지문 세트와 풀이 기록.
///
/// 앱을 켤 때는 아무것도 하지 않고, 토익 탭에서 Part 6이나 7을 처음 열 때 지문 파일(JSON)을 백그라운드에서 읽고
/// 기록 저장소(reading.store)를 연다. 문제가 수백 개뿐이라 답할 때마다 요약에서 숫자를 다시 계산한다.
@MainActor
@Observable
final class ReadingLibrary {
    static let shared = ReadingLibrary()

    enum LoadState: Equatable {
        case idle, loading, ready
        case failed(String)
    }

    private(set) var state: LoadState = .idle
    private(set) var bank = ReadingBank(sets: [])
    private(set) var stats: [ReadingPart: ReadingStats] = [:]
    /// 오늘 푼 모든 답 (다시 푼 것 포함)
    private(set) var today: [ReadingPart: Part5Tally] = [:]
    private(set) var recentTests: [ReadingTestOutcome] = []
    /// 마지막 답이 틀린 문제 수
    private(set) var unresolvedCount: [ReadingPart: Int] = [:]
    /// 파트별 세트 수·문제 수, 유형별 문제 수 (읽을 때 한 번 센다)
    private(set) var setCounts: [ReadingPart: Int] = [:]
    private(set) var questionCounts: [ReadingPart: Int] = [:]
    private(set) var advancedCounts: [ReadingPart: Int] = [:]
    private(set) var skillCounts: [ReadingSkill: Int] = [:]
    private(set) var layoutCounts: [ReadingLayout: Int] = [:]

    /// 세트 ID → 마지막으로 푼 시각
    @ObservationIgnored private(set) var lastSeen: [String: Date] = [:]
    @ObservationIgnored private var questionStates: [String: ReadingQuestionState] = [:]
    @ObservationIgnored private var container: ModelContainer?
    @ObservationIgnored private var statsDayStart = Date.distantPast
    @ObservationIgnored private var saveScheduled = false
    @ObservationIgnored let studyDay = StudyDay.app
    @ObservationIgnored private let logger = Logger(subsystem: "com.mark.projectc.flashcards", category: "Reading")

    private init() {}

    func loadIfNeeded() async {
        guard state == .idle else { return }
        state = .loading
        let start = Perf.now()
        let loaded = await Task.detached(priority: .userInitiated) { Result { try Self.loadBank() } }.value
        switch loaded {
        case .success(let bank):
            self.bank = bank
            for set in bank.sets {
                setCounts[set.part, default: 0] += 1
                questionCounts[set.part, default: 0] += set.questions.count
                if set.isAdvanced { advancedCounts[set.part, default: 0] += set.questions.count }
                if set.part == .part7 { layoutCounts[set.layout, default: 0] += 1 }
                for question in set.questions {
                    if let skill = question.skill { skillCounts[skill, default: 0] += 1 }
                }
            }
        case .failure(let error):
            logger.error("ReadingSets.json을 읽지 못했습니다: \(error.localizedDescription, privacy: .public)")
            state = .failed("지문 파일을 읽지 못했습니다.\n\(error.localizedDescription)")
            return
        }
        do {
            container = try ReadingSchema.makeContainer()
        } catch {
            logger.error("reading.store를 열지 못했습니다: \(error.localizedDescription, privacy: .public)")
            state = .failed("기록 저장소를 열지 못했습니다.\n\(error.localizedDescription)")
            return
        }
        reload()
        state = .ready
        Perf.log("reading.load \(bank.sets.count)세트 \(Perf.ms(since: start))ms")
    }

    nonisolated private static func loadBank() throws -> ReadingBank {
        guard let url = Bundle.main.url(forResource: "ReadingSets", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try ReadingBank.decode(Data(contentsOf: url, options: .mappedIfSafe))
    }

    private var context: ModelContext? { container?.mainContext }

    /// 저장된 요약과 오늘 답을 읽어 숫자를 계산한다. 처음 열 때와 날짜가 바뀌었을 때만.
    private func reload(now: Date = Date()) {
        guard let context else { return }
        let states = (try? context.fetch(FetchDescriptor<ReadingQuestionState>())) ?? []
        questionStates = Dictionary(states.map { ($0.questionId, $0) }, uniquingKeysWith: { first, _ in first })
        lastSeen = [:]
        for state in states {
            lastSeen[state.setId] = max(lastSeen[state.setId] ?? .distantPast, state.lastAt)
        }
        statsDayStart = studyDay.start(of: now)
        let dayStart = statsDayStart
        var descriptor = FetchDescriptor<ReadingAttempt>(predicate: #Predicate { $0.answeredAt >= dayStart })
        descriptor.propertiesToFetch = [\.partRaw, \.correct, \.seconds]
        today = [:]
        for attempt in (try? context.fetch(descriptor)) ?? [] {
            guard let part = ReadingPart(rawValue: attempt.partRaw) else { continue }
            today[part, default: Part5Tally()].add(correct: attempt.correct, seconds: attempt.seconds)
        }
        recompute()

        var tests = FetchDescriptor<ReadingTestRecord>(sortBy: [SortDescriptor(\.takenAt, order: .reverse)])
        tests.fetchLimit = 30
        recentTests = ((try? context.fetch(tests)) ?? []).map(ReadingTestOutcome.init)
    }

    private func recompute() {
        let summaries = questionStates.values.map(\.summary)
        for part in ReadingPart.allCases {
            stats[part] = ReadingStats.compute(summaries: summaries, bank: bank, part: part)
            unresolvedCount[part] = wrongQuestions(part).count
        }
    }

    /// 홈 화면이 보일 때. 새벽 4시가 지났으면 오늘 숫자를 새로 센다.
    func refreshIfDayChanged(now: Date = Date()) {
        guard state == .ready else { return }
        if studyDay.start(of: now) != statsDayStart { reload(now: now) }
    }

    // MARK: 고르기

    func nextPractice(part: ReadingPart, filter: ReadingFilter, skipping: Set<String>) -> ReadingSet? {
        ReadingPicker.nextPractice(in: bank, part: part, filter: filter, lastSeen: lastSeen, skipping: skipping)
    }

    func makeTest(_ plan: ReadingTestPlan) -> [ReadingSet] {
        ReadingPicker.testSets(from: bank, plan: plan, lastSeen: lastSeen)
    }

    func weakSpots(_ part: ReadingPart) -> [ReadingWeakSpot] {
        ReadingAnalysis.weakSpots(stats[part]?.bySkill ?? [:])
    }

    func unseenSetCount(_ part: ReadingPart) -> Int {
        bank.sets.reduce(0) { $0 + ($1.part == part && lastSeen[$1.id] == nil ? 1 : 0) }
    }

    /// 마지막 답이 틀린 문제 (최근 것부터)와 그때 고른 보기
    func wrongQuestions(_ part: ReadingPart) -> [ReadingWrongItem] {
        ReadingAnalysis.unresolvedMisses(questionStates.values.map(\.summary), limit: 200).compactMap { id in
            guard let (set, question) = bank.question(id), set.part == part, let state = questionStates[id] else { return nil }
            return ReadingWrongItem(set: set, question: question, chosen: state.lastChosen >= 0 ? state.lastChosen : nil, at: state.lastAt)
        }
    }

    /// 세트를 다시 볼 때 보여줄 답: 문제마다 마지막으로 고른 보기
    func lastChosen(in set: ReadingSet) -> [Int?] {
        set.questions.map { question in
            guard let state = questionStates[question.id], state.lastChosen >= 0 else { return nil }
            return state.lastChosen
        }
    }

    /// 푼 Part 7 문제의 바꿔 쓴 표현 (틀린 문제의 표현부터, 그다음 최근에 푼 순서)
    func expressions() -> [ReadingExpression] {
        var result: [ReadingExpression] = []
        var seen = Set<String>()
        let states = questionStates.values.sorted { ($0.lastCorrect ? 1 : 0, $1.lastAt) < ($1.lastCorrect ? 1 : 0, $0.lastAt) }
        for state in states {
            guard let (set, question) = bank.question(state.questionId) else { continue }
            for paraphrase in question.paraphrases {
                let key = "\(paraphrase.from.lowercased())→\(paraphrase.to.lowercased())"
                guard seen.insert(key).inserted else { continue }
                result.append(ReadingExpression(paraphrase: paraphrase, setId: set.id, questionId: question.id, missed: !state.lastCorrect))
            }
        }
        return result
    }

    // MARK: 기록

    /// 세트 하나를 채점해서 기록한다. 안 푼 문제는 틀린 것으로 센다.
    /// - Parameters:
    ///   - seconds: 세트를 푸는 데 걸린 시간 (문제 수로 나눠 문제당 시간으로 적는다)
    ///   - evidence: 문제 ID → 틀린 뒤 근거 문장을 찾았는지
    func recordSet(_ set: ReadingSet, chosen: [Int?], seconds: Double, mode: ReadingMode,
                   evidence: [String: ReadingEvidenceResult] = [:], at now: Date = Date()) {
        guard let context else { return }
        if studyDay.start(of: now) != statsDayStart { reload(now: now) }
        let perQuestion = seconds / Double(max(set.questions.count, 1))
        for (index, question) in set.questions.enumerated() {
            let choice = chosen.indices.contains(index) ? chosen[index] : nil
            let correct = question.isCorrect(choice)
            let info = ReadingAttemptInfo(questionId: question.id, correct: correct, seconds: perQuestion,
                                          answeredAt: now, evidence: evidence[question.id])
            if let state = questionStates[question.id] {
                var summary = state.summary
                summary.add(info)
                state.apply(summary, lastChosen: choice ?? -1)
            } else {
                let state = ReadingQuestionState(ReadingQuestionSummary(first: info), setId: set.id, lastChosen: choice ?? -1)
                context.insert(state)
                questionStates[question.id] = state
            }
            context.insert(ReadingAttempt(questionId: question.id, setId: set.id, part: set.part, answeredAt: now,
                                          chosen: choice ?? -1, correct: correct, seconds: perQuestion, mode: mode,
                                          evidence: evidence[question.id]))
            today[set.part, default: Part5Tally()].add(correct: correct, seconds: perQuestion)
        }
        lastSeen[set.id] = now
        recompute()
        scheduleSave()
    }

    /// 실전 한 회를 채점해서 기록한다.
    func recordTest(plan: ReadingTestPlan, sets: [ReadingSet], chosen: [[Int?]], spent: [Double],
                    startedAt: Date, finishedAt: Date) -> ReadingTestOutcome {
        var correct = 0, total = 0
        for (index, set) in sets.enumerated() {
            recordSet(set, chosen: chosen[index], seconds: spent[index], mode: .test, at: finishedAt)
            total += set.questions.count
            correct += zip(set.questions, chosen[index]).filter { $0.isCorrect($1) }.count
        }
        let record = ReadingTestRecord(
            takenAt: startedAt, planId: plan.id, setIds: sets.map(\.id),
            chosen: chosen.flatMap { $0.map { $0 ?? -1 } }, correct: correct, total: total,
            seconds: finishedAt.timeIntervalSince(startedAt))
        context?.insert(record)
        let outcome = ReadingTestOutcome(record)
        recentTests.insert(outcome, at: 0)
        scheduleSave()
        return outcome
    }

    /// 화면이 바뀐 다음에 저장한다(누른 순간에는 디스크에 쓰지 않는다).
    private func scheduleSave() {
        guard !saveScheduled else { return }
        saveScheduled = true
        Task { @MainActor in
            saveScheduled = false
            saveNow()
        }
    }

    func saveNow() {
        guard let context, context.hasChanges else { return }
        do {
            try context.save()
        } catch {
            logger.error("지문 풀이 기록 저장 실패: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// 틀린 문제 하나 (다시 보기 목록)
struct ReadingWrongItem: Identifiable {
    var set: ReadingSet
    var question: ReadingQuestion
    var chosen: Int?
    var at: Date
    var id: String { question.id }
}

/// 바꿔 쓴 표현 하나 (표현 모음)
struct ReadingExpression: Identifiable {
    var paraphrase: ReadingParaphrase
    var setId: String
    var questionId: String
    /// 이 표현이 나온 문제를 틀렸는지
    var missed: Bool
    var id: String { "\(questionId)|\(paraphrase.from)|\(paraphrase.to)" }
}

/// 실전 한 회 결과 (화면 이동에 쓰는 값)
struct ReadingTestOutcome: Hashable, Identifiable {
    var takenAt: Date
    var planId: String
    var setIds: [String]
    var chosen: [Int?]
    var correct: Int
    var total: Int
    var seconds: Double

    var id: Date { takenAt }
    var plan: ReadingTestPlan? { ReadingTestPlan.plan(id: planId) }
    var part: ReadingPart { plan?.part ?? .part7 }

    init(_ record: ReadingTestRecord) {
        takenAt = record.takenAt
        planId = record.planId
        setIds = record.setIds
        chosen = record.chosen.map { $0 >= 0 ? $0 : nil }
        correct = record.correct
        total = record.total
        seconds = record.seconds
    }

    /// 세트별로 나눈 답 (세트 순서대로 이어 붙여 저장해 둔 것을 문제 수만큼 자른다)
    func answers(in bank: ReadingBank) -> [(set: ReadingSet, chosen: [Int?])] {
        var offset = 0
        var result: [(ReadingSet, [Int?])] = []
        for id in setIds {
            guard let set = bank.set(id) else { continue }
            let slice = (0..<set.questions.count).map { chosen.indices.contains(offset + $0) ? chosen[offset + $0] : nil }
            offset += set.questions.count
            result.append((set, slice))
        }
        return result
    }
}
