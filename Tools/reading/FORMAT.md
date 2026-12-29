# Part 6·7 지문 세트 형식 (생성 파일)

파일 하나는 **세트 배열**이다. 세트 = 지문 1~3개 + 문제 2~5개.

```json
{
  "id": "s01-05",
  "part": 7,
  "passages": [
    {
      "kind": "email",
      "blocks": [
        {"type": "fields", "rows": [["To", "All staff"], ["From", "Dana Ortiz"], ["Date", "May 28"], ["Subject", "East lot closure"]]},
        {"type": "p",
         "sentences": ["The east parking lot will be closed from June 3 to June 14 while the surface is repaved.",
                       "Employees may park in the Hill Street garage at no charge during this period."],
         "ko": ["동쪽 주차장은 노면을 다시 포장하는 동안 6월 3일부터 14일까지 폐쇄됩니다.",
                "이 기간에 직원들은 힐 스트리트 주차 건물에 무료로 주차할 수 있습니다."]}
      ]
    }
  ],
  "questions": [ … ]
}
```

- `id`: 명세(`spec-<묶음>.json`)의 세트 id 그대로.
- `advanced` (선택, 기본값 `false`)가 `true`이면 일반 연습과 실전 외에 고난도 연습에서도 이 세트를 고를 수 있다. Part 6은 문맥을 읽어야 구별할 수 있는 오답을 넣고, Part 7은 떨어진 단서나 예외 조건을 조합해 답을 찾도록 구성한다.
- `part`: 6 또는 7.
- `kind`: `email` `letter` `memo` `notice` `article` `advertisement` `chat` `form` `webpage` `review` `information` 중 하나 (명세대로).

## 블록 (`blocks`)

지문은 위에서 아래로 블록을 쌓아 만든다. 앱이 휴대폰 화면에 그대로 그리므로 아래 여섯 가지만 쓴다.

| type | 키 | 쓰임 |
|---|---|---|
| `p` | `sentences`, `ko` | 문단. **문장 하나가 배열 한 칸**이다(두 문장을 한 칸에 넣지 않는다). `ko`는 같은 순서·같은 개수의 한국어 해석 |
| `heading` | `text`, `ko`(선택) | 제목·소제목 한 줄 |
| `list` | `items`, `ko` | 글머리표 목록. `ko`는 항목별 해석 |
| `fields` | `rows` | `[이름, 값]` 줄 (이메일의 To/From/Date/Subject, 양식의 Name/Order No. 등) |
| `table` | `columns`(선택), `rows` | 표. 칸은 4개까지, 칸 내용은 짧게 |
| `chat` | `messages` | 문자·채팅. 메시지마다 `{"speaker", "time", "text", "ko"}` (`time`은 "10:12 A.M." 꼴) |

- 영어 본문에는 한글을 넣지 않는다. 해석(`ko`)은 자연스러운 한국어로, 빠뜨리는 내용 없이.
- 인사말("Dear Mr. Okafor,")이나 맺음말("Sincerely,", 이름, 직함)도 `p` 블록의 한 칸씩으로 넣는다 (맺음말은 한 블록에 "Sincerely," / "Dana Ortiz" / "Facilities Manager"처럼 따로따로 칸을 나눠도 되고, 블록을 나눠도 된다).
- 실존 회사·브랜드·인물 이름은 쓰지 않는다. 사람 이름·지명·회사 이름은 세트마다 다르게, 여러 문화권 이름으로.
- 날짜·요일·금액·시간은 지문 안에서(복수 지문이면 지문끼리도) 서로 맞아야 한다.

## 문제 (`questions`)

### Part 7

```json
{
  "skill": "p7.detail",
  "stem": "What are employees asked to do?",
  "stemKo": "직원들은 무엇을 하라고 요청받는가?",
  "choices": ["Park on Hill Street", "Show their identification", "Arrive before June 3", "Pay a parking fee"],
  "choicesKo": ["힐 스트리트 길가에 주차한다", "신분증을 보여 준다", "6월 3일 전에 도착한다", "주차 요금을 낸다"],
  "answer": 1,
  "explanation": "마지막 문장에서 주차 건물에 들어갈 때 직원 배지를 보여 달라고 했다. staff badge를 identification으로 바꿔 쓴 보기가 정답이다. 주차는 길가가 아니라 주차 건물에 하고, 요금은 무료다.",
  "evidence": [{"passage": 1, "quote": "Please display your staff badge when entering the garage."}],
  "paraphrases": [{"from": "display your staff badge", "to": "Show their identification", "ko": "직원 배지(신분증)를 보여 주다"}]
}
```

