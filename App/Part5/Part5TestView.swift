import SwiftUI
import ToeicKit

/// 실전: 30문제를 10분 안에 풀고, 제출하면 한 번에 채점한다.
struct Part5TestView: View {
    static let timeLimit: TimeInterval = 10 * 60

    @State private var library = Part5Library.shared
    @State private var questions: [Part5Question] = []
    @State private var chosen: [Int?] = []
    @State private var spent: [Double] = []
    @State private var index = 0
    @State private var visibleSince = Date()
    @State private var startedAt = Date()
    @State private var overtime = false
    @State private var outcome: Part5TestOutcome?
    @State private var confirmingQuit = false
    @State private var confirmingSubmit = false
    @State private var started = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let outcome {
                Part5TestResultView(outcome: outcome)
            } else if questions.isEmpty {
                if started {
                    ContentUnavailableView("풀 문제가 없습니다", systemImage: "tray")
                } else {
                    Color.clear
                }
            } else {
                testBody
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .onAppear(perform: startIfNeeded)
        #if DEBUG
        .task { await autoAnswerIfRequested() }
        #endif
    }

    #if DEBUG
    /// -part5AutoAnswer <수> : 실전에서도 자동으로 고르고(정답 위치 + 수 번째마다 다르게) 마지막에 제출한다 (속도 측정용)
    private func autoAnswerIfRequested() async {
        guard UserDefaults.standard.integer(forKey: "part5AutoAnswer") > 0 else { return }
        try? await Task.sleep(for: .milliseconds(800))
        while outcome == nil, questions.indices.contains(index) {
            choose(index.isMultiple(of: 3) ? (questions[index].answer + 1) % 4 : questions[index].answer)
            if index == questions.count - 1 { break }
            try? await Task.sleep(for: .milliseconds(600))
        }
        try? await Task.sleep(for: .milliseconds(600))
        submit()
        print("PART5_AUTO_DONE")
    }
    #endif

    private var answeredCount: Int { chosen.reduce(0) { $0 + ($1 == nil ? 0 : 1) } }

    private var testBody: some View {
        VStack(spacing: 0) {
            ProgressView(value: Double(answeredCount), total: Double(questions.count))
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .accessibilityLabel("\(questions.count)문제 중 \(answeredCount)문제 풂")
            ScrollView {
                Part5QuestionCard(
                    question: questions[index], number: index + 1, selected: chosen[index],
                    revealed: false, onSelect: choose, showsTypeBeforeReveal: false)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
            }
            .id(index)
        }
        .safeAreaInset(edge: .bottom) { bottomBar }
        .navigationTitle("\(index + 1) / \(questions.count)")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("그만두기") { confirmingQuit = true }
            }
            ToolbarItem(placement: .topBarTrailing) { timer }
        }
        .confirmationDialog("실전을 그만둘까요?", isPresented: $confirmingQuit, titleVisibility: .visible) {
            Button("그만두기", role: .destructive) { dismiss() }
            Button("계속 풀기", role: .cancel) {}
        } message: {
            Text("이번 회차 답은 저장되지 않습니다.")
        }
        .alert("제출할까요?", isPresented: $confirmingSubmit) {
            Button("제출") { submit() }
            Button("계속 풀기", role: .cancel) {}
        } message: {
            Text("안 푼 문제 \(questions.count - answeredCount)개는 틀린 것으로 채점합니다.")
        }
        .task(id: startedAt) {
            // 10분이 지나면 남은 시간 대신 "시간 초과"를 보여준다. 남은 시간 글자는 시스템이 직접 갱신한다.
            let remaining = startedAt.addingTimeInterval(Self.timeLimit).timeIntervalSinceNow
            if remaining > 0 { try? await Task.sleep(for: .seconds(remaining)) }
            if !Task.isCancelled { overtime = true }
        }
    }

    @ViewBuilder
    private var timer: some View {
        if overtime {
            Text("시간 초과")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.red)
        } else {
            Text(timerInterval: startedAt...startedAt.addingTimeInterval(Self.timeLimit), countsDown: true)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityLabel("남은 시간")
        }
    }

    private var bottomBar: some View {
        HStack {
            Button { go(to: index - 1) } label: {
                Label("이전", systemImage: "chevron.left")
            }
            .disabled(index == 0)
            Spacer()
            Text("\(answeredCount)/\(questions.count) 풂")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
            Spacer()
            if index < questions.count - 1 {
                Button { go(to: index + 1) } label: {
                    HStack(spacing: 4) {
                        Text("다음")
                        Image(systemName: "chevron.right")
                    }
                }
            } else {
                Button("제출", action: requestSubmit)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 20)
        .frame(minHeight: 52)
        .background(.bar)
    }

    private func startIfNeeded() {
        guard !started else { return }
        started = true
        let openStart = Perf.now()
        defer { FrameProbe.log("part5.test.open", since: openStart) }
        var set = library.makeTestSet()
        #if DEBUG
        // -part5TestSize <n> : 실전 문제 수를 줄인다 (시뮬레이터에서 제출 흐름 확인용)
        let size = UserDefaults.standard.integer(forKey: "part5TestSize")
        if size > 0 { set = Array(set.prefix(size)) }
        #endif
        questions = set
        chosen = Array(repeating: nil, count: questions.count)
        spent = Array(repeating: 0, count: questions.count)
        index = 0
        startedAt = Date()
        visibleSince = startedAt
    }

    private func choose(_ choice: Int) {
        FrameProbe.log("part5.test.choose")
        chosen[index] = choice
        // 실제 시험처럼 고르면 바로 다음 문제로 넘어간다(이전 버튼으로 돌아가 고칠 수 있다).
        let current = index
        guard current < questions.count - 1 else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            if index == current { go(to: current + 1) }
        }
    }

    private func go(to newIndex: Int) {
        guard questions.indices.contains(newIndex) else { return }
        FrameProbe.log("part5.test.move")
        let now = Date()
        spent[index] += now.timeIntervalSince(visibleSince)
        visibleSince = now
        index = newIndex
    }

    private func requestSubmit() {
        if answeredCount < questions.count {
            confirmingSubmit = true
        } else {
            submit()
        }
    }

    private func submit() {
        let submitStart = Perf.now()
        defer { FrameProbe.log("part5.test.submit", since: submitStart) }
        let now = Date()
        spent[index] += now.timeIntervalSince(visibleSince)
        outcome = library.recordTest(questions: questions, chosen: chosen, spent: spent, startedAt: startedAt, finishedAt: now)
        library.saveNow()
    }
}

