import SwiftUI
import ToeicKit

/// Part 6·7 약점 분석: 약한 유형, 틀린 이유(근거를 못 찾았는지), 유형·지문 종류별 정답률과 시간
struct ReadingAnalysisView: View {
    let part: ReadingPart
    @State private var library = ReadingLibrary.shared

    private var stats: ReadingStats { library.stats[part] ?? ReadingStats() }
    private var target: Double { part.targetSecondsPerQuestion }

    var body: some View {
        List {
            Section {
                HStack(spacing: 0) {
                    statColumn(value: Part5Format.percent(stats.firstTry.accuracy), label: "처음 푼 정답률")
                    Divider().frame(height: 36)
                    statColumn(value: Part5Format.seconds(stats.firstTry.averageSeconds), label: "문제당 시간",
                               warning: (stats.firstTry.averageSeconds ?? 0) > target)
                    Divider().frame(height: 36)
                    statColumn(value: "\(stats.seenQuestions)", label: "푼 문제")
                }
                .padding(.vertical, 4)
            } footer: {
                Text("목표는 문제당 \(Part5Format.seconds(target))입니다 (\(part == .part6 ? "16문제 8분" : "54문제 55분")). 문제당 시간은 지문을 푼 시간을 문제 수로 나눈 값입니다.")
            }

            Section {
                let spots = library.weakSpots(part)
                if spots.isEmpty {
                    Text(stats.bySkill.values.contains { $0.count >= ReadingAnalysis.minimumAttempts }
                         ? "약한 유형이 없습니다. 정답률이 90% 아래인 유형이 생기면 여기에 나옵니다."
                         : "유형마다 \(ReadingAnalysis.minimumAttempts)문제 넘게 풀면 약한 유형이 여기에 나옵니다.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(spots) { spot in
                        weakSpotRow(spot)
                    }
                }
            } header: {
                Text("약한 곳")
            }

            if part == .part7, stats.evidenceFound + stats.evidenceMissed > 0 {
                Section {
                    reasonRow(title: "근거 문장을 못 찾음", count: stats.evidenceMissed, tint: .red,
                              advice: "질문의 핵심어(이름·날짜·숫자)를 먼저 잡고 지문에서 그 말이 나오는 곳을 찾는 연습이 필요합니다.")
                    reasonRow(title: "근거는 찾았는데 틀림", count: stats.evidenceFound, tint: .orange,
                              advice: "근거 문장의 해석과, 지문 표현을 보기에서 바꿔 쓴 말을 확인하세요. ‘바꿔 쓴 표현’ 모음이 도움이 됩니다.")
                } header: {
                    Text("틀린 이유")
                } footer: {
                    Text("연습에서 틀린 문제의 근거 문장을 찾아 본 결과입니다.")
                }
            }

            Section("유형별") {
                ForEach(ReadingSkill.skills(of: part), id: \.self) { skill in
                    tallyRow(title: skill.title, tally: stats.bySkill[skill])
                }
            }

            if part == .part7 {
                Section("지문 수별") {
                    ForEach(ReadingLayout.allCases, id: \.self) { layout in
                        tallyRow(title: layout.title, tally: stats.byLayout[layout])
                    }
                }
            }

            let kinds = PassageKind.allCases.filter { (stats.byKind[$0]?.count ?? 0) > 0 }
            if !kinds.isEmpty {
                Section("지문 종류별") {
                    ForEach(kinds, id: \.self) { kind in
                        tallyRow(title: kind.title, tally: stats.byKind[kind])
                    }
                }
            }
        }
        .navigationTitle("약점 분석")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func statColumn(value: String, label: String, warning: Bool = false) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(warning ? Color.orange : Color.primary)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func weakSpotRow(_ spot: ReadingWeakSpot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(spot.skill.title)
                    .font(.headline)
                Spacer()
                Text("\(Part5Format.percent(spot.tally.accuracy)) · \(spot.tally.correct)/\(spot.tally.count)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.red)
            }
            Text(spot.skill.tip)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            NavigationLink(value: ReadingRoute.session(part: part, filter: ReadingFilter(skills: [spot.skill]), title: spot.skill.title)) {
                Text("\(spot.skill.title) 문제가 든 지문 풀기")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Color.accentColor)
            }
        }
        .padding(.vertical, 4)
    }

    private func reasonRow(title: String, count: Int, tint: Color, advice: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text("\(count)문제")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(count > 0 ? tint : Color.secondary)
            }
            if count > 0 {
                Text(advice)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
    }

    private func tallyRow(title: String, tally: Part5Tally?) -> some View {
        HStack {
            Text(title)
            Spacer()
            if let tally, tally.count > 0 {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(Part5Format.percent(tally.accuracy)) · \(tally.correct)/\(tally.count)")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(ReadingStyle.accuracyColor(tally.accuracy))
                    Text(Part5Format.seconds(tally.averageSeconds))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle((tally.averageSeconds ?? 0) > target ? Color.orange : Color.secondary)
                }
            } else {
                Text("-")
                    .foregroundStyle(.tertiary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// 아직 못 맞힌 문제 목록. 누르면 그 지문을 정답·근거·해설과 함께 다시 본다.
struct ReadingWrongListView: View {
    let part: ReadingPart
    @State private var library = ReadingLibrary.shared

    var body: some View {
        let items = library.wrongQuestions(part)
        List {
            Section {
                ForEach(items) { item in
                    let index = item.set.questions.firstIndex { $0.id == item.question.id } ?? 0
                    NavigationLink(value: ReadingRoute.review(setId: item.set.id, chosen: library.lastChosen(in: item.set), focus: index)) {
                        row(item)
                    }
                }
            } footer: {
                Text("마지막으로 풀었을 때 틀린 문제입니다. 지문은 다시 풀면 답이 기억나기 쉬우므로, 여기서는 근거와 해설을 확인하고 같은 유형의 새 지문으로 연습하세요.")
            }
        }
        .overlay {
            if items.isEmpty { ContentUnavailableView("틀린 문제가 없습니다", systemImage: "checkmark.circle") }
        }
        .navigationTitle("틀린 문제")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ item: ReadingWrongItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(item.question.skill?.title ?? "문제")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                Text(ReadingFormat.kinds(item.set))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(item.question.stem ?? "빈칸 \(item.question.blank ?? 0): \(ReadingFormat.preview(item.set))")
                .font(.subheadline)
                .lineLimit(2)
            Group {
                if let chosen = item.chosen {
                    Text("\(item.question.choices[chosen]) → 정답 \(item.question.answerText)")
                } else {
                    Text("안 풂 · 정답 \(item.question.answerText)")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(2)
        }
        .padding(.vertical, 2)
    }
}

/// 바꿔 쓴 표현 모음: 푼 Part 7 문제에서 지문 표현이 정답 보기에서 어떻게 바뀌었는지.
struct ReadingExpressionsView: View {
    @State private var library = ReadingLibrary.shared
    /// 보기 쪽 표현을 가리고 떠올려 본다 (누르면 보인다)
    @State private var hidesAnswer = false
    @State private var shown = Set<String>()

    var body: some View {
        let items = library.expressions()
        let missed = items.filter(\.missed)
        let others = items.filter { !$0.missed }
        List {
            if !items.isEmpty {
                Section {
                    Toggle("보기 표현 가리기", isOn: $hidesAnswer)
                } footer: {
                    Text("가리면 지문 표현만 보입니다. 어떻게 바꿔 쓸지 떠올린 뒤 눌러서 확인하세요.")
                }
            }
            if !missed.isEmpty {
                Section("틀린 문제에서 나온 표현") {
                    ForEach(missed) { row($0) }
                }
            }
            if !others.isEmpty {
                Section("맞힌 문제에서 나온 표현") {
                    ForEach(others) { row($0) }
                }
            }
        }
        .overlay {
            if items.isEmpty {
                ContentUnavailableView("아직 표현이 없습니다", systemImage: "arrow.left.arrow.right",
                                       description: Text("Part 7 문제를 풀면 지문 표현을 바꿔 쓴 짝이 여기에 모입니다."))
            }
        }
        .navigationTitle("바꿔 쓴 표현")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: hidesAnswer) { shown = [] }
    }

    private func row(_ item: ReadingExpression) -> some View {
        let visible = !hidesAnswer || shown.contains(item.id)
        return Button {
            if hidesAnswer {
                if shown.contains(item.id) { shown.remove(item.id) } else { shown.insert(item.id) }
            }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.paraphrase.from)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.primary)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "arrow.turn.down.right")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(visible ? item.paraphrase.to : "눌러서 확인")
                        .font(.callout)
                        .foregroundStyle(visible ? Color.accentColor : Color.secondary)
                }
                Text(item.paraphrase.ko)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(visible ? "\(item.paraphrase.from), \(item.paraphrase.to), \(item.paraphrase.ko)" : "\(item.paraphrase.from), 눌러서 확인")
    }
}
