import Foundation
import SwiftData
import Observation
import os
import FSRS
import AnkiKit
import ToeicKit

/// Part 5 문제집과 풀이 기록.
///
/// 앱을 켤 때는 아무것도 하지 않고, Part 5 탭을 처음 열 때 문제집(JSON)을 백그라운드에서 읽고
/// 기록 저장소(part5.store)를 연다. 그 뒤로는 답할 때마다 메모리의 숫자만 고친다(기록을 다시 읽지 않는다).
@MainActor
@Observable
final class Part5Library {
    static let shared = Part5Library()

    enum LoadState: Equatable {
        case idle, loading, ready
        case failed(String)
    }

    private(set) var state: LoadState = .idle
    private(set) var bank = Part5Bank(questions: [])
    private(set) var stats = Part5Stats()
    private(set) var dueReviewCount = 0
    private(set) var recentTests: [Part5TestOutcome] = []
    /// 문제집의 유형별·세부 유형별 문제 수 (읽을 때 한 번 센다)
    private(set) var typeCounts: [Part5Type: Int] = [:]
    private(set) var skillCounts: [Part5Skill: Int] = [:]

    /// 문제 ID → 마지막으로 푼 시각
    @ObservationIgnored private(set) var lastSeen: [String: Date] = [:]
    @ObservationIgnored private var reviewCards: [String: Part5ReviewCard] = [:]
    @ObservationIgnored private var questionStates: [String: Part5QuestionState] = [:]
    @ObservationIgnored private var container: ModelContainer?
    @ObservationIgnored private var statsDayStart = Date.distantPast
    @ObservationIgnored private let fsrs = Part5Scheduler.makeFSRS()
    @ObservationIgnored private var saveScheduled = false
    @ObservationIgnored let studyDay = StudyDay.app
    @ObservationIgnored private let logger = Logger(subsystem: "com.mark.projectc.flashcards", category: "Part5")

    private init() {}

    func loadIfNeeded() async {
        guard state == .idle else { return }
        state = .loading
        let start = Perf.now()
        let loaded = await Task.detached(priority: .userInitiated) { () -> Result<Part5Bank, Error> in
            let decodeStart = Perf.now()
            let result = Result { try Self.loadBank() }
            Perf.log("part5.bank.decode \(Perf.ms(since: decodeStart))ms")
            return result
        }.value
        switch loaded {
        case .success(let bank):
            self.bank = bank
            typeCounts = bank.countsByType
            var skills: [Part5Skill: Int] = [:]
            for question in bank.questions {
                if let skill = question.skill { skills[skill, default: 0] += 1 }
            }
            skillCounts = skills
        case .failure(let error):
            logger.error("Part5Questions.json을 읽지 못했습니다: \(error.localizedDescription, privacy: .public)")
            state = .failed("문제 파일을 읽지 못했습니다.\n\(error.localizedDescription)")
            return
        }
        let storeStart = Perf.now()
        do {
            container = try Part5Schema.makeContainer()
            Perf.log("part5.store.open \(Perf.ms(since: storeStart))ms")
        } catch {
            logger.error("part5.store를 열지 못했습니다: \(error.localizedDescription, privacy: .public)")
            state = .failed("기록 저장소를 열지 못했습니다.\n\(error.localizedDescription)")
            return
        }
        #if DEBUG
        seedDebugAttemptsIfRequested()
        #endif
        reload()
        state = .ready
        Perf.log("part5.load \(bank.questions.count)문제 \(Perf.ms(since: start))ms")
    }

