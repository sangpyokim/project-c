import Foundation

/// 지문을 읽고 푸는 파트 (Part 6 장문 빈칸, Part 7 독해)
public enum ReadingPart: Int, Codable, CaseIterable, Sendable, Hashable {
    case part6 = 6
    case part7 = 7

    public var title: String { "Part \(rawValue)" }

    /// 문제당 목표 시간(초). Part 6은 16문제 8분, Part 7은 54문제 54분쯤.
    public var targetSecondsPerQuestion: Double {
        switch self {
        case .part6: 30
        case .part7: 60
        }
    }
}

/// 지문 수 (Part 7의 단일·이중·삼중 지문)
public enum ReadingLayout: Int, CaseIterable, Sendable, Hashable {
    case single = 1, double = 2, triple = 3

    public var title: String {
        switch self {
        case .single: "단일 지문"
        case .double: "이중 지문"
        case .triple: "삼중 지문"
        }
    }
}

/// 지문의 한 단위: 문장, 목록 항목, 표·양식의 한 줄, 채팅 메시지 하나.
/// 근거 문장을 가리키거나 해석을 붙이는 단위다.
public struct ReadingUnit: Codable, Sendable, Hashable {
    /// 문장·항목·메시지 내용 (표·양식 줄에는 없다). Part 6 빈칸은 `[[1]]`처럼 들어 있다.
    public let text: String?
    public let ko: String?
    /// 표·양식 줄의 칸
    public let cells: [String]?
    /// 채팅에서 말한 사람과 시각
    public let speaker: String?
    public let time: String?

    public init(text: String? = nil, ko: String? = nil, cells: [String]? = nil, speaker: String? = nil, time: String? = nil) {
        self.text = text
        self.ko = ko
        self.cells = cells
        self.speaker = speaker
        self.time = time
    }

    public var plainText: String { text ?? (cells ?? []).joined(separator: " | ") }
}

/// 지문을 이루는 블록 (문단, 제목, 목록, 표, 양식, 채팅)
public struct ReadingBlock: Codable, Sendable, Hashable {
    public enum Style: String, Sendable {
        case paragraph = "p", heading, list, table, fields, chat
    }

    public let typeID: String
    /// 표의 머리 줄
    public let columns: [String]?
    public let units: [ReadingUnit]

    enum CodingKeys: String, CodingKey {
        case typeID = "type"
        case columns, units
    }

    public init(style: Style, columns: [String]? = nil, units: [ReadingUnit]) {
        self.typeID = style.rawValue
        self.columns = columns
        self.units = units
    }

    /// 모르는 블록은 문단으로 그린다 (문제 파일 읽기가 실패하지 않게).
    public var style: Style { Style(rawValue: typeID) ?? .paragraph }
}

public struct ReadingPassage: Codable, Sendable, Hashable {
    public let kindID: String
    public let blocks: [ReadingBlock]

    enum CodingKeys: String, CodingKey {
        case kindID = "kind"
        case blocks
    }

    public init(kind: PassageKind, blocks: [ReadingBlock]) {
        self.kindID = kind.rawValue
        self.blocks = blocks
    }

    public var kind: PassageKind? { PassageKind(rawValue: kindID) }
}

/// 지문의 한 단위를 가리킨다 (지문, 블록, 단위 순서. 모두 0부터).
public struct ReadingRef: Codable, Sendable, Hashable {
    public let p: Int
    public let b: Int
    public let u: Int

    public init(p: Int, b: Int, u: Int) {
        self.p = p
        self.b = b
        self.u = u
    }
}

/// 지문 표현을 정답 보기에서 바꿔 쓴 짝
public struct ReadingParaphrase: Codable, Sendable, Hashable {
    public let from: String
    public let to: String
    public let ko: String

    public init(from: String, to: String, ko: String) {
        self.from = from
        self.to = to
        self.ko = ko
    }
}

