# TOEIC Part 5 문제 만들기 (묶음 {CHUNK})

한국인 학습자가 혼자 쓰는 iPhone 토익 앱에 넣을 **Part 5(단문 빈칸 채우기)** 문제 160개를 새로 만든다.
실제 ETS 기출이나 시중 문제집 문제를 옮기지 말고, 토익 출제 유형을 따른 **새 문제**만 만든다.

## 입력
`/Users/mark/Projects/project-c/build/part5/in/spec-{CHUNK}.json`
- `theme`: 이 묶음 문장의 주된 배경. 다른 묶음과 문장이 겹치지 않게 대부분(80% 이상) 이 배경으로 쓴다.
- `counts`: 유형별 문제 수 (합 160). 정확히 맞춘다.
- `vocabWords`: 어휘(vocab) 문제의 정답으로 쓸 단어 64개. **각 단어를 정확히 한 번씩** 정답으로 쓴다.

## 출력
`/Users/mark/Projects/project-c/build/part5/out/{CHUNK}-p1.json` ~ `{CHUNK}-p4.json` 4개 파일, 파일마다 40문제 배열.
- id는 `{CHUNK}-001` ~ `{CHUNK}-160` (p1은 001~040, p2는 041~080 …).
- 유형은 네 파일에 고루 섞는다.
- 다른 파일은 건드리지 않는다. 임시 파일(스크립트 등)이 필요하면 다른 에이전트와 겹치지 않게 `/Users/mark/Projects/project-c/build/part5/work/{CHUNK}/`에만 만든다.

문제 하나의 형식 (키는 정확히 이것만. `noteId`는 vocab 문제에만):
```json
{
  "id": "{CHUNK}-001",
  "type": "pos",
  "sentence": "The new scheduling software will be ------- introduced to all departments over the next three months.",
  "choices": ["gradual", "gradually", "graduality", "gradualness"],
  "answer": 1,
  "ko": "새 일정 관리 소프트웨어는 앞으로 석 달에 걸쳐 모든 부서에 점진적으로 도입될 것이다.",
  "explanation": "be동사와 과거분사 introduced 사이는 동사를 꾸미는 부사 자리이므로 gradually가 정답이다. gradual은 형용사라 동사를 꾸밀 수 없다.",
  "notes": ["형용사, 점진적인", "부사, 점진적으로", "명사, 점진성(드묾)", "명사, 점진성"],
  "skill": "pos.adverb"
}
```
- `sentence`: 자연스러운 미국식 비즈니스 영어, 보통 10~25단어. 빈칸은 대시 7개 `-------` 하나. 문장 부호로 끝난다.
- `choices`: 보기 4개 (A~D 기호 없이 단어만). 서로 다르게.
- `answer`: 정답 보기의 위치 0~3. 보기 순서는 나중에 섞이므로 위치는 상관없다.
- `ko`: 정답을 넣은 문장 전체의 자연스러운 한국어 해석.
- `explanation`: 한국어 1~3문장(260자 이하). **정답의 단서**(빈칸 앞뒤 구조, 시제 표현, 의미 등)를 짚고, 헷갈릴 만한 오답이 왜 틀렸는지 한 가지 이상 말한다. 보기는 섞이므로 "(A)", "B번", "첫 번째 보기"처럼 **위치로 가리키지 말고 단어로** 가리킨다.
- `notes`: `choices`와 같은 순서의 한국어 짧은 설명 4개(각 40자 이하). pos는 "품사, 뜻", verb는 "형태(예: 현재완료 수동)", vocab은 뜻, 나머지는 쓰임을 적는다.
- `noteId` (vocab만): 정답 단어의 `vocabWords[].noteId`.
- `skill`: 세부 유형. `/Users/mark/Projects/project-c/Tools/part5/skills.json`에서 그 `type` 아래 값 중 하나.
  정답을 가르는 포인트로 고른다 (고르는 기준은 `Tools/part5/TAGGER.md`의 "고르는 기준"과 같다).

