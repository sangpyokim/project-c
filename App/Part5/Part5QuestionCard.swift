import SwiftUI
import ToeicKit

/// 문제 한 개: 문장, 보기 4개, (채점 뒤) 보기별 설명·해석·해설.
/// 웹뷰 없이 기본 글자와 버튼만 쓴다.
struct Part5QuestionCard: View {
    let question: Part5Question
    var number: Int? = nil
    /// 고른 보기
    let selected: Int?
    /// 정답·해설을 보여줄지
    let revealed: Bool
    /// nil이면 보기를 누를 수 없다(지난 문제 보기)
    var onSelect: ((Int) -> Void)? = nil
    /// 채점 전에도 유형(어휘, 품사 …)을 보여줄지. 실전에서는 실제 시험처럼 숨긴다.
    var showsTypeBeforeReveal = true

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 8) {
                if let number {
                    Text("\(number)번")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                if revealed || showsTypeBeforeReveal {
                    // 세부 유형(부사 자리 등)은 답을 알려 주는 셈이라 채점한 뒤에만 보여준다.
                    Text(revealed ? question.skill.map { "\(question.type.title) · \($0.title)" } ?? question.type.title : question.type.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                }
            }

            Text(sentence)
                .font(.title3)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(accessibilitySentence)

            VStack(spacing: 10) {
                ForEach(0..<question.choices.count, id: \.self) { index in
                    choiceButton(index)
                }
            }

            if revealed {
                explanation
            }
        }
    }

    // MARK: 문장

    private var sentence: AttributedString {
        let parts = question.parts
        var blank: AttributedString
        if revealed {
            blank = AttributedString(question.answerText)
            blank.font = Font.title3.weight(.semibold)
            blank.foregroundColor = Color.green
            blank.underlineStyle = .single
        } else if let selected {
            blank = AttributedString(question.choices[selected])
            blank.font = Font.title3.weight(.semibold)
            blank.foregroundColor = Color.accentColor
            blank.underlineStyle = .single
        } else {
            blank = AttributedString("________")
            blank.foregroundColor = Color.secondary
        }
        return AttributedString(parts.before) + blank + AttributedString(parts.after)
    }

    private var accessibilitySentence: String {
        let parts = question.parts
        let middle = revealed ? question.answerText : selected.map { question.choices[$0] } ?? "빈칸"
        return parts.before + middle + parts.after
    }

    // MARK: 보기

    private func choiceButton(_ index: Int) -> some View {
        let isAnswer = index == question.answer
        let isSelected = index == selected
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button {
            onSelect?(index)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("(\(Part5Question.letters[index]))")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 30, alignment: .leading)
                VStack(alignment: .leading, spacing: 3) {
                    Text(question.choices[index])
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                    if revealed {
                        Text(question.notes[index])
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if revealed && isAnswer {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                } else if revealed && isSelected {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .background(fill(isAnswer: isAnswer, isSelected: isSelected), in: shape)
            .overlay { shape.strokeBorder(stroke(isAnswer: isAnswer, isSelected: isSelected), lineWidth: 1.5) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        // disabled는 글자를 흐리게 만들어서, 채점 뒤에는 누르는 것만 막는다.
        .allowsHitTesting(!revealed && onSelect != nil)
        .accessibilityLabel("\(Part5Question.letters[index]), \(question.choices[index])")
        .accessibilityValue(accessibilityState(isAnswer: isAnswer, isSelected: isSelected))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func fill(isAnswer: Bool, isSelected: Bool) -> Color {
        if revealed && isAnswer { return Color.green.opacity(0.14) }
        if revealed && isSelected { return Color.red.opacity(0.12) }
        if isSelected { return Color.accentColor.opacity(0.14) }
        return Color(.secondarySystemBackground)
    }

    private func stroke(isAnswer: Bool, isSelected: Bool) -> Color {
        if revealed && isAnswer { return .green }
        if revealed && isSelected { return .red }
        if isSelected { return .accentColor }
        return .clear
    }

    private func accessibilityState(isAnswer: Bool, isSelected: Bool) -> String {
        guard revealed else { return "" }
        if isAnswer { return isSelected ? "정답, 고른 보기" : "정답" }
        return isSelected ? "오답, 고른 보기" : ""
    }

    // MARK: 해설

    private var explanation: some View {
        VStack(alignment: .leading, spacing: 14) {
            block("해석", question.ko)
            block("해설", question.explanation)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func block(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension Part5Question {
    /// 목록에 쓰는 한 줄 문장 (빈칸은 밑줄)
    var listSentence: String {
        sentence.replacingOccurrences(of: Self.blank, with: "_____")
    }
}