/// 실전 결과: 점수, 유형별 결과, 문제별 정답·오답 (눌러서 해설 보기)
struct Part5TestResultView: View {
    let outcome: Part5TestOutcome
    @State private var library = Part5Library.shared

    private var questions: [Part5Question] { outcome.questionIds.compactMap { library.bank.question($0) } }

    var body: some View {
        List {
            Section {
                VStack(spacing: 6) {
                    Text("\(outcome.correct) / \(outcome.total)")
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("정답률 \(Part5Format.percent(outcome.total > 0 ? Double(outcome.correct) / Double(outcome.total) : nil)) · \(Part5Format.seconds(outcome.seconds))")
                        .foregroundStyle(.secondary)
                    if outcome.seconds > Part5TestView.timeLimit {
                        Text("목표 시간 10분보다 \(Part5Format.seconds(outcome.seconds - Part5TestView.timeLimit)) 더 걸렸습니다")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                    Text(outcome.takenAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }

            Section("유형별") {
                ForEach(typeResults, id: \.type) { result in
                    HStack {
                        Text(result.type.title)
                        Spacer()
                        Text("\(result.correct)/\(result.total)")
                            .monospacedDigit()
                            .foregroundStyle(result.correct == result.total ? Color.green : Color.primary)
                    }
                }
            }

            Section {
                ForEach(Array(outcome.questionIds.enumerated()), id: \.offset) { offset, id in
                    if let question = library.bank.question(id) {
                        let choice = outcome.chosen.indices.contains(offset) ? outcome.chosen[offset] : nil
                        NavigationLink(value: Part5Route.question(id: id, chosen: choice)) {
                            resultRow(number: offset + 1, question: question, choice: choice)
                        }
                    }
                }
            } header: {
                Text("문제")
            } footer: {
                let wrong = outcome.total - outcome.correct
                if wrong > 0 {
                    Text("틀린 문제 \(wrong)개는 내일부터 ‘오답 다시 풀기’에 나옵니다.")
                }
            }
        }
        .navigationTitle("실전 결과")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    private struct TypeResult { var type: Part5Type; var correct: Int; var total: Int }

    private var typeResults: [TypeResult] {
        var results: [Part5Type: TypeResult] = [:]
        for (offset, id) in outcome.questionIds.enumerated() {
            guard let question = library.bank.question(id) else { continue }
            let choice = outcome.chosen.indices.contains(offset) ? outcome.chosen[offset] : nil
            results[question.type, default: TypeResult(type: question.type, correct: 0, total: 0)].total += 1
            if question.isCorrect(choice) { results[question.type]!.correct += 1 }
        }
        return Part5Type.allCases.compactMap { results[$0] }
    }

    private func resultRow(number: Int, question: Part5Question, choice: Int?) -> some View {
        let correct = question.isCorrect(choice)
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(correct ? .green : .red)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(number). \(question.listSentence)")
                    .font(.subheadline)
                    .lineLimit(2)
                Group {
                    if let choice, !correct {
                        Text("\(question.choices[choice]) → 정답 \(question.answerText)")
                    } else if choice == nil {
                        Text("안 풂 · 정답 \(question.answerText)")
                    } else {
                        Text(question.answerText)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(number)번, \(correct ? "정답" : "오답")")
    }
}
