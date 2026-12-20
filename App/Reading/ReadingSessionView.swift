import SwiftUI
import ToeicKit

enum ReadingRoute: Hashable {
    case session(part: ReadingPart, filter: ReadingFilter, title: String)
    case test(planId: String)
    case testResult(ReadingTestOutcome)
    case analysis(ReadingPart)
    /// 지난 세트를 정답·해설과 함께 보기
    case review(setId: String, chosen: [Int?], focus: Int)
    case wrongList(ReadingPart)
    case expressions
}

/// 연습: 지문 세트를 하나씩 풀고 채점한다. Part 7에서 틀린 문제는 정답을 보기 전에 근거 문장을 찾아 본다.
struct ReadingSessionView: View {
    let part: ReadingPart
    let filter: ReadingFilter
    let title: String

    @State private var library = ReadingLibrary.shared
    @AppStorage("readingFindEvidence") private var findsEvidence = true
    @State private var current: ReadingSet?
    @State private var chosen: [Int?] = []
    @State private var questionIndex = 0
    @State private var phase = ReadingPhase.solving
    @State private var startedAt = Date()
    @State private var seconds = 0.0
    @State private var findingQueue: [Int] = []
    @State private var findingTotal = 0
    @State private var evidenceResults: [String: ReadingEvidenceResult] = [:]
    @State private var missedRefs: [String: ReadingRef] = [:]
    @State private var showsKo = false
    @State private var askedIds = Set<String>()
    @State private var started = false
    @State private var gradedSets = 0
    @State private var lastAllCorrect = false

    var body: some View {
        Group {
            if let current {
                ReadingSolveView(
                    set: current, questionIndex: $questionIndex, chosen: chosen, phase: phase, showsKo: showsKo,
                    evidenceResults: evidenceResults, missedRefs: missedRefs,
                    onSelect: choose, onTapUnit: tapUnit, onSkipFinding: advanceFinding)
                    .id(current.id)
                    .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar(current) }
            } else if started {
                ContentUnavailableView("풀 지문이 없습니다", systemImage: "tray")
            } else {
                Color.clear
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { trailing }
        }
        .sensoryFeedback(trigger: gradedSets) { _, _ in lastAllCorrect ? .success : .error }
        .onAppear(perform: startIfNeeded)
        .onDisappear { library.saveNow() }
    }

    @ViewBuilder
    private var trailing: some View {
        if current == nil {
            EmptyView()
        } else if phase == .revealed {
            Button(showsKo ? "해석 숨기기" : "해석") { showsKo.toggle() }
        } else if phase == .solving {
            Text(startedAt, style: .timer)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityLabel("걸린 시간")
        }
    }

    private var answeredCount: Int { chosen.reduce(0) { $0 + ($1 == nil ? 0 : 1) } }

