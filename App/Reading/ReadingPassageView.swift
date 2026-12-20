import SwiftUI
import ToeicKit

/// 지문에서 Part 6 빈칸 하나에 보여줄 것
enum ReadingBlankState: Equatable {
    case empty
    case chosen(String)
    case graded(answer: String, chosen: String?, correct: Bool)
}

/// 지문을 어떻게 보여줄지 (빈칸 상태, 강조할 근거 문장, 해석)
struct ReadingPassageDisplay: Equatable {
    var blanks: [Int: ReadingBlankState] = [:]
    var selectedBlank: Int?
    /// 빈칸을 눌러 그 문제로 갈 수 있는지
    var blanksTappable = false
    /// 근거 문장 (노란색)
    var highlighted: Set<ReadingRef> = []
    /// 근거 찾기에서 잘못 누른 곳 (빨간색)
    var missed: Set<ReadingRef> = []
    /// 문장을 누를 수 있는지 (근거 찾기)
    var unitsTappable = false
    /// 질문이 가리키는 말(동의어 문제의 단어, 의도 파악 문제의 그 말): 그 단위 안에서 밑줄로 표시한다
    var marked: [ReadingRef: String] = [:]
    var showsKo = false
}

/// 스크롤 위치로 쓰는 블록 ID
struct ReadingBlockID: Hashable {
    var passage: Int
    var block: Int
}

