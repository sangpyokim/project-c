import SwiftUI
import ToeicKit

enum Part5Route: Hashable {
    case session(Part5SessionView.Kind)
    case test
    case testResult(Part5TestOutcome)
    case analysis
    /// 지난 문제를 해설과 함께 보기
    case question(id: String, chosen: Int?)
}

/// Part 5 탭 첫 화면: 오늘 기록, 풀기 방식, 유형별 정답률, 실전 기록
struct Part5HomeView: View {
    /// 토익 탭에서 고른 파트 (제목 자리의 선택 막대로 Part 6·7로 옮긴다)
    @Binding var selection: ToeicPart

    @State private var library = Part5Library.shared
    @State private var path: [Part5Route] = []

    var body: some View {
        NavigationStack(path: $path) {
            content
                .navigationTitle("Part 5")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) { ToeicPartPicker(selection: $selection) }
                }
                .navigationDestination(for: Part5Route.self, destination: destination)
        }
        .task {
            let tabStart = Perf.now()
            let firstOpen = library.state == .idle
            await library.loadIfNeeded()
            if firstOpen { FrameProbe.log("part5.tab", since: tabStart) }
            #if DEBUG
            // -part5RouteAfter <초>: 홈을 잠깐 보여준 뒤 연다 (사람이 누르는 것처럼, 속도 측정용)
            let delay = UserDefaults.standard.double(forKey: "part5RouteAfter")
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            openDebugRoute()
            #endif
        }
        .onAppear { library.refreshIfDayChanged() }
    }

    @ViewBuilder
    private var content: some View {
        switch library.state {
        case .idle, .loading:
            ProgressView()
        case .failed(let message):
            ContentUnavailableView("Part 5를 열 수 없습니다", systemImage: "exclamationmark.triangle", description: Text(message))
        case .ready:
            list
        }
    }

    private var list: some View {
        List {
            Section {
                todaySummary
                NavigationLink(value: Part5Route.analysis) {
                    modeRow(icon: "chart.bar.xaxis", tint: .purple, title: "약점 분석", detail: weakDetail)
                }
            }

            Section("풀기") {
                NavigationLink(value: Part5Route.session(.practice(nil))) {
                    modeRow(icon: "pencil", tint: .blue, title: "연습", detail: "한 문제씩 풀고 바로 해설 보기")
                }
                NavigationLink(value: Part5Route.test) {
                    modeRow(icon: "timer", tint: .orange, title: "실전 30문제", detail: "10분 안에 풀고 한 번에 채점")
                }
                NavigationLink(value: Part5Route.session(.review)) {
                    modeRow(
                        icon: "arrow.counterclockwise", tint: .red, title: "오답 다시 풀기",
                        detail: library.dueReviewCount > 0 ? "오늘 다시 풀 문제 \(library.dueReviewCount)개" : "오늘 다시 풀 문제가 없습니다")
                }
                .disabled(library.dueReviewCount == 0)
            }

            Section {
                ForEach(Part5Type.allCases, id: \.self) { type in
                    NavigationLink(value: Part5Route.session(.practice(type))) {
                        typeRow(type)
                    }
                }
            } header: {
                Text("유형별 풀기")
            } footer: {
                Text("정답률과 평균 시간은 문제마다 처음 풀었을 때 기준입니다.")
            }

            if !library.recentTests.isEmpty {
                Section("실전 기록") {
                    ForEach(library.recentTests) { outcome in
                        NavigationLink(value: Part5Route.testResult(outcome)) {
                            testRow(outcome)
                        }
                    }
                }
            }
        }
    }

    // MARK: 오늘

    private var todaySummary: some View {
        let today = library.stats.today
        let total = library.bank.questions.count
        let seen = min(library.stats.seenCount, total)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 0) {
                statColumn(value: "\(today.count)", label: "오늘 푼 문제")
                Divider().frame(height: 36)
                statColumn(value: Part5Format.percent(today.accuracy), label: "오늘 정답률")
                Divider().frame(height: 36)
                statColumn(value: Part5Format.seconds(today.averageSeconds), label: "문제당 시간")
            }
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: Double(seen), total: Double(max(total, 1)))
                Text("\(total.formatted())문제 중 \(seen.formatted())문제 풂 · 처음 푼 정답률 \(Part5Format.percent(library.stats.firstTry.accuracy))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private var weakDetail: String {
        if let spot = library.weakSpots.first {
            return "가장 약한 곳: \(spot.skill.title) \(Part5Format.percent(spot.tally.accuracy))"
        }
        let measured = library.stats.bySkill.values.contains { $0.count >= Part5Analysis.minimumAttempts }
        return measured ? "약한 곳 없음 · 세부 유형별 정답률 보기" : "세부 유형별 정답률과 약한 곳 찾기"
    }

    private func statColumn(value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: 행

    private func modeRow(icon: String, tint: Color, title: String, detail: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(tint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func typeRow(_ type: Part5Type) -> some View {
        let tally = library.stats.byType[type]
        let total = library.typeCounts[type] ?? 0
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(type.title)
                Text(type.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                if let tally, tally.count > 0 {
                    Text(Part5Format.percent(tally.accuracy))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(accuracyColor(tally.accuracy))
                    Text("\(tally.count)/\(total) · \(Part5Format.seconds(tally.averageSeconds))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else {
                    Text("\(total)문제")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func accuracyColor(_ accuracy: Double?) -> Color {
        guard let accuracy else { return .secondary }
        if accuracy >= 0.85 { return .green }
        if accuracy >= 0.65 { return .primary }
        return .red
    }

    private func testRow(_ outcome: Part5TestOutcome) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(outcome.takenAt.formatted(.dateTime.month().day().hour().minute()))
                Text(Part5Format.seconds(outcome.seconds))
                    .font(.caption)
                    .foregroundStyle(outcome.seconds > Part5TestView.timeLimit ? Color.orange : Color.secondary)
            }
            Spacer()
            Text("\(outcome.correct)/\(outcome.total)")
                .font(.headline.monospacedDigit())
        }
    }

    // MARK: 화면 이동

    @ViewBuilder
    private func destination(_ route: Part5Route) -> some View {
        switch route {
        case .session(let kind):
            Part5SessionView(kind: kind)
        case .test:
            Part5TestView()
        case .testResult(let outcome):
            Part5TestResultView(outcome: outcome)
        case .analysis:
            Part5AnalysisView()
        case .question(let id, let chosen):
            if let question = library.bank.question(id) {
                ScrollView {
                    Part5QuestionCard(question: question, selected: chosen, revealed: true)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 16)
                }
                .navigationTitle(question.type.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.hidden, for: .tabBar)
            }
        }
    }

    #if DEBUG
    /// -part5Route practice|test|review|<유형> : Part 5 탭에서 바로 그 화면을 연다 (시뮬레이터 확인용)
    private func openDebugRoute() {
        guard path.isEmpty, let value = UserDefaults.standard.string(forKey: "part5Route"), !value.isEmpty else { return }
        switch value {
        case "practice": path = [.session(.practice(nil))]
        case "test": path = [.test]
        case "review": path = [.session(.review)]
        case "analysis": path = [.analysis]
        default:
            if let type = Part5Type(rawValue: value) { path = [.session(.practice(type))] }
        }
    }
    #endif
}
