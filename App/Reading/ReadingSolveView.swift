import SwiftUI
import ToeicKit

enum ReadingPhase: Equatable {
    /// 푸는 중
    case solving
    /// 채점 직후: 틀린 문제(문제 순서 번호)의 근거 문장을 지문에서 찾는 중
    case finding(Int)
    /// 정답·근거·해설을 보여주는 중
    case revealed
}

/// 지문 세트 하나를 푸는 화면: 위는 지문, 아래는 문제 창.
/// 연습·실전·지난 문제 보기가 같이 쓴다(채점과 기록은 바깥에서 한다).
struct ReadingSolveView: View {
    let set: ReadingSet
    @Binding var questionIndex: Int
    let chosen: [Int?]
    let phase: ReadingPhase
    var showsKo = false
    /// 문제 ID → 근거 문장을 찾았는지 (채점 뒤에 알려 준다)
    var evidenceResults: [String: ReadingEvidenceResult] = [:]
    /// 문제 ID → 근거 찾기에서 잘못 누른 곳
    var missedRefs: [String: ReadingRef] = [:]
    var onSelect: ((Int) -> Void)? = nil
    var onTapUnit: ((ReadingRef) -> Void)? = nil
    var onSkipFinding: (() -> Void)? = nil

    @State private var passageIndex = 0
    @State private var detent = Detent.medium
    @State private var scrollTarget: ReadingBlockID?
    @State private var scrollTick = 0
    @GestureState private var drag: CGFloat = 0

    private enum Detent: CGFloat, CaseIterable {
        case small = 0.3, medium = 0.48, large = 0.72
    }

    private var question: ReadingQuestion { self.set.questions[min(questionIndex, self.set.questions.count - 1)] }
    private var revealed: Bool { phase == .revealed }
    private var finding: Bool {
        if case .finding = phase { return true }
        return false
    }

    var body: some View {
        GeometryReader { proxy in
            let total = proxy.size.height
            let panel = min(max(total * detent.rawValue - drag, total * 0.22), total * 0.8)
            VStack(spacing: 0) {
                passageArea
                    .frame(height: max(total - panel, 0))
                panelArea(total: total)
                    .frame(height: panel)
            }
        }
        .background(Color(.systemGroupedBackground))
        .onChange(of: questionIndex) { focus() }
        .onChange(of: phase) { focus() }
        .onAppear { focus() }
    }

    // MARK: 지문

