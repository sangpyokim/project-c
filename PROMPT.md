# 목표
나 혼자 쓸 iPhone 플래시카드 앱을 만든다. App Store 배포는 안 하고, 무료 Apple ID로 Xcode에서 직접 설치한다. 라이선스나 7일 재설치 제약은 신경 쓰지 않는다. 다만 번들 ID는 한 번 정하면 바꾸지 않는다(7일 뒤 Xcode로 다시 설치해도 데이터가 남도록).

꼭 필요한 기능은 세 가지다.
1. Anki에서 내보낸 .apkg 덱 가져오기
2. FSRS 알고리즘으로 복습
3. 복습 알림

# 실제로 공부할 덱: `ETS(DAY).apkg`
프로젝트 루트에 있는 이 파일로 실제 단어 공부를 한다. 이 파일이 가져오기와 렌더링이 꼭 돼야 하는 기준이다. 미리 열어 본 내용은 아래와 같다(직접 다시 확인할 것).
- 신형 포맷이다. zip 안에 `meta`(protobuf, version=3), `collection.anki21b`, `media`, 0~3063 이름의 미디어 파일이 있다. `collection.anki2`는 "최신 Anki로 업데이트하라"는 노트 1개만 든 더미다.
- `collection.anki21b`, `media`, 미디어 파일 전부 zstd로 압축돼 있다. 미디어를 풀면 MP3다(hypertts로 만든 단어 발음).
- 풀린 컬렉션은 schema 18 SQLite다(col.ver = 18).
- 노트 3155개, 카드 3155장, revlog 0개. 모든 카드가 새 카드(type 0, queue 0)이고 cards.data는 `{}`다. 학습 기록은 없다.
- 노트타입은 "ETS 단어" 하나만 쓴다. 필드는 `예문`(영단어 + `[sound:hypertts-….mp3]`)과 `뜻`(예: "v. 들다, 잡다")이다. 템플릿은 "카드 1" 하나다.
  - 앞면: `.card-container > .main-card > .section` 안에 `{{예문}}`
  - 뒷면: 앞면 구조를 `{{FrontSide}}` 없이 다시 쓰고 `{{뜻}}`을 붙인다. `<hr id=answer>`가 없다.
  - CSS는 `.card`, `.main-card`, `.word-text`, `.meaning-text`, `.replay-button svg` 등을 쓴다. 배경과 글자색이 밝은 색으로 고정돼 있다.
- 이 파일에는 Basic, Cloze, Image Occlusion 등 기본 노트타입도 들어 있지만 쓰는 노트는 없다.
- 덱은 빈 `Default`를 빼고 92개다: `ETS(DAY)` 1개, 그 아래 `01.핵심` / `02.기본` / `03.만점` 3개, 그 아래 DAY 덱 88개(핵심 30, 기본 29, 만점 29, 중간에 빠진 DAY가 있다). 카드는 DAY 덱에만 있다(덱당 24~88장).
- 태그 예: `LC::Part01::Day01 핵심어휘::Day01`
- 파일이 55MB라서 git에 넣지 않는다(.gitignore에 `*.apkg` 추가).

# 기술 스택
- iOS 17+, SwiftUI, SwiftData. 프로젝트는 XcodeGen(project.yml)으로 생성한다.
  - xcodegen이 설치돼 있지 않으면 `brew install xcodegen` 해도 되는지 먼저 물어본다.
  - DEVELOPMENT_TEAM은 project.yml에 하드코딩하지 말고 비워 둔다. 서명 팀은 내가 Xcode에서 고른다.
- 구조:
  - `AnkiKit`: 로컬 Swift Package. platforms는 iOS 17과 macOS 14로 잡아서 시뮬레이터 없이 `swift test`로 돌 수 있게 한다. UI 없는 순수 로직만 담는다: apkg 파서(신형/구형), 템플릿 렌더러, revlog → FSRS 상태 재구성, 재가져오기 병합 규칙, 덱별 한도를 반영한 복습 큐 계산. 전부 유닛 테스트를 붙인다.
  - `App`: 앱 타깃. SwiftData 모델, 화면, 가져오기 실행, 복습 세션, 소리 재생, 알림, 설정을 담당한다.