    nonisolated private static func loadBank() throws -> Part5Bank {
        guard let url = Bundle.main.url(forResource: "Part5Questions", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try Part5Bank.decode(Data(contentsOf: url, options: .mappedIfSafe))
    }

    private var context: ModelContext? { container?.mainContext }

    /// 저장된 요약을 다시 읽어 숫자를 계산한다. 처음 열 때와 날짜가 바뀌었을 때만.
    /// 답 기록 전체가 아니라 문제별 요약(최대 문제 수만큼)과 오늘 답만 읽는다.
    private func reload(now: Date = Date()) {
        guard let context else { return }
        let reloadStart = Perf.now()
        defer { Perf.log("part5.reload 요약 \(questionStates.count)문제 \(Perf.ms(since: reloadStart))ms") }
        var states = (try? context.fetch(FetchDescriptor<Part5QuestionState>())) ?? []
        if states.isEmpty, ((try? context.fetchCount(FetchDescriptor<Part5Attempt>())) ?? 0) > 0 {
            // 요약 표가 생기기 전에 쌓인 기록: 한 번만 요약을 만든다.
            for summary in Part5QuestionSummary.summarize(attemptInfos()).values {
                let model = Part5QuestionState(summary)
                context.insert(model)
                states.append(model)
            }
            scheduleSave()
        }
        questionStates = Dictionary(states.map { ($0.questionId, $0) }, uniquingKeysWith: { first, _ in first })
        lastSeen = questionStates.mapValues(\.lastAt)
        statsDayStart = studyDay.start(of: now)
        stats = Part5Stats.compute(summaries: questionSummaries(), today: todayTally(since: statsDayStart))

        let cards = (try? context.fetch(FetchDescriptor<Part5ReviewCard>())) ?? []
        reviewCards = Dictionary(cards.map { ($0.questionId, $0) }, uniquingKeysWith: { first, _ in first })
        dueReviewCount = countDue(now: now)

        var tests = FetchDescriptor<Part5TestRecord>(sortBy: [SortDescriptor(\.takenAt, order: .reverse)])
        tests.fetchLimit = 20
        recentTests = ((try? context.fetch(tests)) ?? []).map(Part5TestOutcome.init)
    }

    /// 홈 화면이 보일 때. 새벽 4시가 지났으면 오늘 숫자와 오늘 다시 풀 문제를 새로 센다.
    func refreshIfDayChanged(now: Date = Date()) {
        guard state == .ready else { return }
        if studyDay.start(of: now) != statsDayStart {
            reload(now: now)
        }
    }

    private func countDue(now: Date) -> Int {
        let end = studyDay.end(of: Self.shifted(now))
        return reviewCards.values.reduce(0) { $0 + ($1.due < end ? 1 : 0) }
    }

    /// -part5DayOffset <일> : 오답 다시 풀기 날짜 계산만 며칠 뒤로 옮긴다 (시뮬레이터 확인용, Debug 빌드만)
    private static func shifted(_ date: Date) -> Date {
        #if DEBUG
        let days = UserDefaults.standard.integer(forKey: "part5DayOffset")
        return date.addingTimeInterval(Double(days) * 86400)
        #else
        return date
        #endif
    }

    // MARK: 문제 고르기

    func nextPractice(types: Set<Part5Type>?, skills: Set<Part5Skill>? = nil, skipping: Set<String>) -> Part5Question? {
        Part5Picker.nextPractice(in: bank, types: types, skills: skills, lastSeen: lastSeen, skipping: skipping)
    }

    /// 문제별 풀이 요약 (약점 분석 화면에서 쓴다, 메모리에 있는 것으로 바로 만든다)
    func questionSummaries() -> [Part5QuestionSummary] {
        questionStates.values.map { $0.summary(skill: bank.question($0.questionId)?.skill) }
    }

    /// 오늘(새벽 4시 이후) 숫자. 답할 때마다 저장해 둔 값을 쓰고(기록 전체를 훑지 않는다),
    /// 저장된 값이 없을 때만 오늘 답을 읽는다.
    private func todayTally(since dayStart: Date) -> Part5Tally {
        if let cached = TodayCache.load(dayStart: dayStart) { return cached }
        let tally = fetchTodayTally(since: dayStart)
        TodayCache.save(tally, dayStart: dayStart)
        return tally
    }

    private func fetchTodayTally(since dayStart: Date) -> Part5Tally {
        guard let context else { return Part5Tally() }
        var descriptor = FetchDescriptor<Part5Attempt>(predicate: #Predicate { $0.answeredAt >= dayStart })
        descriptor.propertiesToFetch = [\.correct, \.seconds]
        var tally = Part5Tally()
        for attempt in (try? context.fetch(descriptor)) ?? [] {
            tally.add(correct: attempt.correct, seconds: attempt.seconds)
        }
        return tally
    }

    /// 저장된 답 전체 (요약 표를 처음 만들 때만 읽는다)
    private func attemptInfos() -> [Part5AttemptInfo] {
        guard let context else { return [] }
        var descriptor = FetchDescriptor<Part5Attempt>()
        descriptor.propertiesToFetch = [\.questionId, \.typeRaw, \.correct, \.seconds, \.answeredAt]
        let attempts = (try? context.fetch(descriptor)) ?? []
        return attempts.compactMap { attempt in
            guard let type = Part5Type(rawValue: attempt.typeRaw) else { return nil }
            return Part5AttemptInfo(questionId: attempt.questionId, type: type, correct: attempt.correct,
                                    seconds: attempt.seconds, answeredAt: attempt.answeredAt,
                                    skill: bank.question(attempt.questionId)?.skill)
        }
    }

    /// 약한 세부 유형 (홈 화면과 약점 분석 화면)
    var weakSpots: [Part5WeakSpot] { Part5Analysis.weakSpots(stats.bySkill) }

    func makeTestSet() -> [Part5Question] {
        Perf.measure("part5.testSet") { Part5Picker.testSet(from: bank, lastSeen: lastSeen) }
    }

    /// 오늘 다시 풀 문제 (일정이 이른 것부터)
    func dueReviewQuestions(now: Date = Date()) -> [Part5Question] {
        let end = studyDay.end(of: Self.shifted(now))
        return reviewCards.values
            .filter { $0.due < end }
            .sorted { $0.due < $1.due }
            .compactMap { bank.question($0.questionId) }
    }

    func unseenCount(of type: Part5Type?) -> Int {
        bank.questions.reduce(0) { count, question in
            if let type, question.type != type { return count }
            return count + (lastSeen[question.id] == nil ? 1 : 0)
        }
    }

    // MARK: 기록

    /// 답 하나를 기록한다. 틀리면 오답 다시 풀기 일정을 잡고, 이미 일정이 있는 문제는 결과에 따라 미룬다.
    func record(_ question: Part5Question, chosen: Int?, seconds: Double, mode: Part5Mode, at now: Date = Date()) {
        guard let context else { return }
        let recordStart = Perf.now()
        defer { if mode != .test { Perf.log("part5.record \(Perf.ms(since: recordStart))ms") } }
        // 새벽 4시를 넘겼으면 오늘 숫자를 먼저 새로 센다(이번 답을 넣기 전에).
        if studyDay.start(of: now) != statsDayStart {
            reload(now: now)
        }
        let correct = question.isCorrect(chosen)
        let info = Part5AttemptInfo(questionId: question.id, type: question.type, correct: correct,
                                    seconds: seconds, answeredAt: now, skill: question.skill)
        if let state = questionStates[question.id] {
            var summary = state.summary(skill: question.skill)
            summary.add(info)
            state.apply(summary)
        } else {
            let state = Part5QuestionState(Part5QuestionSummary(first: info))
            context.insert(state)
            questionStates[question.id] = state
        }
        context.insert(Part5Attempt(questionId: question.id, type: question.type, answeredAt: now,
                                    chosen: chosen ?? -1, correct: correct, seconds: seconds, mode: mode))
        let existing = reviewCards[question.id]
        if let card = Part5Scheduler.update(card: existing?.card, correct: correct, now: now, fsrs: fsrs) {
            if let existing {
                existing.apply(card)
            } else {
                let model = Part5ReviewCard(questionId: question.id, card: card)
                context.insert(model)
                reviewCards[question.id] = model
            }
        }

        if lastSeen[question.id] == nil {
            stats.firstTry.add(correct: correct, seconds: seconds)
            stats.byType[question.type, default: Part5Tally()].add(correct: correct, seconds: seconds)
            if let skill = question.skill {
                stats.bySkill[skill, default: Part5Tally()].add(correct: correct, seconds: seconds)
            }
            stats.seenCount += 1
        }
        stats.today.add(correct: correct, seconds: seconds)
        TodayCache.save(stats.today, dayStart: statsDayStart)
        lastSeen[question.id] = now
        dueReviewCount = countDue(now: now)
        scheduleSave()
    }

    /// 실전 한 회를 채점해서 기록한다. 안 푼 문제는 틀린 것으로 센다.
    func recordTest(questions: [Part5Question], chosen: [Int?], spent: [Double], startedAt: Date, finishedAt: Date) -> Part5TestOutcome {
        for (index, question) in questions.enumerated() {
            record(question, chosen: chosen[index], seconds: spent[index], mode: .test, at: finishedAt)
        }
        let correct = zip(questions, chosen).filter { $0.isCorrect($1) }.count
        let record = Part5TestRecord(
            takenAt: startedAt, questionIds: questions.map(\.id), chosen: chosen.map { $0 ?? -1 },
            correct: correct, seconds: finishedAt.timeIntervalSince(startedAt))
        context?.insert(record)
        let outcome = Part5TestOutcome(record)
        recentTests.insert(outcome, at: 0)
        if recentTests.count > 20 { recentTests.removeLast() }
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

    #if DEBUG
    /// -part5SeedAttempts <수> : 기록이 그보다 적으면 지난 2주 동안 푼 것처럼 가짜 기록을 넣는다
    /// (약점 분석 화면 확인용, Debug 빌드만). 세부 유형마다 정답률을 다르게 해서 약한 곳이 생기게 한다.
    private func seedDebugAttemptsIfRequested() {
        let target = UserDefaults.standard.integer(forKey: "part5SeedAttempts")
        guard target > 0, let context,
              (try? context.fetchCount(FetchDescriptor<Part5Attempt>())) ?? 0 < target else { return }
        var random = SplitMix64(seed: 2026)
        let weak: [Part5Skill: Double] = [.conjunctiveAdverb: 0.35, .verbVoice: 0.45, .relativeWhose: 0.4, .posAdverb: 0.6]
        let now = Date()
        let questions = bank.questions
        for index in 0..<target {
            // 문제집보다 많이 넣으면 처음부터 다시 돈다(같은 문제를 여러 번 푼 기록).
            let question = questions[index % questions.count]
            let rate = question.skill.flatMap { weak[$0] } ?? 0.85
            let correct = Double(random.next() % 1000) / 1000 < rate
            let chosen = correct ? question.answer : (question.answer + 1) % 4
            // 지난 기록이 오늘 숫자에 섞이지 않게 어제까지 고르게 퍼뜨린다(한 시간에 몇 문제씩).
            let at = now.addingTimeInterval(-86400 - Double(target - index) * 900)
            let seconds = 8 + Double(random.next() % 25)
            record(question, chosen: chosen, seconds: seconds, mode: .practice, at: at)
            if !correct && random.next() % 2 == 0 {
                record(question, chosen: chosen, seconds: seconds, mode: .review, at: at.addingTimeInterval(1800))
            }
        }
        saveNow()
        print("PART5_SEED \(target)")
    }
    #endif

    func saveNow() {
        guard let context, context.hasChanges else { return }
        do {
            try context.save()
        } catch {
            logger.error("Part 5 기록 저장 실패: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// 실전 한 회 결과 (화면 이동에 쓰는 값)
struct Part5TestOutcome: Hashable, Identifiable {
    var takenAt: Date
    var questionIds: [String]
    var chosen: [Int?]
    var correct: Int
    var seconds: Double

    var id: Date { takenAt }
    var total: Int { questionIds.count }

    init(_ record: Part5TestRecord) {
        takenAt = record.takenAt
        questionIds = record.questionIds
        chosen = record.chosen.map { $0 >= 0 ? $0 : nil }
        correct = record.correct
        seconds = record.seconds
    }
}

#if DEBUG
/// 디버그용 고정 난수
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
#endif

/// 오늘 푼 수·맞힌 수·시간 (UserDefaults). 날짜(새벽 4시 기준)가 바뀌면 쓰지 않는다.
private enum TodayCache {
    private static let key = "part5Today"

    static func load(dayStart: Date) -> Part5Tally? {
        guard let values = UserDefaults.standard.dictionary(forKey: key),
              let day = values["day"] as? Double, day == dayStart.timeIntervalSince1970,
              let count = values["count"] as? Int, let correct = values["correct"] as? Int,
              let seconds = values["seconds"] as? Double else { return nil }
        var tally = Part5Tally()
        tally.count = count
        tally.correct = correct
        tally.totalSeconds = seconds
        return tally
    }

    static func save(_ tally: Part5Tally, dayStart: Date) {
        UserDefaults.standard.set(
            ["day": dayStart.timeIntervalSince1970, "count": tally.count, "correct": tally.correct, "seconds": tally.totalSeconds],
            forKey: key)
    }
}
