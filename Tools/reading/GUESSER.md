# TOEIC Part 7 문제: 지문 없이 풀리는지 보기

토익 Part 7(독해) 문제는 지문을 읽어야만 풀려야 한다. 여기서는 **지문을 보지 않고 질문과 보기만으로** 답이 보이는 문제를 가려낸다.

## 입력
`/Users/mark/Projects/project-c/build/reading/blind/nopassage.json` — `[{"id", "stem", "choices"}]`. 지문은 없다.

**다른 파일은 열지 않는다**: `build/reading/` 아래의 다른 파일(지문과 정답이 들어 있다)과 `App/Resources/ReadingSets.json`을 열면 검사가 의미 없어진다.

## 할 일
문제마다 질문과 보기만 보고 정한다.
- `answer`: 가장 그럴듯한 보기 위치 0~3 (모르겠어도 하나 고른다).
- `sure`: 지문을 안 봐도 **상식이나 보기의 모양만으로 답이 하나로 보이면** `true`. 예: 나머지 셋이 터무니없다, 정답만 유난히 길거나 구체적이다,
  정답만 조심스러운 말투다, 질문에 답이 들어 있다. 조금이라도 지문 내용에 달려 있으면 `false`. 대부분은 `false`여야 정상이다.

## 출력
`/Users/mark/Projects/project-c/build/reading/verify/guess.json` — 입력 순서대로.
```json
[{"id": "s03-02-q1", "answer": 2, "sure": false}]
```
다 쓴 뒤 형식을 검사한다.
```
python3 -I /Users/mark/Projects/project-c/Tools/reading/check_verify.py guess
```

## 보고
짧게: 검사 결과 한 줄, `sure=true` 개수.