- 의존성:
  - swift-fsrs: https://github.com/open-spaced-repetition/swift-fsrs (from: "6.0.0"). AnkiKit과 App 둘 다 의존한다.
  - ZIPFoundation: https://github.com/weichsel/ZIPFoundation (0.9.x). `FileManager.default.unzipItem(at:to:)`를 쓴다.
  - zstd: https://github.com/facebook/zstd (from: "1.6.0", product `libzstd`). iOS의 Compression 프레임워크는 zstd를 지원하지 않는다. SwiftPM으로 안 붙으면 방법을 정하기 전에 물어본다.
  - SQLite는 시스템 `SQLite3` 모듈을 쓰고, 읽기 전용(`SQLITE_OPEN_READONLY`)으로 연다.
- 코드를 짜기 전에 swift-fsrs 소스를 직접 읽고 API를 확인할 것. 내가 파악한 API는 아래와 같고, 실제와 다르면 실제 API를 따르고 차이를 알려준다.
  - `FSRS(parameters: FSRSParameters(requestRetention:, maximumInterval:, w: FSRSDefaults.defaultWv6, enableFuzz: true, enableShortTerm: true, learningSteps: ["1m","10m"], relearningSteps: ["10m"]))`
  - `w`가 21개면 FSRS-6로 동작한다.
  - `try fsrs.next(card:now:grade:)`는 `.card`와 `.log`를 돌려준다.
  - `try fsrs.repeat(card:now:)[.good]?.card.due`로 버튼별 다음 간격을 미리 볼 수 있다.
  - `Card`의 필드: due, stability, difficulty, elapsedDays, scheduledDays, learningSteps, reps, lapses, state(CardState), lastReview
  - FSRS 모듈에 `Card`, `ReviewLog`라는 타입이 있으니, 내 SwiftData 모델은 이름이 겹치지 않게 짓는다(예: StudyCard, ReviewRecord).

# apkg 가져오기
신형과 구형 포맷을 둘 다 지원한다. 내 파일은 신형이다.

## 읽을 컬렉션 고르기
1. `collection.anki21b`가 있으면 신형이다. zstd를 풀어 임시 파일로 쓴 뒤 연다.
2. 없으면 `collection.anki21`(schema 11)을 읽는다.
3. 그것도 없으면 `collection.anki2`를 읽는다.
- 프레임에 원본 크기가 안 적혀 있을 수 있으니 zstd는 스트리밍 API(`ZSTD_decompressStream`)로 푼다.

## 신형 (meta version 3, schema 18)
- `meta`: protobuf. field 1 = version (1 legacy1, 2 legacy2, 3 latest). version 3이면 `media`와 미디어 파일도 zstd 압축이다.
- `media`: zstd를 푼 protobuf `MediaEntries { repeated MediaEntry entries = 1 }`, `MediaEntry { string name = 1; uint32 size = 2; bytes sha1 = 3 }`. i번째 entry가 zip 안의 파일 `"i"`이다.
- SQLite 연결 직후 `unicase` collation을 등록한다(`sqlite3_create_collation_v2`, 대소문자 무시 비교). 안 하면 fields/templates 조회가 "no query solution"이나 "no such collation sequence: unicase"로 실패한다. 실제로 겪었다.
- 노트타입, 필드, 템플릿, 덱은 col 테이블 JSON이 아니라 각각의 테이블에 있다. config 컬럼은 protobuf라서 필요한 필드만 읽는 작은 protobuf 리더를 AnkiKit에 만든다.
  - `notetypes(id, name, config)`: config field 1 = kind(0 일반, 1 cloze, 없으면 0), field 3 = css
  - `fields(ntid, ord, name)`
  - `templates(ntid, ord, name, config)`: config field 1 = qfmt, field 2 = afmt
  - `decks(id, name, kind)`: name의 계층 구분자는 `\x1f`이다(`::` 아님). kind field 1이면 일반 덱, field 2면 필터 덱이고 필터 덱은 뺀다.
- notes, cards, revlog 테이블과 col.crt는 구형과 같다.

