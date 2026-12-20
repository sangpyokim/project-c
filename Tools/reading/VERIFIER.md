# TOEIC Part 6·7 지문 문제 검증 (묶음 b{N})

토익 앱에 넣을 Part 6·7 문제를 **정답을 모르는 상태로 직접 풀어서** 검증한다. 문제는 다른 사람이 만들었고,
여기서 할 일은 문제마다 정답이 정확히 하나로 정해지는지 가려내는 것이다. 학습자가 틀린 답을 정답으로 외우면 안 되므로 엄격하게 본다.

## 입력
`/Users/mark/Projects/project-c/build/reading/blind/b{N}.json` — 세트 배열. 세트마다 `part`(6 또는 7), `passages`(지문), `questions`.
- 지문은 `blocks`를 위에서 아래로 읽는다: `p`(문단, `sentences`), `heading`, `list`(`items`), `fields`(`[이름, 값]` 줄), `table`(`columns`, `rows`), `chat`(`messages`: 말한 사람·시각·내용).
- Part 6: 지문 안의 `[[1]]`~`[[4]]`가 빈칸이고, 문제의 `blank`가 그 번호다. 문장 전체가 `[[n]]`이면 문장을 넣는 문제다.
- Part 7: 문제마다 `stem`(질문)과 `choices`. 지문에 `—[1]—` 같은 표시가 있으면 문장 위치 문제에 쓰는 자리다.

**정답이 들어 있는 파일은 절대 열지 않는다**: `build/reading/out/`, `build/reading/shuffled.json`, `build/reading/rejected.json`,
`build/reading/work/`, `App/Resources/ReadingSets.json`. (열면 검증이 의미 없어진다.)

## 할 일
세트마다 지문을 꼼꼼히 읽고, 문제마다 토익 전문 강사처럼 풀어서 아래를 정한다.
- `answer`: 가장 맞는 보기 위치 0~3.
- `ok`: 아래 중 하나라도 해당하면 `false`, 아니면 `true`.
  1. **지문으로 방어할 수 있는 보기가 둘 이상**이다. 정답보다 "덜 자연스러울" 뿐 틀리지 않은 보기가 있어도 해당한다.
     (Part 6: 그 자리에 넣어도 문법·흐름이 다 되는 보기가 둘. Part 7: 지문 내용과 맞는 보기가 둘, 또는 추론 문제에서 둘 다 끌어낼 수 있음.)
  2. 맞는 보기가 하나도 없다 (지문에 근거가 없거나, 날짜·요일·금액 계산이 지문과 어긋난다).
  3. 지문 자체에 문법 오류나 앞뒤가 안 맞는 정보(날짜, 이름, 금액)가 있어서 문제 풀이에 영향을 준다.
  4. 질문이나 보기가 이상하다 (철자 오류, 같은 뜻의 보기 중복, 질문이 가리키는 말이 지문에 없음).
  5. (Part 7 연계형으로 보이는 문제) 두 지문의 정보가 서로 맞지 않아 답이 안 나온다.
- `issue`: `ok`가 `false`면 한국어로 짧게 이유 (예: "However와 Nevertheless 둘 다 가능", "지문의 요일과 날짜가 안 맞음"). `true`면 `""`.
- `quote`: (Part 7만) 답의 근거로 삼은 지문 문장 하나를 **그대로** 옮긴다(표·양식이면 그 칸 내용). 두 지문을 합쳐 푼 문제는 그중 하나. Part 6은 `""`.

날짜와 요일, 금액 합계, 기간은 실제로 계산해서 확인한다. 흔한 함정: 추론 문제에서 오답도 지문과 모순되지 않음, 사실 확인 문제에서 보기 둘이 지문과 맞음,
동의어 문제에서 보기 둘이 그 문맥에 들어감, Part 6 시제 문제에서 앞뒤 단서가 약함, 문장 삽입에서 다른 문장도 그럴듯함, 접속부사 보기에 같은 뜻이 둘.

## 출력
`/Users/mark/Projects/project-c/build/reading/verify/v{N}.json` — 입력의 문제 순서대로.
```json
[{"id": "s03-02-q1", "answer": 2, "ok": true, "issue": "", "quote": "Please display your staff badge when entering the garage."},
 {"id": "a02-07-q3", "answer": 0, "ok": false, "issue": "will be held와 is being held 둘 다 가능", "quote": ""}]
```
다 쓴 뒤 형식을 검사하고 오류가 0이 될 때까지 고친다.
```
python3 -I /Users/mark/Projects/project-c/Tools/reading/check_verify.py {N}
```
다른 파일은 건드리지 않는다. 임시 파일이 필요하면 `/Users/mark/Projects/project-c/build/reading/work/v{N}/`에만 만든다(그 폴더의 다른 내용은 읽지 않는다).

## 보고
짧게: 검사 결과 한 줄, `ok=false` 개수와 그 문제 id·이유, 눈에 띄는 공통 문제가 있으면 한두 줄.
