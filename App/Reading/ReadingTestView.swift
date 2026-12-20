import SwiftUI
import ToeicKit

/// 실전: 정해진 구성의 지문 세트를 시간 안에 풀고, 제출하면 한 번에 채점한다.
struct ReadingTestView: View {
    let plan: ReadingTestPlan

    @State private var library = ReadingLibrary.shared
    @State private var sets: [ReadingSet] = []
    @State private var chosen: [[Int?]] = []
    @State private var spent: [Double] = []
    @State private var setIndex = 0
    @State private var questionIndex = 0
    @State private var visibleSince = Date()
    @State private var startedAt = Date()
    @State private var overtime = false
    @State private var outcome: ReadingTestOutcome?
    @State private var confirmingQuit = false
    @State private var confirmingSubmit = false
    @State private var started = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let outcome {
                ReadingTestResultView(outcome: outcome)
            } else if sets.isEmpty {
                if started {
                    ContentUnavailableView("풀 지문이 없습니다", systemImage: "tray")
                } else {
                    Color.clear
                }
            } else {
                testBody
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .onAppear(perform: startIfNeeded)
    }

    private var totalQuestions: Int { sets.reduce(0) { $0 + $1.questions.count } }
    private var answeredCount: Int { chosen.reduce(0) { $0 + $1.reduce(0) { $0 + ($1 == nil ? 0 : 1) } } }

