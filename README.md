# 플래시카드 (개인용 iPhone 앱)

Anki `.apkg` 덱을 가져와 FSRS-6으로 복습하고, 정해진 시각에 복습 알림을 보내는 개인용 앱.

## 구조

| 경로 | 내용 |
|---|---|
| `AnkiKit/` | UI 없는 순수 로직 (Swift Package, iOS 17 / macOS 14). apkg 파서(신형/구형), 템플릿 렌더러, revlog → FSRS 상태 재구성, 재가져오기 병합, 덱별 한도 큐, 알림 계획 |
| `App/` | 앱 타깃. SwiftData 모델, 화면, 가져오기, 복습 세션, 소리, 알림, 설정 |
| `App/Resources/NoteExtras.json` | ETS(DAY) 노트 3155개의 예문·해석·동의어 (아래 "예문·동의어") |
| `project.yml` | XcodeGen 설정. `Flashcards.xcodeproj`는 여기서 생성한다(git에 넣지 않음) |

- 번들 ID: `com.mark.projectc.flashcards` (바꾸지 말 것 — 바꾸면 재설치 때 데이터가 사라진다)
- `ETS(DAY).apkg`는 55MB라 git에 넣지 않는다(`.gitignore`의 `*.apkg`).

## 빌드와 테스트

```sh
# AnkiKit 유닛 테스트 (시뮬레이터 필요 없음, 루트에 ETS(DAY).apkg가 있으면 통합 테스트도 돈다)
cd AnkiKit && swift test

# Xcode 프로젝트 생성 (project.yml을 바꿨거나 파일을 추가했을 때)
xcodegen generate

# 시뮬레이터 빌드
xcodebuild -project Flashcards.xcodeproj -scheme Flashcards \
  -destination 'platform=iOS Simulator,name=iPhone 17' build
```

`xcodegen generate`를 다시 하면 Xcode에서 고른 서명 팀이 지워진다(`DEVELOPMENT_TEAM`을 비워 두었기 때문). 생성한 뒤 팀을 다시 고른다.

### 디버그 실행 인자 (Debug 빌드에서만)

| 인자 | 동작 |
|---|---|
| `-importPath <경로>` | 실행하자마자 그 apkg를 가져온다 (상대 경로면 앱 홈 기준, 예: `tmp/ETS.apkg`) |
| `-resetData YES` | 저장소와 미디어를 지우고 시작 |
| `-expandAll YES` | 덱 트리를 모두 펼친다 |
| `-openDeck "<덱 이름>"` | 그 덱 공부 화면을 바로 연다 (예: `ETS(DAY)::01.핵심::DAY01`) |
| `-autoShowAnswer <초>` | 첫 카드에서 그 시간 뒤 정답 보기 |
| `-debugActions "answer:3,undo"` | 버튼과 같은 동작을 차례로 실행하고 상태를 콘솔에 출력 |
| `-showSettings YES` / `-showDeckOptions "<덱 이름>"` | 시트를 바로 연다 |
| `-setDefaults "defaultNewCardsPerDay=9999;maximumInterval=21"` | 설정을 저장한다 (다음 실행에도 유지) |
| `-setDeckNewLimit "ETS(DAY)=70"` / `-setDeckReviewLimit "<덱>=<수\|default>"` | 덱별 하루 한도를 저장한다 |
| `-printSettings YES` | 현재 설정, 덱 한도, 오늘 공부 요약을 콘솔에 출력 |
| `-forceNote <노트 ID>` | 첫 카드로 그 노트의 카드를 보여준다 (`-openDeck`과 함께, 화면 확인용) |

실기기에서는 `xcrun devicectl device process launch --console --device <기기> com.mark.projectc.flashcards -- <인자…>`로 넘긴다 (`--` 뒤에).

### 속도 측정

Debug 빌드는 콘솔에 `PERF …` 줄을 남긴다. Release 빌드는 `-perfLog YES`로 실행하면 남긴다. 실기기에서는 위 `devicectl … --console … -- -perfLog YES`로 본다.

