# Part 5 문제 세부 유형 붙이기 (묶음 t{N})

토익 앱의 "약점 분석"에 쓸 세부 유형을 문제마다 하나씩 붙인다. 학습자가 어떤 문법 포인트에서 자주 틀리는지
보여 주는 데 쓰이므로, **이 문제를 풀 때 정답을 가르는 결정적인 포인트**로 고른다.

## 입력
`/Users/mark/Projects/project-c/build/part5/tag/in-t{N}.json`
— `[{"id", "type", "sentence", "choices", "answer"(정답 위치), "answerNote"(정답 보기 설명), "explanation"}]`

세부 유형 목록: `/Users/mark/Projects/project-c/Tools/part5/skills.json` (`type`마다 고를 수 있는 세부 유형).
문제의 `type` 아래에 있는 세부 유형 중에서만 고른다.

## 고르는 기준
- `vocab`: **정답 단어의 품사**로 고른다 (held → vocab.verb, readily → vocab.adverb).
- `pos`: **빈칸이 요구하는 품사 자리**로 고른다. 명사를 꾸미는 과거분사·현재분사(형용사 역할)는 pos.adjective.
  be동사 뒤 보어 자리의 형용사도 pos.adjective. 동사원형·동사 자리는 pos.verb.
- `verb`: 보기들이 무엇으로 갈리는지 본다. 시간 단서로 시제를 고르면 verb.tense, 능동/수동이 갈리면 verb.voice,
  단수/복수 동사가 갈리면 verb.agreement, 가정법이나 request/suggest that 뒤 동사원형이면 verb.mood.
  둘 이상이 섞여 있으면 해설이 근거로 든 쪽 (예: "주어가 사물이라 수동태" → verb.voice).
- `verbal`: 정답 형태와 해설로 고른다. 전치사 뒤 -ing, 동명사 주어·목적어는 verbal.gerund, 명사를 꾸미는 분사와
  분사구문은 verbal.participle, to부정사는 verbal.infinitive.
- `pronoun`: 정답이 he/his/him/hers 같은 격이면 pronoun.case, -self면 pronoun.reflexive, those/one/anyone/each other
  같은 말이면 pronoun.indefinite.
- `prepconj`: **정답의 역할**로 고른다. 뒤에 명사구가 오는 전치사(despite, during, because of, by, until + 명사)는
  prepconj.preposition, 뒤에 절이 오는 접속사(although, because, unless, once, until + 절)는 prepconj.conjunction,
  세미콜론·마침표 뒤 however·therefore 같은 말은 prepconj.adverb, but/or/and/nor나 either … or 같은 짝은 prepconj.correlative.
- `relative`: who/whom/which/that은 relative.pronoun, whose는 relative.whose, what·whoever·whatever는 relative.what,
  where/when/why는 relative.adverb.
- `comparison`: as … as는 comparison.positive, -er/more/less + than은 comparison.comparative, -est/most/least는 comparison.superlative.

## 출력
100문제씩 나눠서 `/Users/mark/Projects/project-c/build/part5/tag/out-t{N}-p1.json`, `-p2.json` … 에 쓴다 (입력 순서대로).
```json
[{"id": "g03-017", "skill": "pos.adverb"}, {"id": "g07-101", "skill": "verb.voice"}]
```
다 쓴 뒤 검사하고 오류가 0이 될 때까지 고친다.
```
python3 -I /Users/mark/Projects/project-c/Tools/part5/check_tags.py {N}
```
다른 파일은 건드리지 않는다. 임시 파일이 필요하면 다른 에이전트와 겹치지 않게
`/Users/mark/Projects/project-c/build/part5/work/t{N}/`에만 만든다.

## 보고
짧게: 검사 결과 한 줄, 고르기 애매했던 문제가 많았던 경우만 한두 줄.
