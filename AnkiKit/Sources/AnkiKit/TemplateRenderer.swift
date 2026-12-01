import Foundation

public enum CardSide: Sendable, Equatable {
    case question
    case answer
}

/// Anki 템플릿 문법 파서/렌더러.
/// `{{Field}}`, `{{FrontSide}}`, `{{#F}}…{{/F}}`, `{{^F}}…{{/F}}`, 필터 체인(`{{text:hint:F}}`)을 지원한다.
public enum TemplateEngine {
    indirect enum Node: Equatable {
        case text(String)
        case replacement(field: String, filters: [String])
        case section(field: String, negated: Bool, children: [Node])
    }

    /// 템플릿을 렌더링한다. `fields`에는 특수 필드(Tags, Deck, FrontSide…)도 넣어서 넘긴다.
    /// 모르는 필드는 빈 문자열이 된다.
    public static func render(_ template: String, fields: [String: String], cardOrd: Int, side: CardSide) -> String {
        let state = RenderState(fields: fields, cardOrd: cardOrd, side: side)
        return render(parse(template), state: state)
    }

    // MARK: 파싱

    static func parse(_ template: String) -> [Node] {
        struct Frame {
            var field: String
            var negated: Bool
            var nodes: [Node]
        }
        var stack = [Frame(field: "", negated: false, nodes: [])]

        func closeTop() {
            let frame = stack.removeLast()
            stack[stack.count - 1].nodes.append(.section(field: frame.field, negated: frame.negated, children: frame.nodes))
        }

        var rest = template[...]
        while let open = rest.range(of: "{{") {
            let before = rest[..<open.lowerBound]
            if !before.isEmpty {
                stack[stack.count - 1].nodes.append(.text(String(before)))
            }
            let afterOpen = rest[open.upperBound...]
            guard let close = afterOpen.range(of: "}}") else {
                stack[stack.count - 1].nodes.append(.text(String(rest[open.lowerBound...])))
                rest = rest[rest.endIndex...]
                break
            }
            let tag = afterOpen[..<close.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
            rest = afterOpen[close.upperBound...]

            if tag.hasPrefix("#") || tag.hasPrefix("^") {
                let name = String(tag.dropFirst()).trimmingCharacters(in: .whitespaces)
                stack.append(Frame(field: name, negated: tag.hasPrefix("^"), nodes: []))
            } else if tag.hasPrefix("/") {
                let name = String(tag.dropFirst()).trimmingCharacters(in: .whitespaces)
                if let index = stack.lastIndex(where: { $0.field == name }), index > 0 {
                    while stack.count > index { closeTop() }
                }
            } else if tag.hasPrefix("!") {
                continue
            } else {
                var parts = tag.components(separatedBy: ":").map { $0.trimmingCharacters(in: .whitespaces) }
                let field = parts.removeLast()
                stack[stack.count - 1].nodes.append(.replacement(field: field, filters: parts))
            }
        }
        if !rest.isEmpty {
            stack[stack.count - 1].nodes.append(.text(String(rest)))
        }
        while stack.count > 1 { closeTop() }
        return stack[0].nodes
    }

    // MARK: 렌더링

    final class RenderState {
        let fields: [String: String]
        let cardOrd: Int
        let side: CardSide
        var hintCounter = 0

        init(fields: [String: String], cardOrd: Int, side: CardSide) {
            self.fields = fields
            self.cardOrd = cardOrd
            self.side = side
        }

        func value(of field: String) -> String? {
            fields[field]
        }
    }

    static func render(_ nodes: [Node], state: RenderState) -> String {
        var output = ""
        for node in nodes {
            switch node {
            case .text(let text):
                output += text
            case .replacement(let field, let filters):
                output += applyFilters(filters, fieldName: field, value: state.value(of: field) ?? "", state: state)
            case .section(let field, let negated, let children):
                let hasContent = !isFieldEmpty(state.value(of: field) ?? "")
                if hasContent != negated {
                    output += render(children, state: state)
                }
            }
        }
        return output
    }

    /// HTML 태그와 공백(&nbsp; 포함)을 걷어낸 뒤 비었는지 판단한다.
    public static func isFieldEmpty(_ value: String) -> Bool {
        stripHTML(value)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{a0}")))
            .isEmpty
    }

    /// 필터는 오른쪽부터 적용한다. type/tts 필터가 있으면 빈 문자열.
    static func applyFilters(_ filters: [String], fieldName: String, value: String, state: RenderState) -> String {
        let blanked = filters.contains { filter in
            let name = filter.split(separator: " ").first.map(String.init) ?? filter
            return name == "type" || name == "tts"
        }
        if blanked { return "" }

        var text = value
        for filter in filters.reversed() {
            switch filter {
            case "text":
                text = stripHTML(text)
            case "hint":
                text = hint(text, fieldName: fieldName, state: state)
            case "cloze":
                text = Cloze.render(text, cardOrd: state.cardOrd, side: state.side)
            case "furigana":
                text = Furigana.furigana(text)
            case "kana":
                text = Furigana.kana(text)
            case "kanji":
                text = Furigana.kanji(text)
            default:
                break
            }
        }
        return text
    }

    static func hint(_ text: String, fieldName: String, state: RenderState) -> String {
        if isFieldEmpty(text) { return "" }
        state.hintCounter += 1
        let id = "hint\(state.hintCounter)"
        return """
        <a class="hint" href="#" onclick="this.style.display='none';document.getElementById('\(id)').style.display='block';return false;" draggable="false">\(HTMLText.escape(fieldName))</a>\
        <div id="\(id)" class="hint" style="display: none">\(text)</div>
        """
    }

    static func stripHTML(_ text: String) -> String {
        HTMLText.tagRegex.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text), withTemplate: ""
        )
    }
}