    @ViewBuilder
    private func bottomBar(_ item: ReadingSet) -> some View {
        Group {
            switch phase {
            case .solving:
                HStack {
                    Text("\(answeredCount)/\(item.questions.count) 풂")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("채점하기", action: grade)
                        .buttonStyle(.borderedProminent)
                        .disabled(answeredCount < item.questions.count)
                }
            case .finding:
                Text("틀린 문제 \(findingTotal - findingQueue.count + 1)/\(findingTotal) · 지문에서 근거 문장 찾기")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            case .revealed:
                HStack(spacing: 12) {
                    Text(resultLine(item))
                        .font(.footnote)
                        .foregroundStyle(overTarget(item) ? Color.orange : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("다음 지문", action: showNext)
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(.horizontal, 20)
        .frame(minHeight: 56)
        .background(.bar)
    }

    private func target(_ item: ReadingSet) -> Double {
        Double(item.questions.count) * item.part.targetSecondsPerQuestion
    }

    private func overTarget(_ item: ReadingSet) -> Bool { seconds > target(item) }

    private func resultLine(_ item: ReadingSet) -> String {
        let correct = zip(item.questions, chosen).filter { $0.isCorrect($1) }.count
        return "\(item.questions.count)문제 중 \(correct)문제 정답\n\(Part5Format.seconds(seconds)) · 목표 \(Part5Format.seconds(target(item)))"
    }

    private func startIfNeeded() {
        guard !started else { return }
        started = true
        showNext()
    }

    private func showNext() {
        let next = library.nextPractice(part: part, filter: filter, skipping: askedIds)
        if let next { askedIds.insert(next.id) }
        chosen = Array(repeating: nil, count: next?.questions.count ?? 0)
        questionIndex = 0
        phase = .solving
        evidenceResults = [:]
        missedRefs = [:]
        findingQueue = []
        showsKo = false
        startedAt = Date()
        current = next
    }

    private func choose(_ choice: Int) {
        guard phase == .solving, let current, chosen.indices.contains(questionIndex) else { return }
        chosen[questionIndex] = choice
        // 고르면 아직 안 푼 다음 문제로 넘어간다(문제 번호를 눌러 돌아가 고칠 수 있다).
        let from = questionIndex
        let count = current.questions.count
        guard let next = (1..<count).map({ (from + $0) % count }).first(where: { chosen[$0] == nil }) else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            if questionIndex == from, phase == .solving { questionIndex = next }
        }
    }

    private func grade() {
        guard let current, phase == .solving else { return }
        seconds = Date().timeIntervalSince(startedAt)
        if current.part == .part7, findsEvidence {
            // 동의어 문제는 그 단어가 든 문장이 지문에 이미 표시돼 있어서 찾을 것이 없다.
            let wrong = current.questions.indices.filter {
                !current.questions[$0].isCorrect(chosen[$0]) && !current.questions[$0].evidence.isEmpty
                    && current.questions[$0].skill != .synonym
            }
            if let first = wrong.first {
                findingQueue = wrong
                findingTotal = wrong.count
                questionIndex = first
                phase = .finding(first)
                return
            }
        }
        finish()
    }

    private func tapUnit(_ ref: ReadingRef) {
        guard case .finding(let index) = phase, let current else { return }
        let question = current.questions[index]
        if question.evidence.contains(ref) {
            evidenceResults[question.id] = .found
        } else {
            evidenceResults[question.id] = .missed
            missedRefs[question.id] = ref
        }
        advanceFinding()
    }

    /// 다음 틀린 문제의 근거를 찾거나, 다 찾았으면 정답을 보여준다.
    private func advanceFinding() {
        guard case .finding = phase else { return }
        if !findingQueue.isEmpty { findingQueue.removeFirst() }
        if let next = findingQueue.first {
            questionIndex = next
            phase = .finding(next)
        } else {
            finish()
        }
    }

    private func finish() {
        guard let current else { return }
        library.recordSet(current, chosen: chosen, seconds: seconds, mode: .practice, evidence: evidenceResults)
        let wrong = current.questions.indices.first { !current.questions[$0].isCorrect(chosen[$0]) }
        lastAllCorrect = wrong == nil
        questionIndex = wrong ?? 0
        phase = .revealed
        gradedSets += 1
    }
}

/// 지난 세트를 정답·근거·해설과 함께 본다 (실전 결과, 틀린 문제 다시 보기).
struct ReadingReviewView: View {
    let setId: String
    let chosen: [Int?]
    let focus: Int

    @State private var library = ReadingLibrary.shared
    @State private var questionIndex = 0
    @State private var showsKo = false
    @State private var started = false

    var body: some View {
        Group {
            if let item = library.bank.set(setId) {
                ReadingSolveView(set: item, questionIndex: $questionIndex, chosen: chosen, phase: .revealed, showsKo: showsKo)
            } else {
                ContentUnavailableView("지문을 찾을 수 없습니다", systemImage: "questionmark.folder")
            }
        }
        .navigationTitle("다시 보기")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(showsKo ? "해석 숨기기" : "해석") { showsKo.toggle() }
            }
        }
        .onAppear {
            guard !started else { return }
            started = true
            questionIndex = focus
        }
    }
}
