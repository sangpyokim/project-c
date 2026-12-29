import SwiftUI
import ToeicKit

/// Part 6·7 첫 화면: 오늘 기록, 풀기 방식, 유형별 정답률, 실전 기록
struct ReadingHomeView: View {
    let part: ReadingPart
    /// 토익 탭의 내비게이션 경로 (스택과 파트 선택 막대는 ToeicTabView에 있다)
    @Binding var path: NavigationPath

    @State private var library = ReadingLibrary.shared
    #if DEBUG
    @State private var openedDebugRoute = false
    #endif
    @AppStorage("readingFindEvidence") private var findsEvidence = true

    var body: some View {
        content
            .task {
                await library.loadIfNeeded()
                #if DEBUG
                guard !Task.isCancelled, library.state == .ready else { return }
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
            ContentUnavailableView("\(part.title)을 열 수 없습니다", systemImage: "exclamationmark.triangle", description: Text(message))
        case .ready:
            if (library.setCounts[part] ?? 0) == 0 {
                ContentUnavailableView("지문이 없습니다", systemImage: "tray")
            } else {
                list
            }
        }
    }

    private var stats: ReadingStats { library.stats[part] ?? ReadingStats() }

    private var list: some View {
        List {
            Section {
                todaySummary
                NavigationLink(value: ReadingRoute.analysis(part)) {
                    modeRow(icon: "chart.bar.xaxis", tint: .purple, title: "약점 분석", detail: weakDetail)
                }
            }

            Section("풀기") {
                NavigationLink(value: ReadingRoute.session(part: part, filter: .all, title: "연습")) {
                    modeRow(icon: "pencil", tint: .blue, title: "연습", detail: "지문 하나씩 풀고 근거와 해설 보기")
                }
                if let count = library.advancedCounts[part], count > 0 {
                    NavigationLink(value: ReadingRoute.session(part: part, filter: ReadingFilter(advancedOnly: true), title: "고난도 연습")) {
                        modeRow(icon: "mountain.2", tint: .indigo, title: "고난도 연습",
                                detail: part == .part6 ? "문맥과 시점으로 빈칸 채우기 · \(count)문제" : "추론과 지문 간 단서 연결하기 · \(count)문제")
                    }
                }
                ForEach(ReadingTestPlan.plans(for: part)) { plan in
                    NavigationLink(value: ReadingRoute.test(planId: plan.id)) {
                        modeRow(icon: "timer", tint: .orange, title: plan.title, detail: plan.detail)
                    }
                }
                if let weak = library.weakSpots(part).first {
                    NavigationLink(value: ReadingRoute.session(
                        part: part, filter: ReadingFilter(skills: Set(library.weakSpots(part).map(\.skill))), title: "약점 집중 연습")) {
                        modeRow(icon: "scope", tint: .pink, title: "약점 집중 연습",
                                detail: "\(weak.skill.title) 등 약한 유형이 든 지문부터")
                    }
                }
                let wrong = library.unresolvedCount[part] ?? 0
                NavigationLink(value: ReadingRoute.wrongList(part)) {
                    modeRow(icon: "arrow.counterclockwise", tint: .red, title: "틀린 문제 다시 보기",
                            detail: wrong > 0 ? "아직 못 맞힌 문제 \(wrong)개" : "틀린 문제가 없습니다")
                }
                .disabled(wrong == 0)
                if part == .part7 {
                    NavigationLink(value: ReadingRoute.expressions) {
                        modeRow(icon: "arrow.left.arrow.right", tint: .teal, title: "바꿔 쓴 표현",
                                detail: "푼 문제에서 지문 표현이 보기에서 어떻게 바뀌었는지")
                    }
                }
            }

            if part == .part7 {
                Section("지문 수별 풀기") {
                    ForEach(ReadingLayout.allCases, id: \.self) { layout in
                        if (library.layoutCounts[layout] ?? 0) > 0 {
                            NavigationLink(value: ReadingRoute.session(part: part, filter: ReadingFilter(layout: layout), title: layout.title)) {
                                tallyRow(title: layout.title, detail: "\(library.layoutCounts[layout] ?? 0)세트", tally: stats.byLayout[layout])
                            }
                        }
                    }
                }
            }

            Section {
                ForEach(ReadingSkill.skills(of: part), id: \.self) { skill in
                    NavigationLink(value: ReadingRoute.session(part: part, filter: ReadingFilter(skills: [skill]), title: skill.title)) {
                        tallyRow(title: skill.title, detail: skill.detail, tally: stats.bySkill[skill],
                                 total: library.skillCounts[skill] ?? 0)
                    }
                    .disabled((library.skillCounts[skill] ?? 0) == 0)
                }
            } header: {
                Text("유형별 풀기")
            } footer: {
                Text("그 유형의 문제가 든 지문을 냅니다. 정답률과 시간은 문제마다 처음 풀었을 때 기준입니다.")
            }

            if part == .part7 {
                Section {
                    Toggle("틀리면 근거 문장 찾기", isOn: $findsEvidence)
                } footer: {
                    Text("연습에서 틀린 문제는 정답을 보기 전에 지문에서 근거 문장을 눌러 봅니다. 근거를 못 찾아서 틀렸는지, 찾고도 틀렸는지 약점 분석에 나옵니다.")
                }
            }

            let tests = library.recentTests.filter { $0.part == part }
            if !tests.isEmpty {
                Section("실전 기록") {
                    ForEach(tests) { outcome in
                        NavigationLink(value: ReadingRoute.testResult(outcome)) {
                            testRow(outcome)
                        }
                    }
                }
            }
        }
    }