public struct ReadingQuestion: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    /// `ReadingSkill.rawValue`. 모르는 값이어도 읽기는 실패하지 않게 문자열로 둔다.
    public let skillID: String
    /// Part 6: 이 문제가 채우는 빈칸 번호 (지문의 `[[n]]`)
    public let blank: Int?
    /// Part 7: 질문과 해석
    public let stem: String?
    public let stemKo: String?
    public let choices: [String]
    /// 보기별 해석(Part 7)이나 짧은 설명(Part 6)
    public let choicesKo: [String]
    public let answer: Int
    public let explanation: String
    /// 정답의 근거가 되는 지문 단위
    public let evidence: [ReadingRef]
    public let paraphrases: [ReadingParaphrase]

    enum CodingKeys: String, CodingKey {
        case id, blank, stem, stemKo, choices, choicesKo, answer, explanation, evidence, paraphrases
        case skillID = "skill"
    }

    public init(id: String, skill: ReadingSkill, blank: Int? = nil, stem: String? = nil, stemKo: String? = nil,
                choices: [String], choicesKo: [String], answer: Int, explanation: String = "",
                evidence: [ReadingRef] = [], paraphrases: [ReadingParaphrase] = []) {
        self.id = id
        self.skillID = skill.rawValue
        self.blank = blank
        self.stem = stem
        self.stemKo = stemKo
        self.choices = choices
        self.choicesKo = choicesKo
        self.answer = answer
        self.explanation = explanation
        self.evidence = evidence
        self.paraphrases = paraphrases
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        skillID = try values.decode(String.self, forKey: .skillID)
        blank = try values.decodeIfPresent(Int.self, forKey: .blank)
        stem = try values.decodeIfPresent(String.self, forKey: .stem)
        stemKo = try values.decodeIfPresent(String.self, forKey: .stemKo)
        choices = try values.decode([String].self, forKey: .choices)
        choicesKo = try values.decode([String].self, forKey: .choicesKo)
        answer = try values.decode(Int.self, forKey: .answer)
        explanation = try values.decodeIfPresent(String.self, forKey: .explanation) ?? ""
        evidence = try values.decodeIfPresent([ReadingRef].self, forKey: .evidence) ?? []
        paraphrases = try values.decodeIfPresent([ReadingParaphrase].self, forKey: .paraphrases) ?? []
    }

    public var skill: ReadingSkill? { ReadingSkill(rawValue: skillID) }
    public var answerText: String { choices[answer] }

    /// 질문에 따옴표로 적힌 말 (동의어 문제의 단어, 의도 파악 문제의 그 말). 없으면 nil.
    public var quotedText: String? {
        guard let stem else { return nil }
        let opening: Set<Character> = ["\"", "\u{201C}"], closing: Set<Character> = ["\"", "\u{201D}"]
        guard let start = stem.firstIndex(where: opening.contains) else { return nil }
        let rest = stem[stem.index(after: start)...]
        guard let end = rest.firstIndex(where: closing.contains) else { return nil }
        let text = rest[..<end].trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }
    public func isCorrect(_ choice: Int?) -> Bool { choice == answer }

    public static let letters = ["A", "B", "C", "D"]
}

/// 지문 세트: 지문 1~3개와 그 지문을 읽고 푸는 문제들
public struct ReadingSet: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let partID: Int
    public let passages: [ReadingPassage]
    public let questions: [ReadingQuestion]
    // 기존 세트에는 난이도 필드가 없다.
    private let advanced: Bool?
    public var isAdvanced: Bool { advanced == true }

    enum CodingKeys: String, CodingKey {
        case id, passages, questions, advanced
        case partID = "part"
    }

    public init(id: String, part: ReadingPart, passages: [ReadingPassage], questions: [ReadingQuestion], isAdvanced: Bool = false) {
        self.id = id
        self.partID = part.rawValue
        self.passages = passages
        self.questions = questions
        self.advanced = isAdvanced ? true : nil
    }

    public var part: ReadingPart { ReadingPart(rawValue: partID) ?? .part7 }
    public var layout: ReadingLayout { ReadingLayout(rawValue: passages.count) ?? .triple }

    public func unit(_ ref: ReadingRef) -> ReadingUnit? {
        guard passages.indices.contains(ref.p), passages[ref.p].blocks.indices.contains(ref.b),
              passages[ref.p].blocks[ref.b].units.indices.contains(ref.u) else { return nil }
        return passages[ref.p].blocks[ref.b].units[ref.u]
    }

    /// 지문에서 그 말이 들어 있는 단위를 찾는다 (대소문자와 끝의 문장 부호는 무시).
    /// `preferring`에 있는 단위를 먼저 보고, 없으면 지문 전체에서 처음 나오는 곳.
    public func locate(_ text: String, preferring refs: [ReadingRef] = []) -> ReadingRef? {
        let wanted = text.trimmingCharacters(in: CharacterSet(charactersIn: " .,!?")).lowercased()
        guard !wanted.isEmpty else { return nil }
        for ref in refs {
            if let unit = unit(ref), unit.plainText.lowercased().contains(wanted) { return ref }
        }
        for (p, passage) in passages.enumerated() {
            for (b, block) in passage.blocks.enumerated() {
                for (u, unit) in block.units.enumerated() where unit.plainText.lowercased().contains(wanted) {
                    return ReadingRef(p: p, b: b, u: u)
                }
            }
        }
        return nil
    }

    /// 이 문제가 주로 걸려 있는 지문의 종류 (근거가 있는 지문, 없으면 첫 지문)
    public func kind(of question: ReadingQuestion) -> PassageKind? {
        let index = question.evidence.first?.p ?? 0
        return passages.indices.contains(index) ? passages[index].kind : passages.first?.kind
    }

    /// 화면에서 깨지지 않게 형식이 맞는 세트만 쓴다.
    var isWellFormed: Bool {
        guard ReadingPart(rawValue: partID) != nil, !passages.isEmpty, !questions.isEmpty else { return false }
        let blanks = Set(passages.flatMap(\.blocks).flatMap(\.units).flatMap { ReadingText.blanks(in: $0.text ?? "") })
        return questions.allSatisfy { question in
            question.choices.count == 4 && question.choicesKo.count == 4 && (0..<4).contains(question.answer)
                && question.evidence.allSatisfy { unit($0) != nil }
                && (partID == 6 ? question.blank.map(blanks.contains) ?? false : question.stem != nil)
        }
    }
}