## 구형 (schema 11)
- Anki에서 "Support older Anki versions"를 켜고 내보낸 경우다. `media`는 JSON(예: {"0":"a.jpg"})이고, 미디어 파일은 압축돼 있지 않다.
- `col`: crt, models(JSON), decks(JSON)
  - models JSON 형태: {id: {name, type(0 일반 / 1 cloze), flds[{name, ord}], tmpls[{name, ord, qfmt, afmt}], css}}
  - decks JSON 형태: {id: {name("부모::자식"), dyn}}. dyn=1인 필터 덱은 뺀다.

## 공통
- 테이블:
  - `notes`: id, mid, flds(필드 구분자 \x1f), tags
  - `cards`: id, nid, did, ord, type, queue, due, ivl, factor, reps, lapses, odue, odid, data
  - `revlog`: id(ms 타임스탬프), cid, ease(0~4), ivl, lastIvl, factor, time, type
- 덱 이름은 앱 안에서 `부모::자식` 형태로 통일한다.
- 카드도 없고 하위 덱도 없는 덱(예: 빈 `Default`)은 목록에 보이지 않게 한다.
- 카드가 필터 덱에 들어가 있으면(odid != 0) did와 due 대신 odid와 odue를 쓴다.
- cards.type 매핑: 0 새 카드 → .new, 1 학습 → .learning, 2 복습 → .review, 3 재학습 → .relearning
- due 해석:
  - type 0(새 카드): due는 새 카드 순서 번호다.
  - 값이 1e9보다 크면: unix 초 단위 시각이다(당일 학습 카드).
  - 그 외: 날짜 번호다. 실제 날짜는 crt + due × 86400.
- queue가 -1이면 일시정지(suspended)로 유지하고 큐에서 뺀다. -2, -3(묻어두기)은 일반 카드로 취급한다.
- 기존 학습 기록 이어받기(내 파일에는 기록이 없지만, 나중에 다른 덱을 가져올 때를 위해 구현한다):
  - 카드별로 revlog를 id 순서로 돌면서, ease 1~4인 기록을 `fsrs.next(card:now:grade:)`에 넣어 FSRS 기억 상태를 재구성한다. now는 revlog id / 1000 시각이다.
  - ease가 0인 수동 기록 중 ivl이 0이면 카드 초기화로 보고 상태를 리셋한다.
  - 재구성 결과에서는 stability, difficulty, reps, lapses, lastReview만 가져온다. state와 due는 Anki cards 행 값을 그대로 쓴다. 가져오자마자 복습 일정이 바뀌면 안 된다.
  - revlog가 없고 복습 카드라면 cards.data의 FSRS JSON {"s","d"}를 쓴다. 그것도 없으면 stability = ivl, difficulty = 5로 근사한다.
  - 가져온 revlog는 ReviewRecord로도 저장한다(가져온 기록이라는 표시, revlog id로 중복 방지).
- 같은 덱을 다시 가져올 때: 노트 내용과 노트타입은 갱신하고, 이미 있는 카드의 학습 상태와 내가 바꾼 덱별 한도는 유지하며, 새 카드만 추가한다. 이 병합 규칙은 AnkiKit에 순수 함수로 두고 테스트한다.
- ID 컬럼은 `@Attribute(.unique)`로 두고, 재가져오기 때는 기존 ID를 Set으로 한 번에 읽어서 비교한다.
- 미디어 파일은 Application Support/Media 폴더에 원래 파일 이름으로 저장한다(신형은 zstd를 풀어서 저장). 같은 이름이 있으면 덮어쓴다. 내 파일에는 미디어가 3064개 있다.
- 가져오는 경로는 두 가지다.
  - 앱 안의 fileImporter. `startAccessingSecurityScopedResource()`로 열고 임시 폴더에 복사한 뒤 처리한다.
  - Mac에서 AirDrop으로 보내거나 파일 앱에서 "열기"로 여는 경우. Info.plist에 .apkg용 UTImportedTypeDeclarations(확장자 apkg, public.data 준수)와 CFBundleDocumentTypes를 등록하고, LSSupportsOpeningDocumentsInPlace는 NO로 둔다. `.onOpenURL`로 받는다.