- `launch → App.init / container / deckList.onAppear / deckList`: 프로세스 시작부터 각 단계까지
- `open → shown`: 공부 화면을 연 순간부터 첫 카드가 웹뷰에 들어갈 때까지
- `answer → shown 12ms`: 답 버튼을 누르고 다음 카드가 웹뷰에 들어갈 때까지
- `showAnswer → shown`: "정답 보기"부터 뒷면이 들어갈 때까지
- `queue.build`, `card.prepare`, `context.save`, `deckList.reload`, `cache.preload`, `webView.create`: 구간별 시간
- `notifications unchanged`: 알림이 지난번과 같아서 다시 예약하지 않음

Instruments의 Points of Interest에도 같은 구간이 찍힌다(Release 빌드 포함).

iPhone 12 시뮬레이터(Debug)의 2026-12-15 측정에서 덱 목록은 약 375ms에 준비됐다. 실행 직후 덱을 열었을 때 첫 카드는 611ms, 덱 목록에서 2초 기다렸다 열면 82ms였다. 실행 직후 진입과 웹뷰 준비 후 진입은 각각 같은 조건끼리 비교한다.

빠르고 배터리를 덜 쓰는 이유(바꿀 때 지킬 것):
- 카드 목록은 `QueueCardCache`가 메모리에 들고 있다. 카드 일정을 바꾸는 코드를 새로 넣으면 캐시를 고치거나(`update`) 비워야(`invalidate`) 한다. 앱을 켜면 저장소를 연 직후 백그라운드에서 읽기 시작한다(`preload`).
- 카드 웹뷰는 앱 전체에 하나(`CardWebHost`)다. 덱 목록이 뜬 뒤 미리 만들어 두고 공부 화면마다 다시 쓴다. 셸 문서를 한 번만 열고 JavaScript로 내용만 바꾼다(`CardRenderer.shellDocument`).
- 저장, 다음 카드 렌더링, 다음 소리 미리 열기는 카드가 화면에 뜬 뒤에 한다(`ReviewSession.cardDidAppear`).
- 공부 중에는 덱 목록·배지를 다시 계산하지 않는다. 공부 화면을 떠날 때 한 번 한다. 배지는 덱 목록을 계산하면서 구한 값으로, 바뀌었을 때만 시스템에 알린다.
- 주기적으로 깨어나는 타이머를 두지 않는다. 대기·새벽 4시 갱신은 그 시각까지 한 번 잠드는 `.task`로 하고, 대기 화면의 "N분 후"만 그 화면이 떠 있을 때 1분마다 다시 그린다.
- 알림은 예약할 내용이 지난번과 같으면 지우고 다시 넣지 않는다. 앞으로 돌아올 때만(백그라운드 → 앞) 숫자를 다시 계산한다(알림 센터를 내렸다 올리는 것은 제외).
- 예문 파일은 공부 화면을 열 때 백그라운드에서 읽고, 정답을 열 때 붙인다. 오디오 세션은 발음이나 예문을 재생할 때 메인 스레드 밖에서 켜고, 재생이 끝나거나 중단되면 끈다.

### 예문·동의어

덱에는 단어와 뜻만 있어서, 노트마다 토익 예문(1~2개, 품사가 둘이면 품사별로)과 해석, 동의어(0~3개)를 따로 만들어 `App/Resources/NoteExtras.json`에 넣었다(2026-12, Claude 서브 에이전트 8개로 생성하고 자동 검사).

- 노트 ID로 찾는다. 같은 덱을 다시 가져와도 그대로 붙는다. 다른 덱의 노트에는 아무것도 붙지 않는다.
- 형식: `[{"id": 노트 ID, "word": "hold", "examples": [{"en": "A woman is **holding** a cup.", "ko": "…"}], "synonyms": [{"en": "grip", "ko": "쥐다"}]}]`. `**…**`가 강조할 부분이다. 손으로 고쳐도 되고, 빌드하면 앱에 들어간다.
- 뒷면 아래에 덱 카드와 같은 모양의 카드로 붙는다(`NoteExtraRenderer`, 클래스는 모두 `pc-`). 앞면에는 안 나온다.
- 예문 옆 스피커는 기기의 영어 음성으로 읽는다(오프라인). 설정 › 손쉬운 사용 › 읽기 및 말하기 › 음성 › 영어에서 "향상된" 음성을 받으면 그걸 쓴다.
- 설정 › 카드 › "예문·동의어 보기"로 끌 수 있다.
- 공부 화면을 열면 백그라운드에서 미리 읽는다(약 1MB, 시뮬레이터 Debug에서 15~20ms).

