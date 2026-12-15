import Foundation

/// Part 5 세부 유형: 문제를 풀 때 정답을 가르는 문법 포인트. 약점 분석과 집중 연습에 쓴다.
/// rawValue는 문제 파일의 `skill` 값과 같다 (`Tools/part5/skills.json`).
public enum Part5Skill: String, CaseIterable, Sendable, Hashable, Codable {
    case vocabVerb = "vocab.verb"
    case vocabNoun = "vocab.noun"
    case vocabAdjective = "vocab.adjective"
    case vocabAdverb = "vocab.adverb"
    case posNoun = "pos.noun"
    case posAdjective = "pos.adjective"
    case posAdverb = "pos.adverb"
    case posVerb = "pos.verb"
    case verbTense = "verb.tense"
    case verbVoice = "verb.voice"
    case verbAgreement = "verb.agreement"
    case verbMood = "verb.mood"
    case verbalInfinitive = "verbal.infinitive"
    case verbalGerund = "verbal.gerund"
    case verbalParticiple = "verbal.participle"
    case pronounCase = "pronoun.case"
    case pronounReflexive = "pronoun.reflexive"
    case pronounIndefinite = "pronoun.indefinite"
    case preposition = "prepconj.preposition"
    case conjunction = "prepconj.conjunction"
    case conjunctiveAdverb = "prepconj.adverb"
    case correlative = "prepconj.correlative"
    case relativePronoun = "relative.pronoun"
    case relativeWhose = "relative.whose"
    case relativeWhat = "relative.what"
    case relativeAdverb = "relative.adverb"
    case positive = "comparison.positive"
    case comparative = "comparison.comparative"
    case superlative = "comparison.superlative"

    public var type: Part5Type {
        Part5Type(rawValue: String(rawValue.prefix { $0 != "." })) ?? .vocab
    }

    public static func skills(of type: Part5Type) -> [Part5Skill] {
        allCases.filter { $0.type == type }
    }

    public var title: String {
        switch self {
        case .vocabVerb: "동사 어휘"
        case .vocabNoun: "명사 어휘"
        case .vocabAdjective: "형용사 어휘"
        case .vocabAdverb: "부사 어휘"
        case .posNoun: "명사 자리"
        case .posAdjective: "형용사 자리"
        case .posAdverb: "부사 자리"
        case .posVerb: "동사 자리"
        case .verbTense: "시제"
        case .verbVoice: "능동태·수동태"
        case .verbAgreement: "수일치"
        case .verbMood: "가정법·당위"
        case .verbalInfinitive: "to부정사"
        case .verbalGerund: "동명사"
        case .verbalParticiple: "분사·분사구문"
        case .pronounCase: "인칭대명사 격"
        case .pronounReflexive: "재귀대명사"
        case .pronounIndefinite: "부정·지시대명사"
        case .preposition: "전치사"
        case .conjunction: "부사절 접속사"
        case .conjunctiveAdverb: "접속부사"
        case .correlative: "등위·상관접속사"
        case .relativePronoun: "관계대명사"
        case .relativeWhose: "소유격 whose"
        case .relativeWhat: "what·복합관계사"
        case .relativeAdverb: "관계부사"
        case .positive: "원급"
        case .comparative: "비교급"
        case .superlative: "최상급"
        }
    }

    /// 약점으로 나왔을 때 보여주는 풀이 요령 한 줄
    public var tip: String {
        switch self {
        case .vocabVerb: "목적어·전치사와 어울리는 동사를 표현째로 외운다."
        case .vocabNoun: "빈칸 앞뒤 동사·형용사와 같이 쓰는 명사를 고른다."
        case .vocabAdjective: "꾸미는 명사와 어울리는 형용사를 표현째로 외운다."
        case .vocabAdverb: "동사·형용사와 자주 붙는 부사, 시간·빈도 부사를 구분한다."
        case .posNoun: "관사·소유격·형용사 뒤나 전치사 뒤는 명사 자리다."
        case .posAdjective: "명사 앞, be동사·remain·become 뒤 보어는 형용사 자리다."
        case .posAdverb: "동사·형용사를 꾸미거나 이미 완전한 문장에 끼어 있으면 부사 자리다."
        case .posVerb: "주어 뒤에 동사가 없으면 동사 자리, 조동사 뒤는 동사원형이다."
        case .verbTense: "since, by the time, next, last 같은 시간 단서부터 찾는다."
        case .verbVoice: "빈칸 뒤에 목적어가 없으면 수동태를 먼저 의심한다."
        case .verbAgreement: "수식어를 걷어 내고 진짜 주어가 단수인지 복수인지 본다."
        case .verbMood: "If절의 시제, request·suggest that 뒤 동사원형을 확인한다."
        case .verbalInfinitive: "목적(~하기 위해), plan·want·allow + 목적어 뒤에는 to부정사가 온다."
        case .verbalGerund: "전치사 뒤, enjoy·consider·avoid 뒤에는 동명사가 온다."
        case .verbalParticiple: "꾸밈받는 말이 하는 것이면 -ing, 당하는 것이면 -ed."
        case .pronounCase: "명사 앞은 소유격, 동사·전치사 뒤는 목적격이다."
        case .pronounReflexive: "주어와 목적어가 같은 사람이면 재귀대명사, by oneself는 '혼자서'."
        case .pronounIndefinite: "those who, one·another·the other, each other의 쓰임을 구분한다."
        case .preposition: "빈칸 뒤가 명사(구)면 전치사 자리다."
        case .conjunction: "빈칸 뒤에 주어와 동사가 있으면 접속사 자리다."
        case .conjunctiveAdverb: "세미콜론·마침표 뒤에서 두 문장의 관계(대조·결과·추가)로 고른다."
        case .correlative: "both A and B, either A or B, not only A but also B 짝을 외운다."
        case .relativePronoun: "선행사가 사람인지 사물인지, 뒤 문장에 주어·목적어 중 무엇이 빠졌는지 본다."
        case .relativeWhose: "빈칸 뒤에 관사 없는 명사가 바로 오고 문장이 완전하면 whose다."
        case .relativeWhat: "선행사가 없고 뒤 문장이 불완전하면 what이다."
        case .relativeAdverb: "뒤 문장이 완전하면 관계부사(장소 where, 시간 when)다."
        case .positive: "as와 as 사이에는 원급이 온다."
        case .comparative: "than이 있으면 비교급, much·even·far는 비교급을 강조한다."
        case .superlative: "the와 of·in 같은 범위 표현이 있으면 최상급이다."
        }
    }
}