- 가져오기는 @ModelActor로 백그라운드에서 돌린다.
  - 진행률은 미디어 풀기와 카드 저장을 합쳐서 보여준다.
  - 일정 개수(예: 500개)마다 나눠서 저장한다.
  - 실패하면 한국어로 원인을 보여준다.
  - 끝나면 임시 파일을 지운다.

# 카드 렌더링 (AnkiKit)
- 템플릿 선택: 일반 노트타입은 card.ord에 맞는 템플릿, cloze 노트타입은 항상 ord 0 템플릿을 쓴다.
- Anki 템플릿 문법:
  - `{{Field}}`, `{{FrontSide}}`, `{{#F}}…{{/F}}`, `{{^F}}…{{/F}}`
  - 필드 이름은 한글일 수 있다(`{{예문}}`, `{{뜻}}`). 공백이 들어간 이름도 있다(`{{Add Reverse}}`).
  - 섹션의 "비어 있음"은 HTML 태그와 공백을 걷어낸 뒤 판단한다.
  - 필터는 체인으로 쓸 수 있고(예: `{{text:hint:F}}`) 오른쪽부터 적용한다. 지원할 필터: text, hint, cloze, furigana, kana, kanji
  - type과 tts 필터는 빈 문자열로 렌더링한다.
  - 특수 필드: Tags, Type, Deck, Subdeck, Card
  - 모르는 필드는 빈 문자열로 렌더링한다.
- Cloze:
  - 문법은 `{{c1::답::힌트}}`이고, 카드의 ord = cloze 번호 - 1이다.
  - 앞면에서 현재 카드 번호의 cloze는 전부 `<span class="cloze">[...]</span>`로 가린다. 힌트가 있으면 `[힌트]`로 보여준다.
  - 뒷면에서는 같은 자리에 `<span class="cloze">답</span>`을 보여준다.
  - 다른 번호의 cloze는 앞뒷면 모두 답 텍스트를 그냥 보여준다.
- HTML 문서 구성:
  - 노트타입 css를 `<style>`로 넣고, body에 class="card"를 준다.
  - 다크 모드면 `nightMode night_mode` 클래스를 추가한다. 내 덱 CSS처럼 배경이 밝은 색으로 고정돼 있으면 그대로 둔다.
  - viewport meta(`width=device-width, initial-scale=1`)를 넣는다.
- 소리:
  - `[sound:x.mp3]`는 Anki와 같은 마크업의 재생 버튼으로 바꾼다. `<a class="replay-button soundLink">` 안에 svg 재생 아이콘을 넣어서, 덱 CSS(`.replay-button svg`)가 그대로 먹게 한다.
  - 버튼은 WKScriptMessageHandler로 앱에 알리고, 재생은 앱에서 AVAudioPlayer로 한다.
  - 자동 재생: 화면이 뜨면 그 면의 소리를 순서대로 재생한다(설정으로 끌 수 있다).
  - 뒷면에서는 앞면에 나온 소리 파일을 다시 자동 재생하지 않는다. `{{FrontSide}}`로 들어왔든, 내 덱처럼 `{{예문}}`을 뒷면에 다시 써서 들어왔든 파일 이름으로 비교해서 뺀다.
  - 다음 카드로 넘어가면 재생 중인 소리를 멈춘다.
  - 복습 화면 툴바에 "다시 듣기" 버튼을 둔다. 지금 보이는 면의 소리를 처음부터 다시 재생한다.
  - AVAudioSession 카테고리는 설정을 따른다. "무음 모드에서도 재생"이 켜져 있으면 `.playback`, 꺼져 있으면 `.ambient`.
- WKWebView 설정:
  - `loadHTMLString`에 file baseURL을 줘도 로컬 이미지가 안 뜬다. HTML을 Media 폴더에 고정 이름(예: `_card.html`)의 파일로 쓰고 `loadFileURL(_:allowingReadAccessTo:)`로 연다. 이미지 src는 Media 폴더 기준 상대 경로로 둔다.
  - 뒷면에서는 `#answer`가 있으면 그 위치로 스크롤한다. 내 덱처럼 없으면 스크롤하지 않는다.