- `skill`: 아래 여덟 가지 중 하나.
  - `p7.purpose` 주제·목적 (What is the purpose of…? / Why was the e-mail sent? / What is the article mainly about?)
  - `p7.detail` 세부 사항 (누가·언제·어디서·무엇을·얼마: 지문의 한 곳에서 답이 나온다)
  - `p7.notTrue` 사실 확인 (What is indicated/stated/true about…? / What is NOT mentioned…? 보기 네 개를 지문과 하나씩 대조해야 한다)
  - `p7.inference` 추론 (What is suggested/implied about…? / most likely …? 지문에 직접 쓰여 있지 않지만 근거 문장에서 분명히 끌어낼 수 있다)
  - `p7.synonym` 동의어 (The word "issue" in paragraph 2, line 1, is closest in meaning to …)
  - `p7.intent` 의도 파악 (At 10:15 A.M., what does Ms. Ortiz most likely mean when she writes, "I'm on it"?) — chat 지문에만
  - `p7.insertion` 문장 위치 (In which of the positions marked [1], [2], [3], and [4] does the following sentence best belong? "…") — 지문 문장 끝에 `—[1]—`처럼 표시를 네 군데 넣고, 보기는 정확히 `["[1]", "[2]", "[3]", "[4]"]`
  - `p7.crossRef` 연계 (복수 지문에서 **두 지문의 정보를 합쳐야만** 풀린다. 한 지문만 읽어서는 답이 안 나와야 한다)
- `stem` / `stemKo`: 질문과 한국어 해석.
- `choices` / `choicesKo`: 보기 4개와 같은 순서의 한국어 해석. 보기에 (A)~(D) 기호는 붙이지 않는다.
- `answer`: 정답 위치 0~3. 보기 순서는 나중에 섞이므로(문장 위치 문제만 빼고) 위치는 상관없다.
- `explanation`: 한국어 2~4문장(420자 이하). **근거가 지문 어디에 있는지**, 정답이 그 표현을 **어떻게 바꿔 썼는지**, 헷갈리는 오답이 **왜 틀렸는지**를 말한다. 보기는 섞이므로 "(A)", "첫 번째 보기"처럼 위치로 가리키지 말고 내용으로 가리킨다.
- `evidence`: 정답의 근거 문장. `passage`는 지문 번호(1부터), `quote`는 그 지문의 **한 문장(한 칸) 안에서 그대로 옮긴** 문장이나 구절. 1~3개. 표·양식은 그 칸의 내용을 옮긴다. 연계 문제는 두 지문에서 하나씩.
- `paraphrases`: 지문 표현 → 정답 보기 표현으로 바꿔 쓴 짝 0~3개. `from`은 지문에 있는 그대로, `to`는 정답 보기(또는 질문)에 있는 그대로, `ko`는 공통된 뜻. 바꿔 쓴 것이 없으면 `[]`. 토익 Part 7의 핵심이므로 가능한 한 정답은 지문을 바꿔 써서 만들고 이 짝을 채운다.

### Part 6

지문의 `p` 블록 문장 안에 빈칸을 `[[1]]` `[[2]]` `[[3]]` `[[4]]`로 표시한다 (지문에 나오는 순서대로, 각각 한 번).
문장 삽입 빈칸은 **문장 전체가 `[[n]]` 하나**인 칸으로 넣는다. 빈칸이 있는 문장의 `ko`는 정답을 넣은 해석이다(문장 삽입 칸의 `ko`는 정답 문장의 해석).

```json
{
  "blank": 2,
  "skill": "p6.connector",
  "choices": ["However", "In addition", "Otherwise", "For example"],
  "choicesKo": ["그러나", "게다가", "그렇지 않으면", "예를 들어"],
  "answer": 1,
  "explanation": "앞 문장은 주말 운영 시간을 늘린다는 내용이고, 빈칸 뒤는 열람실도 늦게까지 연다는 추가 정보다. 내용을 덧붙이는 In addition이 정답이다. However는 앞뒤가 반대일 때 쓴다.",
  "evidence": [{"passage": 1, "quote": "Riverside Library will extend its weekend hours starting next month."}]
}
```

- `blank`: 빈칸 번호 1~4 (문제 순서와 같다).
- `skill`:
  - `p6.form` 품사·문법 (품사 자리, 동사 형태·태·수일치, 대명사, 전치사, 관계사 등 **그 문장만 봐도** 풀린다)
  - `p6.tense` 문맥 시제 (그 문장만으로는 시제가 정해지지 않고 **앞뒤 문장**의 시점으로 정해진다)
  - `p6.vocab` 문맥 어휘 (같은 품사의 단어 4개. 문법으로는 다 들어가지만 **글의 흐름**에 맞는 것은 하나)
  - `p6.connector` 접속부사·연결어 (However, Therefore, In addition, Otherwise, For example … 앞뒤 문장의 관계로 고른다)
  - `p6.sentence` 문장 삽입 (보기 4개가 모두 완전한 문장. 지문마다 정확히 하나)
- `choicesKo`: form은 "품사, 뜻", tense는 "형태(예: 현재완료)", vocab·connector는 뜻, sentence는 문장 해석.
- `evidence`: 답을 정해 주는 **다른 문장**(문맥 단서)을 그대로 옮긴다. `p6.form`은 비워도 된다(`[]`). 빈칸 표시가 든 문장을 옮길 때는 `[[n]]`도 그대로 적는다.
- `paraphrases`는 쓰지 않는다.
