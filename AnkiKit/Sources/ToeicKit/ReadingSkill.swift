import Foundation

/// Part 6·7 문제 유형. rawValue는 문제 파일의 `skill` 값과 같다 (`Tools/reading/FORMAT.md`).
public enum ReadingSkill: String, CaseIterable, Sendable, Hashable, Codable {
    case form = "p6.form"
    case tense = "p6.tense"
    case vocab = "p6.vocab"
    case connector = "p6.connector"
    case sentence = "p6.sentence"
    case purpose = "p7.purpose"
    case detail = "p7.detail"
    case notTrue = "p7.notTrue"
    case inference = "p7.inference"
    case synonym = "p7.synonym"
    case intent = "p7.intent"
    case insertion = "p7.insertion"
    case crossRef = "p7.crossRef"

    public var part: ReadingPart {
        rawValue.hasPrefix("p6.") ? .part6 : .part7
    }

    public static func skills(of part: ReadingPart) -> [ReadingSkill] {
        allCases.filter { $0.part == part }
    }

    public var title: String {
        switch self {
        case .form: "품사·문법"
        case .tense: "문맥 시제"
        case .vocab: "문맥 어휘"
        case .connector: "접속부사"
        case .sentence: "문장 삽입"
        case .purpose: "주제·목적"
        case .detail: "세부 사항"
        case .notTrue: "사실 확인"
        case .inference: "추론"
        case .synonym: "동의어"
        case .intent: "의도 파악"
        case .insertion: "문장 위치"
        case .crossRef: "연계"
        }
    }

    /// 유형 목록에 붙는 설명
    public var detail: String {
        switch self {
        case .form: "그 문장만 봐도 풀리는 문법"
        case .tense: "앞뒤 문장으로 정해지는 시제"
        case .vocab: "글의 흐름에 맞는 단어"
        case .connector: "However·Therefore·In addition"
        case .sentence: "빈칸에 들어갈 문장 고르기"
        case .purpose: "글을 쓴 이유, 글의 주제"
        case .detail: "누가·언제·어디서·무엇을"
        case .notTrue: "indicated·NOT mentioned"
        case .inference: "suggested·most likely"
        case .synonym: "closest in meaning to"
        case .intent: "채팅에서 그 말을 한 의도"
        case .insertion: "[1]~[4] 중 문장이 들어갈 곳"
        case .crossRef: "두 지문을 합쳐야 풀리는 문제"
        }
    }

    /// 약점으로 나왔을 때 보여주는 풀이 요령 한 줄
    public var tip: String {
        switch self {
        case .form: "빈칸 문장의 구조부터 본다. 품사 자리와 동사 형태는 Part 5처럼 푼다."
        case .tense: "빈칸 문장만 보지 말고, 앞뒤 문장에서 이미 일어난 일인지 앞으로 일어날 일인지 확인한다."
        case .vocab: "보기가 모두 문법에 맞으면 앞뒤 문장과 글 전체의 흐름으로 고른다."
        case .connector: "앞 문장과 빈칸 문장의 관계(대조·결과·추가·예시)를 먼저 정하고 고른다."
        case .sentence: "빈칸 앞뒤 문장의 지시어(this, these, such)와 주제가 이어지는지 본다."
        case .purpose: "제목과 첫 문단, 이메일의 Subject에서 글을 쓴 이유를 찾는다."
        case .detail: "질문의 핵심어(이름·날짜·숫자)를 지문에서 찾아 그 문장만 정확히 읽는다."
        case .notTrue: "보기를 하나씩 지문과 대조한다. NOT 문제는 지문에 있는 보기 셋을 지운다."
        case .inference: "근거 문장에서 반드시 따라 나오는 것만 고른다. 그럴 수도 있는 보기는 오답이다."
        case .synonym: "단어의 대표 뜻이 아니라 그 문장에서 쓰인 뜻으로 고른다. 보기를 문장에 넣어 읽어 본다."
        case .intent: "그 말 바로 앞 메시지가 무엇을 묻거나 제안했는지 본다."
        case .insertion: "넣을 문장의 지시어·연결어(this, also, however)가 받는 내용을 앞 문장에서 찾는다."
        case .crossRef: "한 지문에서 조건을, 다른 지문에서 해당 사실을 찾아 합친다. 표·일정표가 있으면 먼저 의심한다."
        }
    }
}

/// 지문 종류. rawValue는 문제 파일의 `kind` 값과 같다.
public enum PassageKind: String, CaseIterable, Sendable, Hashable, Codable {
    case email, letter, memo, notice, article, advertisement, chat, form, webpage, review, information

    public var title: String {
        switch self {
        case .email: "이메일"
        case .letter: "편지"
        case .memo: "회람"
        case .notice: "공지"
        case .article: "기사"
        case .advertisement: "광고"
        case .chat: "문자·채팅"
        case .form: "양식"
        case .webpage: "웹 페이지"
        case .review: "후기"
        case .information: "안내문"
        }
    }
}