    private var testBody: some View {
        VStack(spacing: 0) {
            ProgressView(value: Double(answeredCount), total: Double(max(totalQuestions, 1)))
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 6)
                .accessibilityLabel("\(totalQuestions)문제 중 \(answeredCount)문제 풂")
            ReadingSolveView(
                set: sets[setIndex], questionIndex: $questionIndex, chosen: chosen[setIndex],
                phase: .solving, onSelect: choose)
                .id(setIndex)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .navigationTitle("지문 \(setIndex + 1) / \(sets.count)")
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
            Text("안 푼 문제 \(totalQuestions - answeredCount)개는 틀린 것으로 채점합니다.")
        }
        .task(id: startedAt) {
            let remaining = startedAt.addingTimeInterval(plan.timeLimit).timeIntervalSinceNow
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
            Text(timerInterval: startedAt...startedAt.addingTimeInterval(plan.timeLimit), countsDown: true)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityLabel("남은 시간")
        }
    }

    private var bottomBar: some View {
        HStack {
            Button { go(to: setIndex - 1) } label: {
                Label("이전 지문", systemImage: "chevron.left")
            }
            .disabled(setIndex == 0)
            Spacer()
            Text("\(answeredCount)/\(totalQuestions) 풂")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
            Spacer()
            if setIndex < sets.count - 1 {
                Button { go(to: setIndex + 1) } label: {
                    HStack(spacing: 4) {
                        Text("다음 지문")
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
        var picked = library.makeTest(plan)
        #if DEBUG
        // -readingTestSets <n> : 실전 세트 수를 줄인다 (시뮬레이터에서 제출 흐름 확인용)
        let size = UserDefaults.standard.integer(forKey: "readingTestSets")
        if size > 0 { picked = Array(picked.prefix(size)) }
        #endif
        sets = picked
        chosen = picked.map { Array(repeating: nil, count: $0.questions.count) }
        spent = Array(repeating: 0, count: picked.count)
        setIndex = 0
        questionIndex = 0
        startedAt = Date()
        visibleSince = startedAt
    }

    private func choose(_ choice: Int) {
        guard chosen.indices.contains(setIndex), chosen[setIndex].indices.contains(questionIndex) else { return }
        chosen[setIndex][questionIndex] = choice
        // 고르면 이 지문에서 아직 안 푼 다음 문제로 넘어간다.
        let from = questionIndex, at = setIndex
        let count = chosen[setIndex].count
        guard let next = (1..<count).map({ (from + $0) % count }).first(where: { chosen[at][$0] == nil }) else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            if setIndex == at, questionIndex == from { questionIndex = next }
        }
    }

    private func go(to newIndex: Int) {
        guard sets.indices.contains(newIndex) else { return }
        let now = Date()
        spent[setIndex] += now.timeIntervalSince(visibleSince)
        visibleSince = now
        setIndex = newIndex
        // 이 지문에서 아직 안 푼 첫 문제부터 보여준다.
        questionIndex = chosen[newIndex].firstIndex(of: nil) ?? 0
    }

    private func requestSubmit() {
        if answeredCount < totalQuestions {
            confirmingSubmit = true
        } else {
            submit()
        }
    }

    private func submit() {
        let now = Date()
        spent[setIndex] += now.timeIntervalSince(visibleSince)
        outcome = library.recordTest(plan: plan, sets: sets, chosen: chosen, spent: spent, startedAt: startedAt, finishedAt: now)
        library.saveNow()
    }
}

/// 실전 결과: 점수, 유형별 결과, 지문별 결과 (눌러서 근거·해설 보기)
struct ReadingTestResultView: View {
    let outcome: ReadingTestOutcome
    @State private var library = ReadingLibrary.shared

    var body: some View {
        let answers = outcome.answers(in: library.bank)
        List {
            Section {
                VStack(spacing: 6) {
                    Text("\(outcome.correct) / \(outcome.total)")
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("정답률 \(Part5Format.percent(outcome.total > 0 ? Double(outcome.correct) / Double(outcome.total) : nil)) · \(Part5Format.seconds(outcome.seconds))")
                        .foregroundStyle(.secondary)
                    if let limit = outcome.plan?.timeLimit, outcome.seconds > limit {
                        Text("목표 시간 \(Part5Format.seconds(limit))보다 \(Part5Format.seconds(outcome.seconds - limit)) 더 걸렸습니다")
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
                ForEach(skillResults(answers), id: \.skill) { result in
                    HStack {
                        Text(result.skill.title)
                        Spacer()
                        Text("\(result.correct)/\(result.total)")
                            .monospacedDigit()
                            .foregroundStyle(result.correct == result.total ? Color.green : Color.primary)
                    }
                }
            }

            Section {
                ForEach(Array(answers.enumerated()), id: \.offset) { offset, answer in
                    let wrong = answer.set.questions.indices.first { !answer.set.questions[$0].isCorrect(answer.chosen[$0]) }
                    NavigationLink(value: ReadingRoute.review(setId: answer.set.id, chosen: answer.chosen, focus: wrong ?? 0)) {
                        setRow(number: offset + 1, set: answer.set, chosen: answer.chosen)
                    }
                }
            } header: {
                Text("지문")
            } footer: {
                Text("지문을 누르면 근거 문장과 해설을 볼 수 있습니다.")
            }
        }
        .navigationTitle("실전 결과")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    private struct SkillResult { var skill: ReadingSkill; var correct: Int; var total: Int }

    private func skillResults(_ answers: [(set: ReadingSet, chosen: [Int?])]) -> [SkillResult] {
        var results: [ReadingSkill: SkillResult] = [:]
        for answer in answers {
            for (index, question) in answer.set.questions.enumerated() {
                guard let skill = question.skill else { continue }
                results[skill, default: SkillResult(skill: skill, correct: 0, total: 0)].total += 1
                if question.isCorrect(answer.chosen[index]) { results[skill]!.correct += 1 }
            }
        }
        return ReadingSkill.allCases.compactMap { results[$0] }
    }

    private func setRow(number: Int, set: ReadingSet, chosen: [Int?]) -> some View {
        let correct = zip(set.questions, chosen).filter { $0.isCorrect($1) }.count
        let all = correct == set.questions.count
        return HStack(spacing: 10) {
            Image(systemName: all ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(all ? .green : .red)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(number). \(ReadingFormat.kinds(set))")
                    .font(.subheadline)
                Text(ReadingFormat.preview(set))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text("\(correct)/\(set.questions.count)")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(all ? Color.green : Color.primary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// 목록에 쓰는 지문 세트 표기
enum ReadingFormat {
    /// "이메일" / "광고 + 양식 + 이메일"
    static func kinds(_ set: ReadingSet) -> String {
        set.passages.map { $0.kind?.title ?? "지문" }.joined(separator: " + ")
    }

    /// 지문의 첫 문장 (목록에서 어떤 지문인지 알아보게)
    static func preview(_ set: ReadingSet) -> String {
        for block in set.passages.first?.blocks ?? [] where block.style != .fields {
            for unit in block.units {
                let text = unit.text ?? unit.cells?.joined(separator: " ") ?? ""
                let plain = ReadingText.segments(of: text).map { segment -> String in
                    if case .text(let string) = segment { return string }
                    return "___"
                }.joined()
                if plain.count > 12 { return plain }
            }
        }
        return ""
    }
}