## 유형
- `vocab` 어휘: 정답은 지정 단어(필요하면 held, arranged처럼 활용형). 네 보기는 **같은 품사·같은 형태**(모두 과거형, 모두 -ly 부사 등)이고 토익 수준 단어. 오답은 문맥·연어(collocation)상 **분명히** 안 맞아야 한다. 정답과 뜻이 비슷한 단어는 오답으로 쓰지 않는다. 지정 단어의 뜻(`meaning`)이 여러 개면 토익에서 흔한 뜻으로 쓴다.
- `pos` 품사: 같은 어근의 파생어 4개 (예: succeed / success / successful / successfully). 문장 구조로 품사 자리가 하나로 정해져야 한다.
- `verb` 동사: 같은 동사의 시제·태·수일치 형태 4개. 시제는 반드시 시간 단서(next week, since 2019, by the time, currently 등)가 문장에 있어야 한다.
- `verbal` 준동사: to부정사·동명사·분사 형태. 구조상 하나만 가능해야 한다.
- `pronoun` 대명사: 인칭·소유·목적·재귀(he/his/him/himself), 또는 those/anyone/each other 등. 가리키는 대상이 분명해야 한다.
- `prepconj` 전치사·접속사: 전치사·접속사·접속부사를 섞는다 (despite / although / however / because of). 빈칸 뒤가 명사구인지 절인지로 구분되게 하거나, 의미로 하나만 맞게 한다.
- `relative` 관계사: who / whom / whose / which / that / what / where 등.
- `comparison` 비교: 원급·비교급·최상급 (than, the most, as … as 같은 단서).

## 정답은 반드시 하나
이 앱에서 가장 중요한 규칙이다. 다 만든 뒤 문제마다 정답을 가리고 다시 풀어 보고, 다른 보기도 말이 되면 고친다. 흔한 함정:
- 명사+명사 복합명사: `the ------- process`에 revision(명사)과 revised(형용사)가 둘 다 들어갈 수 있다. 이런 보기 조합은 피한다.
- 현재분사/과거분사가 둘 다 가능한 자리, 동명사와 명사가 둘 다 가능한 자리.
- that과 which가 둘 다 가능한 제한적 관계절, because와 since처럼 같은 뜻 접속사를 같이 보기에 넣는 것.
- 시간 단서가 없어서 여러 시제가 가능한 문장.
- 어휘 문제에서 정답보다 덜 자연스러울 뿐 틀리지는 않은 오답.

## 검증에서 자주 걸린 것 (처음 1,600문제)
- 보기에 없는 단어(genuines)나 거의 안 쓰는 파생어(durableness, diligentness)를 넣었다. 사전에 흔히 실리는 형태만 쓴다.
- 대명사가 가리키는 사람이 문장에 없거나 어긋났다.
- "upbeat mood가 improved", "The provider will provide"처럼 뜻이 어색하거나 같은 말을 되풀이했다.
- 시간 단서가 약해서 현재/과거, 과거/현재완료가 둘 다 됐다.
- 빈칸 바로 뒤 쉼표·마침표 앞에 공백을 넣었다. `-------,`처럼 붙여 쓴다.

## 그 밖의 규칙
- 실존 회사·브랜드 이름은 쓰지 않는다. 사람 이름과 지명은 다양하게(Ms. Patel, Mr. Okafor, Riverside Library …).
- 같은 문장 틀을 반복하지 않는다 (Please ~ by Friday 같은 문장을 여러 번 쓰지 말 것).
- 난이도는 토익 600~900점 수준을 고루 섞는다. 빈칸 바로 앞뒤만 봐도 풀리는 문제와, 문장 전체를 읽어야 풀리는 문제를 섞는다.
- 한국어 해석과 해설은 자연스럽고 정확해야 한다.

## 검사
파일을 하나 쓸 때마다 검사기를 돌려 오류를 모두 고친다.
```
python3 -I /Users/mark/Projects/project-c/Tools/part5/validate.py /Users/mark/Projects/project-c/build/part5/out/{CHUNK}-p1.json
```
네 파일을 다 쓴 뒤에는 `--final`로 묶음 전체를 검사한다 (유형별 개수, 어휘 단어 64개를 한 번씩 다 썼는지).
```
python3 -I /Users/mark/Projects/project-c/Tools/part5/validate.py --final /Users/mark/Projects/project-c/build/part5/out/{CHUNK}-p*.json
```
오류가 0개가 될 때까지 고친다. 경고는 읽어 보고 정말 문제면 고친다 ("정답이 문장의 다른 곳에도 있음"은 정답을 알려 주는 꼴이니 고친다).

## 보고
끝나면 짧게 보고한다: 검사 결과 한 줄(문제 수, 오류, 경고), 정답이 하나인지 자신 없는 문제가 있으면 그 id와 이유.