/// 지문 하나: 문단·제목·목록·표·양식·채팅 블록을 위에서 아래로 그린다.
/// 웹뷰 없이 기본 글자만 쓴다. 빈칸과 (근거 찾기 때) 문장은 글 안의 링크로 만들어 누를 수 있게 한다.
struct ReadingPassageView: View {
    let passage: ReadingPassage
    let passageIndex: Int
    let display: ReadingPassageDisplay
    var onTapBlank: ((Int) -> Void)? = nil
    var onTapUnit: ((ReadingRef) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(passage.blocks.enumerated()), id: \.offset) { index, block in
                blockView(block, index)
                    .id(ReadingBlockID(passage: passageIndex, block: index))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.openURL, OpenURLAction { url in
            handle(url)
            return .handled
        })
    }

    @ViewBuilder
    private func blockView(_ block: ReadingBlock, _ index: Int) -> some View {
        switch block.style {
        case .paragraph: paragraph(block, index)
        case .heading: heading(block, index)
        case .list: list(block, index)
        case .fields: fields(block, index)
        case .table: table(block, index)
        case .chat: chat(block, index)
        }
    }

    private func ref(_ block: Int, _ unit: Int) -> ReadingRef {
        ReadingRef(p: passageIndex, b: block, u: unit)
    }

    // MARK: 문단

    private func paragraph(_ block: ReadingBlock, _ index: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(paragraphText(block, index))
                .font(.body)
                .lineSpacing(5)
                .tint(display.unitsTappable ? Color.primary : Color.accentColor)
                .fixedSize(horizontal: false, vertical: true)
            if display.showsKo {
                koText(Self.joined(block.units.map { $0.ko ?? "" }, after: block.units.map { $0.text ?? "" }))
            }
        }
    }

    private func paragraphText(_ block: ReadingBlock, _ index: Int) -> AttributedString {
        var result = AttributedString()
        for (offset, unit) in block.units.enumerated() {
            if offset > 0 {
                result += AttributedString(Self.joiner(after: block.units[offset - 1].text ?? ""))
            }
            result += unitText(unit.text ?? "", ref: ref(index, offset))
        }
        return result
    }

    /// 문장은 이어 쓰고, 인사말·맺음말·이름처럼 문장 부호로 끝나지 않는 줄은 줄을 바꾼다.
    static func joiner(after previous: String) -> String {
        let trimmed = previous.trimmingCharacters(in: .whitespaces)
        guard let last = trimmed.last else { return " " }
        if ".?!\"”’)—".contains(last) || trimmed.hasSuffix("]]") { return " " }
        return "\n"
    }

    static func joined(_ lines: [String], after sources: [String]) -> String {
        var result = ""
        for (offset, line) in lines.enumerated() where !line.isEmpty {
            if !result.isEmpty { result += offset > 0 ? joiner(after: sources[offset - 1]) : " " }
            result += line
        }
        return result
    }

    private func unitText(_ text: String, ref: ReadingRef) -> AttributedString {
        var result = AttributedString()
        let whole = ReadingText.isWholeBlank(text)
        for segment in ReadingText.segments(of: text) {
            switch segment {
            case .text(let string):
                var piece = markedText(string, ref: ref)
                if let color = unitBackground(ref) { piece.backgroundColor = color }
                if display.unitsTappable { piece.link = Self.unitURL(ref) }
                result += piece
            case .blank(let number):
                result += blankText(number, whole: whole)
            }
        }
        return result
    }

    /// 질문이 가리키는 말이 이 단위에 있으면 그 말만 굵게 밑줄 친다.
    private func markedText(_ string: String, ref: ReadingRef) -> AttributedString {
        var text = AttributedString(string)
        guard let word = display.marked[ref] else { return text }
        let wanted = word.trimmingCharacters(in: CharacterSet(charactersIn: " .,!?"))
        guard let found = string.range(of: wanted, options: .caseInsensitive),
              let lower = AttributedString.Index(found.lowerBound, within: text),
              let upper = AttributedString.Index(found.upperBound, within: text) else { return text }
        text[lower..<upper].font = .body.weight(.semibold)
        text[lower..<upper].underlineStyle = .single
        text[lower..<upper].foregroundColor = .accentColor
        return text
    }

    private func unitBackground(_ ref: ReadingRef) -> Color? {
        if display.highlighted.contains(ref) { return Color.yellow.opacity(0.4) }
        if display.missed.contains(ref) { return Color.red.opacity(0.18) }
        return nil
    }

    // MARK: 빈칸 (Part 6)

    private func blankText(_ number: Int, whole: Bool) -> AttributedString {
        let selected = display.selectedBlank == number
        // 번호와 빈칸이 줄 끝에서 갈라지지 않게 줄 바꿈 없는 공백으로 잇는다.
        var label = AttributedString("(\(number))\u{00A0}")
        label.font = .body.weight(.semibold)
        var body: AttributedString
        switch display.blanks[number] ?? .empty {
        case .empty:
            body = AttributedString(whole ? "________________" : "_______")
            body.font = .body.weight(.semibold)
        case .chosen(let text):
            body = AttributedString(text)
            body.font = .body.weight(.semibold)
            body.underlineStyle = .single
        case .graded(let answer, let chosen, let correct):
            body = AttributedString()
            if let chosen, !correct {
                var wrong = AttributedString(chosen)
                wrong.strikethroughStyle = .single
                wrong.foregroundColor = .red
                body += wrong + AttributedString(" ")
            }
            var right = AttributedString(answer)
            right.font = .body.weight(.semibold)
            right.foregroundColor = .green
            right.underlineStyle = .single
            body += right
            label.foregroundColor = .secondary
            var piece = label + body
            if selected { piece.backgroundColor = Color.accentColor.opacity(0.14) }
            return piece
        }
        var piece = label + body
        if selected { piece.backgroundColor = Color.accentColor.opacity(0.18) }
        if display.blanksTappable {
            piece.link = URL(string: "toeic://blank?n=\(number)")
        } else {
            piece.foregroundColor = .accentColor
        }
        return piece
    }

    // MARK: 제목·목록

    private func heading(_ block: ReadingBlock, _ index: Int) -> some View {
        VStack(spacing: 3) {
            ForEach(Array(block.units.enumerated()), id: \.offset) { offset, unit in
                tappable(ref(index, offset)) {
                    VStack(spacing: 3) {
                        Text(unit.text ?? "")
                            .font(.headline)
                            .multilineTextAlignment(.center)
                        if display.showsKo, let ko = unit.ko { koText(ko).multilineTextAlignment(.center) }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func list(_ block: ReadingBlock, _ index: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(block.units.enumerated()), id: \.offset) { offset, unit in
                tappable(ref(index, offset)) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(markedText(unit.text ?? "", ref: ref(index, offset)))
                                .font(.body)
                                .lineSpacing(4)
                            if display.showsKo, let ko = unit.ko { koText(ko) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    // MARK: 양식·표

    private func fields(_ block: ReadingBlock, _ index: Int) -> some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 5) {
            ForEach(Array(block.units.enumerated()), id: \.offset) { offset, unit in
                let cells = unit.cells ?? []
                GridRow {
                    Text((cells.first ?? "") + ":")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .gridColumnAlignment(.leading)
                    tappable(ref(index, offset)) {
                        Text(cells.dropFirst().joined(separator: " "))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    private func table(_ block: ReadingBlock, _ index: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let columns = block.columns, !columns.isEmpty {
                tableRow(columns, weight: .semibold)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                Divider()
            }
            ForEach(Array(block.units.enumerated()), id: \.offset) { offset, unit in
                tappable(ref(index, offset)) {
                    tableRow(unit.cells ?? [], weight: .regular)
                }
                if offset < block.units.count - 1 { Divider() }
            }
        }
        .padding(.horizontal, 10)
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color(.separator), lineWidth: 0.5)
        }
    }

    private func tableRow(_ cells: [String], weight: Font.Weight) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                Text(cell)
                    .font(.footnote.weight(weight))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.vertical, 7)
    }

    // MARK: 채팅

    private func chat(_ block: ReadingBlock, _ index: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(block.units.enumerated()), id: \.offset) { offset, unit in
                tappable(ref(index, offset)) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(unit.speaker ?? "")
                                .font(.subheadline.weight(.semibold))
                            if let time = unit.time {
                                Text(time)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Text(markedText(unit.text ?? "", ref: ref(index, offset)))
                            .font(.body)
                            .lineSpacing(4)
                            .fixedSize(horizontal: false, vertical: true)
                        if display.showsKo, let ko = unit.ko { koText(ko) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    // MARK: 공통

    private func koText(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// 문단이 아닌 단위(목록 항목, 표의 줄, 메시지): 근거 강조 배경을 깔고, 근거 찾기 때는 누를 수 있게 한다.
    private func tappable<Content: View>(_ ref: ReadingRef, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(unitBackground(ref) ?? Color.clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture {
                if display.unitsTappable { onTapUnit?(ref) }
            }
            .accessibilityAddTraits(display.unitsTappable ? .isButton : [])
    }

    private static func unitURL(_ ref: ReadingRef) -> URL? {
        URL(string: "toeic://unit?p=\(ref.p)&b=\(ref.b)&u=\(ref.u)")
    }

    private func handle(_ url: URL) {
        guard url.scheme == "toeic", let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        var values: [String: Int] = [:]
        for item in components.queryItems ?? [] {
            if let value = item.value.flatMap(Int.init) { values[item.name] = value }
        }
        switch url.host {
        case "blank":
            if let number = values["n"] { onTapBlank?(number) }
        case "unit":
            if let p = values["p"], let b = values["b"], let u = values["u"] { onTapUnit?(ReadingRef(p: p, b: b, u: u)) }
        default:
            break
        }
    }
}