    // MARK: 오늘

    private var todaySummary: some View {
        let today = library.today[part] ?? Part5Tally()
        let total = library.setCounts[part] ?? 0
        let seen = min(stats.seenSets, total)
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
                Text("지문 \(total)세트 중 \(seen)세트 풂 · 처음 푼 정답률 \(Part5Format.percent(stats.firstTry.accuracy))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private var weakDetail: String {
        if let spot = library.weakSpots(part).first {
            return "가장 약한 곳: \(spot.skill.title) \(Part5Format.percent(spot.tally.accuracy))"
        }
        return "유형별 정답률과 약한 곳 찾기"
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

    private func tallyRow(title: String, detail: String, tally: Part5Tally?, total: Int? = nil) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                if let tally, tally.count > 0 {
                    Text(Part5Format.percent(tally.accuracy))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(ReadingStyle.accuracyColor(tally.accuracy))
                    Text(total.map { "\(tally.count)/\($0)문제" } ?? "\(tally.count)문제")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else if let total {
                    Text("\(total)문제")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func testRow(_ outcome: ReadingTestOutcome) -> some View {
        let over = outcome.plan.map { outcome.seconds > $0.timeLimit } ?? false
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(outcome.takenAt.formatted(.dateTime.month().day().hour().minute()))
                Text("\(outcome.plan?.title ?? "실전") · \(Part5Format.seconds(outcome.seconds))")
                    .font(.caption)
                    .foregroundStyle(over ? Color.orange : Color.secondary)
            }
            Spacer()
            Text("\(outcome.correct)/\(outcome.total)")
                .font(.headline.monospacedDigit())
        }
    }

    // MARK: 화면 이동

    @ViewBuilder
    static func destination(_ route: ReadingRoute) -> some View {
        switch route {
        case .session(let part, let filter, let title):
            ReadingSessionView(part: part, filter: filter, title: title)
        case .test(let planId):
            if let plan = ReadingTestPlan.plan(id: planId) { ReadingTestView(plan: plan) }
        case .testResult(let outcome):
            ReadingTestResultView(outcome: outcome)
        case .analysis(let part):
            ReadingAnalysisView(part: part)
        case .review(let setId, let chosen, let focus):
            ReadingReviewView(setId: setId, chosen: chosen, focus: focus)
        case .wrongList(let part):
            ReadingWrongListView(part: part)
        case .expressions:
            ReadingExpressionsView()
        }
    }

    #if DEBUG
    /// -readingRoute practice|advanced|test|full|analysis|wrong|expressions : 그 화면을 바로 연다 (시뮬레이터 확인용)
    private func openDebugRoute() {
        guard !openedDebugRoute, path.isEmpty, let value = UserDefaults.standard.string(forKey: "readingRoute"), !value.isEmpty else { return }
        let route: ReadingRoute?
        switch value {
        case "practice": route = .session(part: part, filter: .all, title: "연습")
        case "advanced": route = .session(part: part, filter: ReadingFilter(advancedOnly: true), title: "고난도 연습")
        case "test": route = ReadingTestPlan.plans(for: part).first.map { .test(planId: $0.id) }
        case "full": route = ReadingTestPlan.plans(for: part).last.map { .test(planId: $0.id) }
        case "analysis": route = .analysis(part)
        case "wrong": route = .wrongList(part)
        case "expressions": route = .expressions
        default:
            if let layout = ["double": ReadingLayout.double, "triple": .triple][value] {
                route = .session(part: part, filter: ReadingFilter(layout: layout), title: layout.title)
            } else if let skill = ReadingSkill(rawValue: value) {
                route = .session(part: part, filter: ReadingFilter(skills: [skill]), title: skill.title)
            } else {
                route = nil
            }
        }
        if let route {
            openedDebugRoute = true
            path.append(route)
        }
    }
    #endif
}

enum ReadingStyle {
    static func accuracyColor(_ accuracy: Double?) -> Color {
        guard let accuracy else { return .secondary }
        if accuracy >= 0.85 { return .green }
        if accuracy >= 0.65 { return .primary }
        return .red
    }
}