## 실기기 설치 (무료 Apple ID)

### 스크립트로 (처음 한 번 Xcode로 설치한 뒤부터)

iPhone을 USB로 연결하고 잠금을 푼 뒤:

```sh
Tools/install-iphone.sh            # Release 빌드 (평소 공부용, 더 빠름)
Tools/install-iphone.sh --debug    # Debug 빌드 (PERF 로그, 디버그 실행 인자)
```

기기를 찾고, 키체인의 Apple Development 인증서에서 서명 팀을 읽고, 필요하면 `xcodegen generate`를 한 뒤 빌드·설치·실행까지 한다. 끝나면 언제까지 열리는지 알려 준다. 7일이 지나 앱이 안 열리면 이것만 다시 실행하면 된다(앱을 지우지 않으므로 데이터가 남는다). 빌드 로그는 `build/install-iphone.log`.

### Xcode로 (처음 설치)

1. Mac에서 `xcodegen generate` 후 `Flashcards.xcodeproj`를 Xcode로 연다.
2. Xcode › Settings › Accounts에 Apple ID를 추가한다.
3. 프로젝트 › 타깃 `Flashcards` › Signing & Capabilities에서 Team을 내 Apple ID(Personal Team)로 고른다. Bundle Identifier는 `com.mark.projectc.flashcards` 그대로 둔다.
4. iPhone을 USB로 연결하고, iPhone에서 설정 › 개인정보 보호 및 보안 › 개발자 모드를 켠다(재시동 필요).
5. Xcode 상단에서 실행 대상을 내 iPhone으로 고르고 ▶︎(Run).
6. 처음 실행할 때 "신뢰하지 않는 개발자"가 뜨면: iPhone 설정 › 일반 › VPN 및 기기 관리 › 내 Apple ID › 신뢰.
7. 7일이 지나 앱이 안 열리면 앱을 **지우지 말고** `Tools/install-iphone.sh`를 실행하거나 5번만 다시 한다. 번들 ID가 같으므로 데이터가 남는다. Xcode ▶︎는 Debug 빌드를 넣는다.

## 확인 체크리스트

### 설치와 가져오기
- [ ] 앱을 처음 열면 알림 권한 팝업이 뜬다 → **허용**
- [ ] Mac Finder에서 `ETS(DAY).apkg` 우클릭 › 공유 › AirDrop › 내 iPhone
- [ ] iPhone에서 열 앱 목록에 "플래시카드"가 나오고, 고르면 앱이 열리며 가져오기 진행률이 보인다
- [ ] "가져오기 완료": 덱 92개 · 노트 3155개, 새로 추가한 카드 3155장, 미디어 3064개, 걸린 시간 (몇 초인지 메모)

### 덱 트리 (Anki와 비교)
- [ ] 최상위에 `ETS(DAY)` 하나만 있고 빈 `Default`는 안 보인다
- [ ] `ETS(DAY)` 아래 `01.핵심` / `02.기본` / `03.만점`, 그 아래 DAY 덱이 각각 30 / 29 / 29개
- [ ] 화살표로 접고 펼 수 있고, 앱을 껐다 켜도 펼침 상태가 남는다
- [ ] 숫자: `ETS(DAY)` 새 카드 20 (파랑), 학습 0 (빨강), 복습 0 (초록). 각 DAY 덱도 새 카드 20