/// 앱에 넣어 둔 지문 세트 모음. `sets`의 순서가 연습 순서다.
public struct ReadingBank: Sendable {
    public let sets: [ReadingSet]
    private let setPositions: [String: Int]
    private let questionPositions: [String: (set: Int, question: Int)]

    public init(sets: [ReadingSet]) {
        self.sets = sets
        var setPositions: [String: Int] = [:]
        var questionPositions: [String: (set: Int, question: Int)] = [:]
        for (index, set) in sets.enumerated() {
            setPositions[set.id] = index
            for (offset, question) in set.questions.enumerated() {
                questionPositions[question.id] = (index, offset)
            }
        }
        self.setPositions = setPositions
        self.questionPositions = questionPositions
    }

    public static func decode(_ data: Data) throws -> ReadingBank {
        let sets = try JSONDecoder().decode([ReadingSet].self, from: data)
        return ReadingBank(sets: sets.filter(\.isWellFormed))
    }

    public func set(_ id: String) -> ReadingSet? {
        setPositions[id].map { sets[$0] }
    }

    /// 문제 ID로 그 문제와 문제가 든 세트를 찾는다.
    public func question(_ id: String) -> (set: ReadingSet, question: ReadingQuestion)? {
        guard let position = questionPositions[id] else { return nil }
        let set = sets[position.set]
        return (set, set.questions[position.question])
    }

    public func sets(of part: ReadingPart) -> [ReadingSet] {
        sets.filter { $0.partID == part.rawValue }
    }

    public func questionCount(of part: ReadingPart) -> Int {
        sets.reduce(0) { $0 + ($1.partID == part.rawValue ? $1.questions.count : 0) }
    }
}

/// 지문 글 안의 Part 6 빈칸 표시(`[[1]]`)를 다룬다.
public enum ReadingText {
    public enum Segment: Equatable, Sendable {
        case text(String)
        case blank(Int)
    }

    /// 글을 보통 글과 빈칸으로 나눈다. "will [[1]] its" → [.text("will "), .blank(1), .text(" its")]
    public static func segments(of text: String) -> [Segment] {
        var result: [Segment] = []
        var rest = Substring(text)
        while let open = rest.range(of: "[[") {
            let after = rest[open.upperBound...]
            guard let close = after.range(of: "]]"), let number = Int(after[..<close.lowerBound]) else { break }
            if open.lowerBound > rest.startIndex { result.append(.text(String(rest[..<open.lowerBound]))) }
            result.append(.blank(number))
            rest = after[close.upperBound...]
        }
        if !rest.isEmpty { result.append(.text(String(rest))) }
        return result
    }

    public static func blanks(in text: String) -> [Int] {
        segments(of: text).compactMap { if case .blank(let number) = $0 { number } else { nil } }
    }

    /// 문장 전체가 빈칸 하나인지 (문장 삽입 자리)
    public static func isWholeBlank(_ text: String) -> Bool {
        let parts = segments(of: text.trimmingCharacters(in: .whitespaces))
        if parts.count == 1, case .blank = parts[0] { return true }
        return false
    }
}