    private var passageArea: some View {
        VStack(spacing: 0) {
            if set.passages.count > 1 {
                Picker("지문", selection: $passageIndex) {
                    ForEach(set.passages.indices, id: \.self) { index in
                        Text("\(index + 1) \(set.passages[index].kind?.title ?? "지문")").tag(index)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            ScrollViewReader { reader in
                ScrollView {
                    passageCard(passageIndex)
                        .padding(.horizontal, 12)
                        .padding(.top, set.passages.count > 1 ? 2 : 10)
                        .padding(.bottom, 16)
                }
                .onChange(of: scrollTick) { scroll(reader) }
                .onAppear { scroll(reader) }
            }
            // 다른 지문으로 바꾸면 맨 위부터 보이게 스크롤 위치를 새로 잡는다.
            .id(passageIndex)
        }
    }

    private func passageCard(_ index: Int) -> some View {
        let passage = set.passages[min(index, set.passages.count - 1)]
        return VStack(alignment: .leading, spacing: 12) {
            Text(passage.kind?.title ?? "지문")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ReadingPassageView(
                passage: passage, passageIndex: index, display: display,
                onTapBlank: selectBlank, onTapUnit: onTapUnit)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var display: ReadingPassageDisplay {
        var display = ReadingPassageDisplay()
        display.showsKo = showsKo && revealed
        display.unitsTappable = finding
        if revealed {
            display.highlighted = Set(question.evidence)
            if let missed = missedRefs[question.id] { display.missed = [missed] }
        }
        if let mark = markedQuote { display.marked = [mark.ref: mark.text] }
        if set.part == .part6 {
            display.blanksTappable = phase == .solving
            display.selectedBlank = question.blank
            for (index, item) in set.questions.enumerated() {
                guard let blank = item.blank else { continue }
                let choice = chosen.indices.contains(index) ? chosen[index] : nil
                if revealed {
                    display.blanks[blank] = .graded(answer: item.answerText, chosen: choice.map { item.choices[$0] }, correct: item.isCorrect(choice))
                } else if let choice {
                    display.blanks[blank] = .chosen(item.choices[choice])
                } else {
                    display.blanks[blank] = .empty
                }
            }
        }
        return display
    }

    /// 동의어·의도 파악 문제는 질문이 가리키는 말을 지문에 표시한다.
    /// (시험지의 "몇째 줄"은 휴대폰 화면의 줄과 맞지 않아서, 줄 번호 대신 표시로 알려 준다.)
    private var markedQuote: (ref: ReadingRef, text: String)? {
        guard question.skill == .synonym || question.skill == .intent, let text = question.quotedText,
              let ref = self.set.locate(text, preferring: question.evidence) else { return nil }
        return (ref, text)
    }

    private func selectBlank(_ number: Int) {
        guard phase == .solving, let index = set.questions.firstIndex(where: { $0.blank == number }) else { return }
        questionIndex = index
    }

    /// 지금 문제와 관계있는 곳(Part 6 빈칸, 채점 뒤에는 근거 문장)이 보이게 지문을 옮긴다.
    private func focus() {
        var target: ReadingRef?
        if set.part == .part6, let blank = question.blank {
            target = blankRef(blank)
        } else if revealed {
            target = question.evidence.first
        } else if let mark = markedQuote {
            target = mark.ref
        }
        guard let target else { return }
        if target.p != passageIndex { passageIndex = target.p }
        scrollTarget = ReadingBlockID(passage: target.p, block: target.b)
        scrollTick += 1
    }

    private func blankRef(_ number: Int) -> ReadingRef? {
        for (b, block) in set.passages[0].blocks.enumerated() {
            for (u, unit) in block.units.enumerated() where ReadingText.blanks(in: unit.text ?? "").contains(number) {
                return ReadingRef(p: 0, b: b, u: u)
            }
        }
        return nil
    }

    private func scroll(_ reader: ScrollViewProxy) {
        guard let target = scrollTarget, target.passage == passageIndex else { return }
        withAnimation(.easeInOut(duration: 0.25)) {
            reader.scrollTo(target, anchor: .center)
        }
    }

    // MARK: 문제 창

    private func panelArea(total: CGFloat) -> some View {
        VStack(spacing: 0) {
            handle(total: total)
            chips
            Divider()
            ScrollView {
                questionContent
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
            }
            .id(question.id)
        }
        .background(Color(.systemBackground))
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 16, topTrailingRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.08), radius: 6, y: -2)
    }

    /// 문제 창 높이를 바꾸는 손잡이: 끌거나 눌러서 세 단계로 바꾼다.
    private func handle(total: CGFloat) -> some View {
        Capsule()
            .fill(Color(.tertiaryLabel))
            .frame(width: 38, height: 5)
            .frame(maxWidth: .infinity)
            .frame(height: 22)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 4)
                    .updating($drag) { value, state, _ in state = value.translation.height }
                    .onEnded { value in
                        let fraction = detent.rawValue - value.predictedEndTranslation.height / max(total, 1)
                        detent = Detent.allCases.min { abs($0.rawValue - fraction) < abs($1.rawValue - fraction) } ?? .medium
                    }
            )
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.2)) {
                    detent = detent == .large ? .small : (detent == .small ? .medium : .large)
                }
            }
            .accessibilityLabel("문제 창 크기")
            .accessibilityHint("누르면 문제 창 높이가 바뀝니다")
            .accessibilityAddTraits(.isButton)
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(set.questions.indices, id: \.self) { index in
                    chip(index)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
        .disabled(finding)
    }

    private func chip(_ index: Int) -> some View {
        let item = set.questions[index]
        let choice = chosen.indices.contains(index) ? chosen[index] : nil
        let current = index == questionIndex
        var fill = Color(.secondarySystemBackground)
        var text = Color.primary
        if revealed {
            fill = item.isCorrect(choice) ? Color.green.opacity(0.2) : Color.red.opacity(0.2)
        } else if choice != nil {
            fill = Color.accentColor.opacity(0.18)
            text = .accentColor
        }
        let label = set.part == .part6 ? "빈칸 \(item.blank ?? index + 1)" : "\(index + 1)번"
        return Button {
            questionIndex = index
        } label: {
            Text("\(item.blank ?? index + 1)")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(text)
                .frame(width: 36, height: 36)
                .background(fill, in: Circle())
                .overlay { Circle().strokeBorder(current ? Color.accentColor : .clear, lineWidth: 2) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(chipState(item, choice))
        .accessibilityAddTraits(current ? .isSelected : [])
    }

    private func chipState(_ item: ReadingQuestion, _ choice: Int?) -> String {
        if revealed { return item.isCorrect(choice) ? "정답" : "오답" }
        return choice == nil ? "안 풂" : "풂"
    }

    // MARK: 문제

    private var questionContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text(set.part == .part6 ? "빈칸 \(question.blank ?? questionIndex + 1)" : "\(questionIndex + 1)번")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                // 유형은 풀이 방법을 알려 주는 셈이라 채점한 뒤에만 보여준다.
                if revealed, let skill = question.skill {
                    Text(skill.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                }
            }
            if let stem = question.stem {
                VStack(alignment: .leading, spacing: 4) {
                    Text(stem)
                        .font(.body.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    if revealed, let ko = question.stemKo {
                        Text(ko)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if finding { findingPrompt }
            VStack(spacing: 8) {
                ForEach(question.choices.indices, id: \.self) { index in
                    choiceButton(index)
                }
            }
            if revealed { explanation }
        }
    }

    private var findingPrompt: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("이 문제를 틀렸습니다", systemImage: "xmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.red)
            Text("정답을 보기 전에, 지문에서 근거가 되는 문장을 찾아 눌러 보세요.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Button("건너뛰기") { onSkipFinding?() }
                .font(.callout)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func choiceButton(_ index: Int) -> some View {
        let selected = chosen.indices.contains(questionIndex) ? chosen[questionIndex] : nil
        let isAnswer = revealed && index == question.answer
        let isSelected = index == selected
        // 근거를 찾는 동안에는 정답은 숨기고 틀린 보기만 표시한다.
        let isWrong = (revealed || finding) && isSelected && index != question.answer
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button {
            onSelect?(index)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("(\(ReadingQuestion.letters[index]))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 28, alignment: .leading)
                VStack(alignment: .leading, spacing: 3) {
                    Text(question.choices[index])
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.primary)
                    if revealed {
                        Text(question.choicesKo[index])
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if isAnswer {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                } else if isWrong {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
            .background(choiceFill(isAnswer: isAnswer, isWrong: isWrong, isSelected: isSelected), in: shape)
            .overlay { shape.strokeBorder(choiceStroke(isAnswer: isAnswer, isWrong: isWrong, isSelected: isSelected), lineWidth: 1.5) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(phase == .solving && onSelect != nil)
        .accessibilityLabel("\(ReadingQuestion.letters[index]), \(question.choices[index])")
        .accessibilityValue(isAnswer ? (isSelected ? "정답, 고른 보기" : "정답") : (isWrong ? "오답, 고른 보기" : ""))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func choiceFill(isAnswer: Bool, isWrong: Bool, isSelected: Bool) -> Color {
        if isAnswer { return Color.green.opacity(0.14) }
        if isWrong { return Color.red.opacity(0.12) }
        if isSelected && !revealed { return Color.accentColor.opacity(0.14) }
        return Color(.secondarySystemBackground)
    }

    private func choiceStroke(isAnswer: Bool, isWrong: Bool, isSelected: Bool) -> Color {
        if isAnswer { return .green }
        if isWrong { return .red }
        if isSelected && !revealed { return .accentColor }
        return .clear
    }

    // MARK: 해설

    private var explanation: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let result = evidenceResults[question.id] {
                Label(
                    result == .found
                        ? "근거 문장은 찾았습니다. 해석이나 바꿔 쓴 표현에서 놓친 곳을 확인하세요."
                        : "근거 문장을 못 찾았습니다. 노란색으로 표시한 곳이 근거입니다.",
                    systemImage: result == .found ? "scope" : "magnifyingglass")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(result == .found ? Color.orange : Color.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !question.explanation.isEmpty {
                block("해설") {
                    Text(question.explanation)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !question.paraphrases.isEmpty {
                block("바꿔 쓴 표현") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(question.paraphrases, id: \.self) { item in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(item.from) → \(item.to)")
                                    .font(.callout.weight(.medium))
                                Text(item.ko)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            if !question.evidence.isEmpty {
                Text("지문에 노란색으로 표시한 곳이 이 문제의 근거입니다.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func block<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            content()
        }
    }
}
