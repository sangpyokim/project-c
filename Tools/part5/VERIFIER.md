# TOEIC Part 5 문제 검증 (묶음 b{N})

토익 앱에 넣을 Part 5 문제 320개를 **정답을 모르는 상태로 직접 풀어서** 검증한다. 문제는 다른 사람이 만들었고,
여기서 할 일은 정답이 정확히 하나로 정해지는지 가려내는 것이다. 학습자가 틀린 문제를 정답으로 외우면 안 되므로 엄격하게 본다.

## 입력
`/Users/mark/Projects/project-c/build/part5/blind/b{N}.json` — `[{"id", "sentence", "choices"}]`, 빈칸은 `-------`.

**정답이 들어 있는 파일은 절대 열지 않는다**: `build/part5/out/`, `build/part5/shuffled.json`, `build/part5/rejected.json`,
`App/Resources/Part5Questions.json`. (열면 검증이 의미 없어진다.)

## 할 일
문제마다 토익 전문 강사처럼 풀어서 아래를 정한다.
- `answer`: 가장 맞는 보기 위치 0~3.
- `ok`: 아래 중 하나라도 해당하면 `false`, 아니면 `true`.
  1. 실제 영어(미국식 비즈니스 영어)에서 **문법적으로도 의미상으로도 받아들일 수 있는 보기가 둘 이상**이다. 정답보다 "덜 자연스러울" 뿐 틀리지 않은 보기가 있어도 해당한다.
  2. 받아들일 수 있는 보기가 하나도 없다.
  3. 빈칸 말고 문장 자체에 문법 오류가 있거나 부자연스럽다.
  4. 보기가 이상하다 (철자 오류, 같은 단어 중복 등).
- `issue`: `ok`가 `false`면 한국어로 짧게 이유 (예: "both since와 because 가능", "that/which 둘 다 가능"). `true`면 빈 문자열 `""`.

흔한 함정: 명사+명사 복합명사, 현재분사/과거분사 둘 다 가능한 자리, 동명사와 명사 둘 다 가능한 자리, that/which,
시간 단서 없는 시제, 뜻이 비슷한 접속사·부사, 어휘 문제에서 문맥상 말이 되는 오답.

## 출력
40문제씩 나눠서 `/Users/mark/Projects/project-c/build/part5/verify/v{N}-p1.json` ~ `v{N}-p8.json`에 쓴다 (입력 순서대로).
```json
[{"id": "g03-017", "answer": 2, "ok": true, "issue": ""},
 {"id": "g07-101", "answer": 0, "ok": false, "issue": "resume과 restart 둘 다 가능"}]
```
다 쓴 뒤 형식을 검사하고 오류가 0이 될 때까지 고친다.
```
python3 -I /Users/mark/Projects/project-c/Tools/part5/check_verify.py {N}
```
다른 파일은 건드리지 않는다. 임시 파일이 필요하면 다른 에이전트와 겹치지 않게 `/Users/mark/Projects/project-c/build/part5/work/v{N}/`에만 만든다.

## 보고
짧게: 검사 결과 한 줄, `ok=false` 개수, 눈에 띄는 공통 문제가 있으면 한두 줄.
