import SwiftUI
import SwiftData
import AnkiKit
import FSRS

struct ReviewView: View {
    let deckId: Int64

    @Environment(\.modelContext) private var context
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppEvents.self) private var events
    @AppStorage(SettingsKey.autoplaySound) private var autoplaySound = true
    @AppStorage(SettingsKey.playInSilentMode) private var playInSilentMode = true

    @State private var session: ReviewSession?
    @State private var audio = AudioPlayer()
    @State private var clock = TransitionClock()
    @State private var now = Date()

    private let ticker = Timer.publish(every: 15, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            if let session {
                content(session)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(session?.deckName ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    replay()
                } label: {
                    Image(systemName: "speaker.wave.2")
                }
                .accessibilityLabel("다시 듣기")
                .accessibilityIdentifier("replay")
                .disabled(session?.currentSounds.isEmpty ?? true)

                Button {
                    audio.stop()
                    session?.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .accessibilityLabel("되돌리기")
                .accessibilityIdentifier("undo")
                .disabled(!(session?.canUndo ?? false))
            }
        }
        .onAppear {
            audio.configureSession(playInSilentMode: playInSilentMode)
            if session == nil {
                let newSession = ReviewSession(deckId: deckId, context: context)
                newSession.setNightMode(colorScheme == .dark)
                newSession.loadNext()
                session = newSession
            }
        }
        .onDisappear {
            audio.stop()
            session?.flushSave()
            // 덱 목록·배지·알림은 공부 화면을 떠날 때 한 번만 다시 계산한다.
            if (session?.reviewedCount ?? 0) > 0 {
                events.studyFinished()
            }
        }
        .onChange(of: colorScheme) { _, scheme in
            session?.setNightMode(scheme == .dark)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { session?.flushSave() }
        }
        .onChange(of: session?.phase) { _, phase in
            if phase == .finished, (session?.reviewedCount ?? 0) > 0 {
                events.studyFinished()
            }
        }
        #if DEBUG
        .task { await runDebugActions() }
        #endif
        .onReceive(ticker) { date in
            now = date
        }
        // 대기 시간이 끝나면 다음 카드를 불러온다.
        .task(id: waitingUntil) {
            guard let until = waitingUntil else { return }
            let delay = until.timeIntervalSinceNow
            if delay > 0 { try? await Task.sleep(for: .seconds(delay + 1)) }
            guard !Task.isCancelled else { return }
            now = Date()
            session?.loadNext()
        }
        // 앱에 다시 돌아왔거나 데이터가 바뀌면 대기·완료 상태를 다시 계산한다.
        .onChange(of: events.dataVersion) {
            switch session?.phase {
            case .waiting, .finished:
                now = Date()
                session?.loadNext()
            default:
                break
            }
        }
    }

    @ViewBuilder
    private func content(_ session: ReviewSession) -> some View {
        switch session.phase {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .question, .answer:
            countsBar(session)
            CardWebView(
                pageID: session.pageID,
                page: session.page,
                mediaDirectory: AppPaths.media,
                onSoundTap: { name in audio.play([name], in: AppPaths.media) },
                onShown: {
                    clock.end()
                    autoplay(session)
                    // 화면에 뜬 뒤: 저장, 다음 카드 준비, 다음 소리 미리 열기
                    let upcoming = Perf.measure("cardDidAppear") { session.cardDidAppear() }
                    audio.preload(upcoming, in: AppPaths.media)
                }
            )
            .id("card")
            bottomBar(session)
        case .waiting(let until):
            waitingView(until: until)
        case .finished:
            finishedView(session)
        case .failed(let message):
            ContentUnavailableView("오류", systemImage: "exclamationmark.triangle", description: Text(message))
        }
    }

    private func countsBar(_ session: ReviewSession) -> some View {
        HStack(spacing: 18) {
            count(session.counts.newCount, DeckCountColors.new, current: session.currentKind == .new)
                .accessibilityIdentifier("countNew")
            count(session.counts.learningCount, DeckCountColors.learning, current: session.currentKind == .learning)
                .accessibilityIdentifier("countLearning")
            count(session.counts.reviewCount, DeckCountColors.review, current: session.currentKind == .review)
                .accessibilityIdentifier("countReview")
        }
        .font(.subheadline.monospacedDigit())
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private func count(_ value: Int, _ color: Color, current: Bool) -> some View {
        Text("\(value)")
            .foregroundStyle(color)
            .underline(current)
            .fontWeight(current ? .bold : .regular)
    }

    @ViewBuilder
    private func bottomBar(_ session: ReviewSession) -> some View {
        Group {
            if session.phase == .question {
                Button {
                    showAnswerTapped()
                } label: {
                    Text("정답 보기")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("showAnswer")
            } else {
                HStack(spacing: 8) {
                    ForEach(session.previews) { preview in
                        Button {
                            answerTapped(preview.rating)
                        } label: {
                            VStack(spacing: 2) {
                                Text(preview.intervalText)
                                    .font(.caption.monospacedDigit())
                                Text(Self.label(for: preview.rating))
                                    .font(.subheadline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity, minHeight: 50)
                        }
                        .buttonStyle(.bordered)
                        .tint(Self.color(for: preview.rating))
                        .accessibilityIdentifier("rating\(preview.rating.rawValue)")
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var waitingUntil: Date? {
        if case .waiting(let until) = session?.phase { return until }
        return nil
    }

    private func waitingView(until: Date) -> some View {
        let minutes = max(1, Int(ceil(until.timeIntervalSince(now) / 60)))
        return ContentUnavailableView {
            if let next = session?.summary?.nextLearning {
                NextLearningLabel(next: next)
            } else {
                Label("\(minutes)분 후 다시", systemImage: "hourglass")
            }
        } description: {
            Text("지금은 볼 카드가 없습니다. 약 \(minutes)분 뒤에 학습 중인 카드를 다시 보여드릴게요.")
        }
    }

    private func finishedView(_ session: ReviewSession) -> some View {
        var lines: [String] = []
        if let summary = session.summary, let tomorrow = StudySummaryText.tomorrow(summary) {
            lines.append(tomorrow)
        }
        lines.append(session.reviewedCount > 0 ? "이번에 \(session.reviewedCount)장을 공부했습니다." : "이 덱에는 지금 볼 카드가 없습니다.")
        return ContentUnavailableView {
            Label("오늘 공부 완료", systemImage: "checkmark.seal.fill")
        } description: {
            Text(lines.joined(separator: "\n"))
        }
    }

    // MARK: 버튼

    private func showAnswerTapped() {
        guard let session, session.phase == .question else { return }
        clock.begin("showAnswer")
        audio.stop()
        Perf.measure("session.showAnswer") { session.showAnswer() }
    }

    private func answerTapped(_ rating: Rating) {
        guard let session, session.phase == .answer else { return }
        clock.begin("answer")
        audio.stop()
        // 덱 목록·배지는 여기서 다시 계산하지 않는다(화면을 떠날 때 한 번). 카드마다 하면 넘김이 느려진다.
        Perf.measure("session.answer") { session.answer(rating) }
    }

    // MARK: 소리

    private func autoplay(_ session: ReviewSession) {
        print("CARD_SHOWN side=\(session.phase == .answer ? "answer" : "question") autoplay=\(session.autoplaySounds) all=\(session.currentSounds)")
        guard autoplaySound else { return }
        audio.play(session.autoplaySounds, in: AppPaths.media)
    }

    private func replay() {
        guard let session else { return }
        audio.play(session.currentSounds, in: AppPaths.media)
    }

    #if DEBUG
    /// 시뮬레이터 확인용 실행 인자
    /// -autoShowAnswer <초>        : 첫 카드에서 그 시간 뒤 "정답 보기"
    /// -debugActions "answer:3,undo,wait:2" : 버튼과 같은 동작을 차례로 실행하고 상태를 출력
    private func runDebugActions() async {
        let defaults = UserDefaults.standard
        let delay = defaults.double(forKey: "autoShowAnswer")
        if delay > 0 {
            try? await Task.sleep(for: .seconds(delay))
            audio.stop()
            session?.showAnswer()
        }
        guard let script = defaults.string(forKey: "debugActions"), !script.isEmpty else { return }
        try? await Task.sleep(for: .seconds(2))
        logDebugState("start")
        for action in script.split(separator: ",").map(String.init) {
            let parts = action.split(separator: ":").map(String.init)
            switch parts.first {
            case "show":
                showAnswerTapped()
            case "answer":
                if session?.phase == .question {
                    showAnswerTapped()
                    try? await Task.sleep(for: .seconds(0.5))
                    logDebugState("show")
                }
                if let value = parts.dropFirst().first.flatMap(Int.init), let rating = Rating(rawValue: value) {
                    answerTapped(rating)
                }
            case "undo":
                audio.stop()
                session?.undo()
            case "wait":
                let seconds = parts.dropFirst().first.flatMap(Double.init) ?? 1
                try? await Task.sleep(for: .seconds(seconds))
            default:
                break
            }
            try? await Task.sleep(for: .seconds(1))
            logDebugState(action)
        }
    }

    private func logDebugState(_ step: String) {
        guard let session else { return }
        let buttons = session.previews.map { "\(Self.label(for: $0.rating))=\($0.intervalText)" }.joined(separator: " ")
        print("DEBUG_STATE step=\(step) phase=\(session.phase) card=\(session.currentCardId.map(String.init) ?? "-") new=\(session.counts.newCount) learning=\(session.counts.learningCount) review=\(session.counts.reviewCount) undo=\(session.canUndo) reviewed=\(session.reviewedCount) buttons=[\(buttons)]")
    }
    #endif

    static func label(for rating: Rating) -> String {
        switch rating {
        case .again: return "다시"
        case .hard: return "어려움"
        case .good: return "알맞음"
        case .easy: return "쉬움"
        case .manual: return ""
        }
    }

    static func color(for rating: Rating) -> Color {
        switch rating {
        case .again: return .red
        case .hard: return .orange
        case .good: return .green
        case .easy: return .blue
        case .manual: return .gray
        }
    }
}
