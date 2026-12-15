import SwiftUI
import ToeicKit

/// 연습(끝없이)·유형별 풀기·오답 다시 풀기: 한 문제씩 풀고 바로 채점과 해설을 본다.
struct Part5SessionView: View {
    enum Kind: Hashable {
        case practice(Part5Type?)
        /// 약점 집중 연습: 이 세부 유형 문제만
        case skills([Part5Skill])
        case review
    }

    let kind: Kind

    @State private var library = Part5Library.shared
    @State private var question: Part5Question?
    @State private var selected: Int?
    @State private var shownAt = Date()
    @State private var answered = 0
    @State private var correctCount = 0
    @State private var askedIds = Set<String>()
    @State private var reviewQueue: [Part5Question] = []
    @State private var started = false
    @State private var lastCorrect = false

    var body: some View {
        Group {
            if let question {
                ScrollView {
                    Part5QuestionCard(question: question, selected: selected, revealed: selected != nil, onSelect: choose)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 16)
                }
                // 새 문제는 맨 위부터 보이게 스크롤 위치를 새로 잡는다.
                .id(question.id)
                .safeAreaInset(edge: .bottom) {
                    if selected != nil { nextBar }
                }
            } else if started {
                finished
            } else {
                // 빈 Group에는 onAppear가 불리지 않으므로 첫 문제를 고르기 전에도 자리를 차지하게 한다.
                Color.clear
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            if answered > 0 {
                ToolbarItem(placement: .topBarTrailing) {
                    Text("\(correctCount)/\(answered)")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("\(answered)문제 중 \(correctCount)문제 정답")
                }
            }
        }
        .sensoryFeedback(trigger: answered) { _, _ in lastCorrect ? .success : .error }
        .onAppear(perform: startIfNeeded)
        .onDisappear { library.saveNow() }
    }

    private var title: String {
        switch kind {
        case .practice(nil): "연습"
        case .practice(let type?): type.title
        case .skills(let skills): skills.count == 1 ? skills[0].title : "약점 집중 연습"
        case .review: "오답 다시 풀기"
        }
    }

    private var isLastReview: Bool {
        if case .review = kind { return reviewQueue.isEmpty }
        return false
    }

    private var nextBar: some View {
        Button(action: advance) {
            Text(isLastReview ? "마치기" : "다음 문제")
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.bar)
    }

    @ViewBuilder
    private var finished: some View {
        switch kind {
        case .review:
            ContentUnavailableView {
                Label("오늘 다시 풀 문제를 다 풀었습니다", systemImage: "checkmark.circle")
            } description: {
                if answered > 0 {
                    Text("\(answered)문제 중 \(correctCount)문제를 맞혔습니다. 다시 틀린 문제는 며칠 뒤에 또 나옵니다.")
                }
            }
        case .practice, .skills:
            ContentUnavailableView("풀 문제가 없습니다", systemImage: "tray")
        }
    }

    private func startIfNeeded() {
        guard !started else { return }
        started = true
        if case .review = kind {
            reviewQueue = library.dueReviewQuestions()
        }
        showNext()
    }

    private func choose(_ index: Int) {
        guard let question, selected == nil else { return }
        let seconds = Date().timeIntervalSince(shownAt)
        selected = index
        lastCorrect = question.isCorrect(index)
        answered += 1
        if lastCorrect { correctCount += 1 }
        let mode: Part5Mode = kind == .review ? .review : .practice
        library.record(question, chosen: index, seconds: seconds, mode: mode)
    }

    private func advance() {
        if isLastReview {
            question = nil
            return
        }
        showNext()
    }

    private func showNext() {
        selected = nil
        switch kind {
        case .practice(let type):
            question = library.nextPractice(types: type.map { [$0] }, skipping: askedIds)
        case .skills(let skills):
            question = library.nextPractice(types: nil, skills: Set(skills), skipping: askedIds)
        case .review:
            question = reviewQueue.isEmpty ? nil : reviewQueue.removeFirst()
        }
        if let question { askedIds.insert(question.id) }
        shownAt = Date()
    }
}
