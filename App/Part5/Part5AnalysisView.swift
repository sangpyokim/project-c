import SwiftUI
import ToeicKit

/// 약점 분석: 세부 유형별 정답률, 약한 곳과 풀이 요령, 또 틀린 문제, 아직 못 맞힌 어휘
struct Part5AnalysisView: View {
    @State private var library = Part5Library.shared
    /// 화면을 열 때 한 번 만든다 (또 틀린 문제·최근 정답률 계산용, 문제마다 한 줄)
    @State private var summaries: [Part5QuestionSummary]?

    var body: some View {
        List {
            Section {
                summary
            }
            weakSection
            ForEach(Part5Type.allCases, id: \.self) { type in
                skillSection(type)
            }
            if let summaries {
                missesSection(summaries)
                vocabSection(summaries)
            }
        }
        .navigationTitle("약점 분석")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task {
            guard summaries == nil else { return }
            let start = Perf.now()
            summaries = library.questionSummaries()
            Perf.log("part5.analysis.summaries \(summaries?.count ?? 0)문제 \(Perf.ms(since: start))ms")
            FrameProbe.log("part5.analysis", since: start)
        }
    }

    // MARK: 요약

    private var summary: some View {
        let overall = library.stats.firstTry
        let recent = summaries.map { Part5Analysis.recentFirstTries($0) }
        let seconds = overall.averageSeconds
        return HStack(spacing: 0) {
            column(value: Part5Format.percent(overall.accuracy), label: "처음 푼 정답률")
            Divider().frame(height: 36)
            column(
                value: Part5Format.percent(recent?.accuracy),
                label: recent.map { "최근 \($0.count)문제" } ?? "최근",
                detail: trend(recent: recent?.accuracy, overall: overall.accuracy))
            Divider().frame(height: 36)
            column(
                value: Part5Format.seconds(seconds), label: "문제당 시간",
                valueColor: (seconds ?? 0) > Part5Analysis.targetSeconds ? .orange : .primary,
                detail: Text("목표 \(Int(Part5Analysis.targetSeconds))초").foregroundStyle(.secondary))
        }
        .padding(.vertical, 4)
    }