### 카드와 소리
- [ ] `ETS(DAY)`를 누르면 첫 카드 **hold**가 덱 CSS대로 보인다(회색 배경, 둥근 흰 카드, 갈색 "단어" 태그, 큰 굵은 글씨, 재생 버튼)
- [ ] 카드가 뜨자마자 발음이 한 번 나온다
- [ ] 재생 버튼과 툴바의 스피커(다시 듣기) 버튼을 누르면 다시 나온다
- [ ] 무음 스위치를 켠 상태에서도 소리가 난다. 설정에서 "무음 모드에서도 소리 재생"을 끄면 무음일 때 안 난다
- [ ] "정답 보기" → 의미(`v. 들다, 잡다`)가 나오고, 발음이 **다시 나오지 않는다**
- [ ] 의미 카드 아래에 "예문"(강조된 holding, 한국어 해석)과 "동의어"(grip, grasp) 카드가 보이고, 가로로 넘치지 않는다
- [ ] 예문 옆 스피커를 누르면 영어로 읽어 준다. 다음 카드로 넘어가면 멈춘다
- [ ] 설정 › "예문·동의어 보기"를 끄고 공부 화면을 다시 열면 예문 카드가 안 보인다
- [ ] 버튼 위 간격: 다시 1분 · 어려움 6분 · 알맞음 10분 · 쉬움 며칠
- [ ] "알맞음" → 다음 카드로 넘어가며 나오던 소리가 멈추고, 새 카드 숫자 −1, 학습 +1
- [ ] 되돌리기(↶)를 누르면 방금 카드와 숫자가 돌아온다
- [ ] 다크 모드에서도 카드 배경은 밝게 유지된다

### 오늘 공부 요약과 총 카드 수
- [ ] 덱 목록 맨 위 "오늘 공부"에 `새 카드 20장`과 "오늘 공부 시작" 버튼이 보이고, 누르면 `ETS(DAY)` 공부가 바로 열린다
- [ ] "오늘 공부" 아래에 `오늘 N장 공부 · 새 카드 N · 복습 N`과 `전체 진도 N / 3,155장 · N%` 막대가 보인다
- [ ] 덱 이름 아래에 진도가 보인다 (`ETS(DAY)` 0 / 3,155장, `01.핵심` 0 / 1,662장, `DAY01` 0 / 47장)
- [ ] 새 카드 20장을 다 보고 학습 카드까지 끝내면 "오늘 공부 완료"가 뜨고, 다음 날 복습이 있으면 "내일 복습 N장 예정"이 함께 보인다
- [ ] 복습 화면에서 카드가 다 떨어졌을 때도 같은 문구(대기면 "오후 8시 40분에 2장 다시 보기", 끝이면 "오늘 공부 완료")가 보인다

### 한도와 일정
- [ ] `ETS(DAY)`에서 새 카드를 20장 보면 더 안 나온다(학습 카드만 남으면 앞당겨 보여주고, 다 끝나면 "오늘 공부를 마쳤습니다")
- [ ] 덱을 길게 누르거나 왼쪽으로 밀어 "덱 옵션" → 하루 새 카드 수를 바꾸고 저장하면 덱 목록 숫자가 바로 바뀐다. "기본값 사용"으로 되돌릴 수 있다
- [ ] 다음 날(새벽 4시 이후) 열면 새 카드가 다시 20장, 어제 본 카드가 복습(초록)으로 나온다

### 알림과 배지
- [ ] 설정 › 알림 시각을 지금부터 2~3분 뒤로 바꾸고 홈으로 나간다 → 그 시각에 "오늘의 복습 / 복습 N장 · 새 카드 M장" 알림이 오고 아이콘 배지가 바뀐다 (확인 후 오전 9시로 되돌리기)
- [ ] 새 카드를 "알맞음"으로 답하고 바로 홈으로 나가면 약 10분 뒤 "학습 중인 카드" 알림이 온다
- [ ] 앱을 열면 배지가 지금 볼 수 있는 카드 수와 같다

### 재가져오기
- [ ] 몇 장 공부한 뒤 같은 파일을 다시 AirDrop → "새로 추가한 카드 0장 / 학습 상태를 유지한 카드 3155장", 공부한 카드의 일정과 덱 옵션이 그대로다