# 복습 로직
- 하루의 시작은 새벽 4시(로컬 시간)다.
- 하루 한도는 덱마다 따로 둔다(Anki v3 방식).
  - 덱마다 "하루 새 카드 수"와 "하루 복습 수"를 가진다. 값이 없으면 설정의 기본값을 쓴다.
  - 덱의 오늘 한 개수: 오늘 새벽 4시 이후 ReviewRecord 중 그 덱과 하위 덱에 속한 카드의 기록. stateBefore가 review면 복습 수, new면 새 카드 수에 넣는다.
  - 덱 D를 공부할 때, 하위 덱 C의 카드는 D에서 C까지 경로에 있는 모든 덱의 남은 한도가 1 이상일 때만 나온다. 세션 전체는 D의 남은 한도를 넘지 않는다.
  - 예: `ETS(DAY)` 새 카드 20, 각 DAY 덱 새 카드 20이면, `ETS(DAY)`를 공부할 때 하루 새 카드는 전체 20장이다.
  - 덱 목록의 파랑/빨강/초록 숫자도 이 한도를 반영해서 계산한다.
- 다음에 보여줄 카드 우선순위:
  1. 학습 중 카드: due가 지금부터 20분 이내인 learning/relearning 카드
  2. 복습 카드: 다음 새벽 4시 전에 due인 카드. 남은 복습 한도까지만
  3. 새 카드: 남은 새 카드 한도까지만. Anki의 새 카드 순서(due 번호) 대로
- 남은 카드가 나중에 다시 볼 학습 카드뿐이면 "N분 후 다시" 대기 화면을 보여준다.
- 정답 보기를 누르면 Again/Hard/Good/Easy 버튼이 나오고, 각 버튼에 다음 간격을 미리 표시한다(1시간 미만 "N분", 1일 미만 "N시간", 30일 미만 "N일", 그 이상 "N.N개월"/"N.N년").
- 상위 덱을 공부하면 하위 덱 카드도 포함한다.
- 답할 때마다 ReviewRecord(cardId, deckId, reviewedAt, rating, stateBefore, stability, difficulty)를 저장한다. 오늘 한 개수를 세는 데 쓰고, 나중에 FSRS 파라미터를 최적화할 때도 쓴다.
- 마지막 답변 되돌리기(Undo)는 있으면 좋다. 답하기 전 카드 상태를 저장해 두고, 되돌리면 그 상태로 복원하고 ReviewRecord를 지운다.
- SwiftData 모델끼리는 relationship 대신 Int64 ID로 연결한다. predicate가 단순해지고 가져오기도 빠르다.
- 설정이 바뀌면 FSRS 인스턴스를 새로 만든다. 이미 잡힌 due는 바꾸지 않는다.

# 덱 목록 화면
- 덱이 3단계로 92개라서 접고 펼 수 있는 트리로 보여준다. 펼침 상태는 기억한다.
- 각 줄에 새 카드/학습/복습 개수를 Anki처럼 파랑/빨강/초록으로 표시한다.
- 덱을 누르면 그 덱(하위 덱 포함) 공부를 시작한다.
- 길게 누르거나 스와이프하면 "덱 옵션" 시트가 열리고, 그 덱의 하루 새 카드 수와 하루 복습 수를 바꿀 수 있다. "기본값 사용"도 고를 수 있다.

# 알림
- 첫 실행 때 알림 권한(.alert, .sound, .badge)을 요청한다.
- 앱이 백그라운드로 갈 때, 가져오기가 끝났을 때, 공부를 마쳤을 때마다:
  1. 기존에 예약된 알림을 모두 지운다.
  2. 앞으로 7일 동안 사용자가 설정한 시각에 "복습 N장 · 새 카드 M장" 알림을 예약한다.
     - N과 M은 최상위 덱들의 덱별 한도를 반영해서 합친다.
     - N: 그날 하루가 끝날 때(다음 날 새벽 4시)까지 due인 복습 카드 수. 밀린 카드도 포함한다.
     - M: 그날 새로 볼 수 있는 새 카드 수
     - 둘 다 0인 날, 그리고 오늘인데 알림 시각이 이미 지났으면 건너뛴다.
     - 알림마다 content.badge에 그날 볼 카드 수를 넣어서, 앱을 안 열어도 배지가 맞게 바뀌게 한다.
  3. 오늘 다시 볼 학습 카드가 남아 있으면, 가장 빠른 카드의 due 시각에 알림을 하나 더 예약한다.