    private func column(value: String, label: String, valueColor: Color = .primary, detail: Text? = nil) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            if let detail {
                detail.font(.caption2)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// 최근 정답률이 전체보다 3%p 넘게 오르거나 내렸으면 표시한다.
    private func trend(recent: Double?, overall: Double?) -> Text? {
        guard let recent, let overall else { return nil }
        let diff = Int(((recent - overall) * 100).rounded())
        if diff > 3 { return Text("▲ \(diff)%p").foregroundStyle(.green) }
        if diff < -3 { return Text("▼ \(-diff)%p").foregroundStyle(.red) }
        return Text("비슷함").foregroundStyle(.secondary)
    }

    // MARK: 약한 곳

    @ViewBuilder
    private var weakSection: some View {
        let spots = library.weakSpots
        Section {
            if spots.isEmpty {
                Text(emptyWeakMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                ForEach(Array(spots.enumerated()), id: \.element.id) { rank, spot in
                    weakRow(rank: rank + 1, spot: spot)
                }
                if spots.count > 1 {
                    NavigationLink(value: Part5Route.session(.skills(spots.map(\.skill)))) {
                        Label("약한 곳 섞어서 연습", systemImage: "scope")
                    }
                }
            }
        } header: {
            Text("약한 곳")
        } footer: {
            Text("세부 유형마다 \(Part5Analysis.minimumAttempts)문제 이상 푼 것 중, 문제마다 처음 풀었을 때 정답률이 낮은 순서입니다. 90% 이상이면 약점으로 치지 않습니다.")
        }
    }

    private var emptyWeakMessage: String {
        let measured = library.stats.bySkill.values.filter { $0.count >= Part5Analysis.minimumAttempts }.count
        if measured == 0 {
            return "아직 기록이 부족합니다. 세부 유형마다 \(Part5Analysis.minimumAttempts)문제 이상 풀면 약한 곳을 찾아 줍니다. 연습이나 실전을 더 풀어 보세요."
        }
        return "약한 곳이 없습니다. 충분히 푼 세부 유형 \(measured)개 모두 정답률 90% 이상입니다."
    }

    private func weakRow(rank: Int, spot: Part5WeakSpot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(rank)")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(spot.skill.title)
                        .font(.headline)
                    Text("\(spot.skill.type.title) · \(spot.tally.count)문제 중 \(spot.tally.correct)개 맞힘 · 평균 \(Part5Format.seconds(spot.tally.averageSeconds))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(Part5Format.percent(spot.tally.accuracy))
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Self.color(spot.tally.accuracy))
            }
            Label(spot.skill.tip, systemImage: "lightbulb")
                .font(.footnote)
                .foregroundStyle(.secondary)
            NavigationLink(value: Part5Route.session(.skills([spot.skill]))) {
                Text("\(spot.skill.title)만 연습하기")
                    .font(.subheadline.weight(.semibold))
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: 세부 유형별

    private func skillSection(_ type: Part5Type) -> some View {
        let typeTally = library.stats.byType[type]
        return Section {
            ForEach(Part5Skill.skills(of: type), id: \.self) { skill in
                NavigationLink(value: Part5Route.session(.skills([skill]))) {
                    skillRow(skill)
                }
            }
        } header: {
            HStack {
                Text(type.title)
                Spacer()
                if let typeTally, typeTally.count > 0 {
                    Text("\(Part5Format.percent(typeTally.accuracy)) · \(Part5Format.seconds(typeTally.averageSeconds))")
                        .monospacedDigit()
                }
            }
        }
    }

    private func skillRow(_ skill: Part5Skill) -> some View {
        let tally = library.stats.bySkill[skill]
        let total = library.skillCounts[skill] ?? 0
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(skill.title)
                Group {
                    if let tally, tally.count > 0 {
                        Text("\(tally.count)/\(total)문제 · 평균 \(Part5Format.seconds(tally.averageSeconds))")
                            .foregroundStyle((tally.averageSeconds ?? 0) > Part5Analysis.targetSeconds ? Color.orange : Color.secondary)
                    } else {
                        Text("아직 안 풂 · \(total)문제").foregroundStyle(.secondary)
                    }
                }
                .font(.caption.monospacedDigit())
            }
            Spacer(minLength: 8)
            if let tally, tally.count > 0 {
                // 적게 푼 유형은 아직 판단하기 이르므로 회색으로 보여준다.
                let measured = tally.count >= Part5Analysis.minimumAttempts
                AccuracyBar(value: tally.accuracy ?? 0, color: measured ? Self.color(tally.accuracy) : Color(.systemGray3))
                Text(Part5Format.percent(tally.accuracy))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(measured ? Self.color(tally.accuracy) : Color.secondary)
                    .frame(minWidth: 42, alignment: .trailing)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// 문장 맨 앞이라 대문자로 시작한 보기(Thrifty)를 단어 목록에서는 소문자로 보여준다.
    static func headword(_ text: String) -> String {
        guard let first = text.first, first.isUppercase, text.dropFirst().allSatisfy({ !$0.isUppercase }) else { return text }
        return first.lowercased() + text.dropFirst()
    }

    static func color(_ accuracy: Double?) -> Color {
        guard let accuracy else { return .secondary }
        if accuracy >= Part5Analysis.strongAccuracy { return .green }
        if accuracy >= 0.7 { return .primary }
        return .red
    }

    // MARK: 또 틀린 문제·못 맞힌 어휘

    @ViewBuilder
    private func missesSection(_ summaries: [Part5QuestionSummary]) -> some View {
        let ids = Part5Analysis.repeatedMisses(summaries, limit: 10)
        if !ids.isEmpty {
            let wrongCounts = Dictionary(summaries.map { ($0.questionId, $0.wrongCount) }, uniquingKeysWith: { first, _ in first })
            Section {
                ForEach(ids, id: \.self) { id in
                    if let question = library.bank.question(id) {
                        NavigationLink(value: Part5Route.question(id: id, chosen: nil)) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(question.listSentence)
                                    .font(.subheadline)
                                    .lineLimit(2)
                                Text("\(wrongCounts[id] ?? 0)번 틀림 · \(question.skill?.title ?? question.type.title) · 정답 \(question.answerText)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } header: {
                Text("또 틀린 문제")
            } footer: {
                Text("두 번 이상 틀린 문제입니다. 눌러서 해설을 다시 보세요.")
            }
        }
    }

    @ViewBuilder
    private func vocabSection(_ summaries: [Part5QuestionSummary]) -> some View {
        let ids = Part5Analysis.unresolvedMisses(summaries, type: .vocab, limit: 30)
        if !ids.isEmpty {
            Section {
                ForEach(ids, id: \.self) { id in
                    if let question = library.bank.question(id) {
                        NavigationLink(value: Part5Route.question(id: id, chosen: nil)) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(Self.headword(question.answerText))
                                    .font(.body.weight(.semibold))
                                Text(question.notes[question.answer])
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            } header: {
                Text("아직 못 맞힌 어휘 \(ids.count)개")
            } footer: {
                Text("어휘 문제에서 마지막으로 틀린 정답 단어입니다. 다시 맞히면 목록에서 빠집니다.")
            }
        }
    }
}

/// 정답률 막대 (폭이 정해져 있어서 GeometryReader 없이 그린다)
private struct AccuracyBar: View {
    static let width: CGFloat = 56
    let value: Double
    let color: Color

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Color(.systemFill))
            Capsule().fill(color == .primary ? Color.accentColor : color)
                .frame(width: Self.width * min(max(value, 0), 1))
        }
        .frame(width: Self.width, height: 6)
        .accessibilityHidden(true)
    }
}
