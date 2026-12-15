import Foundation

/// Part 5 문제 유형
public enum Part5Type: String, Codable, CaseIterable, Sendable, Hashable {
    case vocab, pos, verb, verbal, pronoun, prepconj, relative, comparison

    public var title: String {
        switch self {
        case .vocab: "어휘"
        case .pos: "품사"
        case .verb: "동사"
        case .verbal: "준동사"
        case .pronoun: "대명사"
        case .prepconj: "전치사·접속사"
        case .relative: "관계사"
        case .comparison: "비교"
        }
    }

    /// 유형별 풀기 목록에 붙는 설명
    public var detail: String {
        switch self {
        case .vocab: "문맥에 맞는 단어"
        case .pos: "명사·형용사·부사 자리"
        case .verb: "시제·태·수일치"
        case .verbal: "to부정사·동명사·분사"
        case .pronoun: "인칭·소유·재귀 대명사"
        case .prepconj: "전치사·접속사·접속부사"
        case .relative: "who·which·that·what"
        case .comparison: "원급·비교급·최상급"
        }
    }
}

/// Part 5 문제 하나. 보기 순서는 문제집을 만들 때 이미 섞여 있다.
public struct Part5Question: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let type: Part5Type
    /// 빈칸은 대시 7개 `-------`
    public let sentence: String
    public let choices: [String]
    /// 정답 보기 위치 0~3
    public let answer: Int
    /// 정답을 넣은 문장의 한국어 해석
    public let ko: String
    public let explanation: String
    /// 보기마다 짧은 설명 (choices와 같은 순서)
    public let notes: [String]
    /// 어휘 문제면 정답 단어의 단어장 노트 ID
    public let noteId: Int64?
    /// 세부 유형 (`Part5Skill.rawValue`). 모르는 값이어도 문제 파일 읽기는 실패하지 않게 문자열로 둔다.
    public let skillID: String?

    enum CodingKeys: String, CodingKey {
        case id, type, sentence, choices, answer, ko, explanation, notes, noteId
        case skillID = "skill"
    }

    public init(id: String, type: Part5Type, sentence: String, choices: [String], answer: Int,
                ko: String, explanation: String, notes: [String], noteId: Int64? = nil, skill: Part5Skill? = nil) {
        self.id = id
        self.type = type
        self.sentence = sentence
        self.choices = choices
        self.answer = answer
        self.ko = ko
        self.explanation = explanation
        self.notes = notes
        self.noteId = noteId
        self.skillID = skill?.rawValue
    }

    /// 세부 유형. 문제 유형과 맞지 않는 값은 무시한다.
    public var skill: Part5Skill? {
        guard let skillID, let skill = Part5Skill(rawValue: skillID), skill.type == type else { return nil }
        return skill
    }

    public static let blank = "-------"
    public static let letters = ["A", "B", "C", "D"]

    /// 빈칸 앞뒤 문장
    public var parts: (before: String, after: String) {
        guard let range = sentence.range(of: Self.blank) else { return (sentence, "") }
        return (String(sentence[..<range.lowerBound]), String(sentence[range.upperBound...]))
    }

    public var answerText: String { choices[answer] }

    public func isCorrect(_ choice: Int?) -> Bool { choice == answer }
}

/// 앱에 넣어 둔 문제집. `questions`의 순서가 연습 순서다.
public struct Part5Bank: Sendable {
    public let questions: [Part5Question]
    private let positions: [String: Int]

    public init(questions: [Part5Question]) {
        self.questions = questions
        var positions: [String: Int] = [:]
        positions.reserveCapacity(questions.count)
        for (index, question) in questions.enumerated() {
            positions[question.id] = index
        }
        self.positions = positions
    }

    public static func decode(_ data: Data) throws -> Part5Bank {
        let questions = try JSONDecoder().decode([Part5Question].self, from: data)
        return Part5Bank(questions: questions.filter(\.isWellFormed))
    }

    public func question(_ id: String) -> Part5Question? {
        positions[id].map { questions[$0] }
    }

    public var countsByType: [Part5Type: Int] {
        var counts: [Part5Type: Int] = [:]
        for question in questions { counts[question.type, default: 0] += 1 }
        return counts
    }
}

extension Part5Question {
    /// 화면에서 깨지지 않게 형식이 맞는 문제만 쓴다.
    var isWellFormed: Bool {
        choices.count == 4 && notes.count == 4 && (0..<4).contains(answer) && sentence.contains(Self.blank)
    }
}