- 앱 안에서는 아이콘 배지를 지금 볼 수 있는 카드 수로 맞춘다(`setBadgeCount`).

# 설정 (AppStorage)
- 기본 하루 새 카드 수: 20 (덱 옵션에서 따로 정하지 않은 덱에 적용)
- 기본 하루 복습 수: 200
- 목표 기억률(desired retention): 0.9
- 최대 간격: 36500일
- 알림 시각: 오전 9시
- 소리 자동 재생: 켬
- 무음 모드에서도 소리 재생: 켬

# 진행 방식
- 먼저 계획을 보여주고, 아래 마일스톤 순서대로 진행한다. 마일스톤마다 빌드와 테스트가 통과한 걸 확인하고 다음으로 넘어간다.
- 시작할 때 `git init` 하고(.gitignore에 `*.apkg`, DerivedData, .build 포함), 마일스톤이 끝날 때마다 커밋한다.
  1. AnkiKit과 유닛 테스트(`swift test`).
     - 테스트용 apkg는 바이너리 파일로 커밋하지 말고, 테스트 코드에서 만든다. SQLite3로 DB를 만들고, 신형은 libzstd로 압축하고, ZIPFoundation으로 묶는다. 신형과 구형을 둘 다 만든다.
     - 검증할 것: 포맷 판별과 우선순위, 신형의 meta/media protobuf와 zstd 풀기, unicase collation, `\x1f` 덱 이름, due 변환(새 카드/당일 학습/복습/필터 덱/일시정지), revlog 재생(초기화 기록 포함)과 cards.data 대체 경로, 재가져오기 병합, 템플릿(한글 필드, 조건부 섹션, 필터 체인, 모르는 필드), cloze(힌트, 여러 번호, 같은 번호 여러 개, cloze 노트타입 템플릿 선택), sound 치환과 뒷면 중복 소리 제외, 덱별 한도(부모/자식 한도 겹침)와 큐 우선순위, 새벽 4시 경계.
     - 통합 테스트: 프로젝트 루트에 `ETS(DAY).apkg`가 있으면 실제로 파싱해서 노트 3155개, 카드 3155장, 덱 92개(빈 Default 제외), 카드가 있는 덱 88개, 미디어 3064개, 첫 카드의 앞면 HTML에 `hold`와 재생 버튼이 있는지 확인한다. 파일이 없으면 테스트를 건너뛴다.
  2. 가져오기와 덱 목록. 시뮬레이터에서 `ETS(DAY).apkg`를 실제로 가져와서 덱 트리와 숫자를 화면으로 확인한다. 가져오는 데 걸린 시간도 알려준다.
  3. 복습 화면, FSRS 연동, 소리. 시뮬레이터에서 첫 카드의 앞뒷면을 스크린샷으로 확인한다. 덱 CSS가 적용됐는지, 재생 버튼이 보이는지, 뒷면에서 소리가 두 번 나지 않는지 본다.
  4. 알림과 배지
  5. 설정 화면과 덱 옵션
- 앱 타깃 빌드와 확인은 iOS 시뮬레이터에서 한다(`xcodebuild -scheme … -destination 'platform=iOS Simulator,…'`).
- 설계를 크게 바꿔야 하면 먼저 물어본다.

# 범위 밖
동기화, 앱 안에서 카드 편집, 애드온, MathJax, 정답 타이핑, Image Occlusion, App Store 배포

# 완료 기준
`ETS(DAY).apkg`를 AirDrop으로 아이폰에 보내 가져왔을 때:
- 덱 트리가 Anki와 같다.
- 카드가 덱 CSS대로 보이고, 단어 발음이 자동 재생된다.
- 새 카드가 덱별 한도에 맞게 나오고 FSRS로 일정이 잡힌다.
- 알림이 정해진 시각에 온다.

실기기 확인은 내가 직접 한다. 마지막에 내가 따라 할 확인 순서(Xcode에서 실기기 설치, AirDrop으로 덱 보내기, 확인할 항목)를 체크리스트로 정리해 준다.