/// `{{c1::답::힌트}}` 처리. 카드 ord = cloze 번호 - 1.
public enum Cloze {
    static let regex = try! NSRegularExpression(
        pattern: #"\{\{c(\d+)::(.*?)(?:::(.*?))?\}\}"#,
        options: [.dotMatchesLineSeparators]
    )

    public static func render(_ text: String, cardOrd: Int, side: CardSide) -> String {
        let current = cardOrd + 1
        return regex.replaceMatches(in: text) { groups in
            let number = Int(groups[1] ?? "") ?? 0
            let answer = groups[2] ?? ""
            let hint = groups[3]
            guard number == current else { return answer }
            switch side {
            case .question:
                let shown = (hint?.isEmpty == false) ? hint! : "..."
                return "<span class=\"cloze\">[\(shown)]</span>"
            case .answer:
                return "<span class=\"cloze\">\(answer)</span>"
            }
        }
    }

    /// 텍스트에 들어 있는 cloze 번호들.
    public static func numbers(in text: String) -> Set<Int> {
        var result = Set<Int>()
        let range = NSRange(text.startIndex..., in: text)
        for match in regex.matches(in: text, range: range) {
            if let r = Range(match.range(at: 1), in: text), let n = Int(text[r]) {
                result.insert(n)
            }
        }
        return result
    }
}

/// furigana / kana / kanji 필터 (Anki와 같은 정규식).
enum Furigana {
    static let regex = try! NSRegularExpression(pattern: #" ?([^ >]+?)\[(.+?)\]"#)

    static func furigana(_ text: String) -> String {
        transform(text) { base, reading in "<ruby><rb>\(base)</rb><rt>\(reading)</rt></ruby>" }
    }

    static func kana(_ text: String) -> String {
        transform(text) { _, reading in reading }
    }

    static func kanji(_ text: String) -> String {
        transform(text) { base, _ in base }
    }

    private static func transform(_ text: String, _ make: (String, String) -> String) -> String {
        let input = text.replacingOccurrences(of: "&nbsp;", with: " ")
        return regex.replaceMatches(in: input) { groups in
            let whole = groups[0] ?? ""
            let base = groups[1] ?? ""
            let reading = groups[2] ?? ""
            if reading.hasPrefix("sound:") { return whole }
            return make(base, reading)
        }
    }
}

enum HTMLText {
    static let tagRegex = try! NSRegularExpression(pattern: "<[^>]*>", options: [.dotMatchesLineSeparators])

    static func escape(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for character in text {
            switch character {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "'": result += "&#39;"
            default: result.append(character)
            }
        }
        return result
    }

    static func unescapeBasicEntities(_ text: String) -> String {
        text.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}

extension NSRegularExpression {
    /// 매치마다 캡처 그룹 배열(0번 = 전체)을 받아 바꿀 문자열을 돌려주는 치환.
    func replaceMatches(in text: String, _ transform: ([String?]) -> String) -> String {
        let nsText = text as NSString
        let matches = self.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        guard !matches.isEmpty else { return text }
        var output = ""
        var cursor = 0
        for match in matches {
            output += nsText.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            var groups: [String?] = []
            for index in 0..<match.numberOfRanges {
                let range = match.range(at: index)
                groups.append(range.location == NSNotFound ? nil : nsText.substring(with: range))
            }
            output += transform(groups)
            cursor = match.range.location + match.range.length
        }
        output += nsText.substring(from: cursor)
        return output
    }
}
