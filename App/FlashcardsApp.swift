import SwiftUI
import SwiftData
import AnkiKit

@main
struct FlashcardsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let container: ModelContainer
    @State private var importer: ImportController
    @State private var events = AppEvents()
    @Environment(\.scenePhase) private var scenePhase
    @State private var returningFromBackground = false

    init() {
        Perf.launchMilestone("App.init")
        SettingsKey.registerDefaults()
        // 첫 실행 때 Application Support 폴더가 없으면 SwiftData가 경고를 쏟아낸다.
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        let container: ModelContainer
        do {
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "resetData") {
                Self.deleteStore()
            }
            #endif
            container = try StudySchema.makeContainer()
            Perf.launchMilestone("container")
            // 화면을 준비하는 동안 카드 목록을 백그라운드에서 읽어 둔다(덱 목록이 기다리지 않게).
            QueueCardCache.shared.preload(container: container)
        } catch {
            fatalError("데이터 저장소를 열 수 없습니다: \(error)")
        }
        self.container = container
        _importer = State(initialValue: ImportController(container: container))
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(importer)
                .environment(events)
                .onOpenURL { url in
                    // Mac에서 AirDrop으로 보내거나 파일 앱에서 "열기"로 연 경우.
                    // LSSupportsOpeningDocumentsInPlace = NO 이므로 Documents/Inbox에 복사본이 온다.
                    let inInbox = url.standardizedFileURL.path.hasPrefix(AppPaths.inbox.standardizedFileURL.path)
                    importer.importFile(at: url, securityScoped: true, removeOriginal: inInbox)
                }
                .task { await onLaunch() }
                .onChange(of: events.studySessionVersion) {
                    // 공부를 마쳤을 때
                    Task { await NotificationScheduler.shared.reschedule(context: container.mainContext) }
                }
        }
        .modelContainer(container)
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                CardWebHost.shared.resumeIfNeeded()
                // 백그라운드에서 돌아왔을 때만 숫자를 다시 계산한다. 앱을 처음 켤 때(덱 목록이 이미 계산)나
                // 알림 센터·제어 센터를 내렸다 올릴 때(inactive → active)는 다시 하지 않는다.
                if returningFromBackground {
                    returningFromBackground = false
                    NotificationScheduler.shared.invalidateBadge()
                    events.dataChanged()
                    // 백그라운드에 있는 동안 웹 프로세스가 회수됐으면 공부 화면용 웹뷰를 다시 준비한다.
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(300))
                        CardWebHost.shared.prewarm()
                    }
                }
            case .background:
                returningFromBackground = true
                // 다음 실행 때 저장소 대신 읽을 카드 목록 파일 (바뀐 게 있을 때만 쓴다)
                QueueCardCache.shared.saveSnapshotIfNeeded()
                // 앱이 백그라운드로 갈 때
                rescheduleInBackground()
            default:
                break
            }
        }
    }

    @MainActor
    private func rescheduleInBackground() {
        let application = UIApplication.shared
        // 예약은 금방 끝나므로 만료 처리 없이 작업이 끝나면 바로 반납한다.
        let taskId = application.beginBackgroundTask(withName: "reschedule-notifications", expirationHandler: nil)
        Task { @MainActor in
            await NotificationScheduler.shared.reschedule(context: container.mainContext)
            if taskId != .invalid { application.endBackgroundTask(taskId) }
        }
    }

    @MainActor
    private func onLaunch() async {
        importer.onFinished = { [events, container] in
            events.dataChanged()
            // 가져오기가 끝났을 때
            Task { await NotificationScheduler.shared.reschedule(context: container.mainContext) }
        }
        // 배지는 덱 목록을 계산할 때 같이 맞춘다(같은 계산을 두 번 하지 않는다).
        await NotificationScheduler.shared.requestAuthorizationOnFirstLaunch()
        #if DEBUG
        handleDebugLaunchArguments()
        #endif
    }

    #if DEBUG
    /// 시뮬레이터 확인용 실행 인자
    /// -importPath <apkg 경로> : 실행하자마자 가져오기 (상대 경로면 앱 홈 기준)
    /// -openDeck <덱 이름>     : 덱 공부 화면 바로 열기
    /// -resetData YES          : 저장소와 미디어를 지우고 시작
    /// -expandAll YES          : 덱 트리를 모두 펼치기
    /// -showSettings YES       : 설정 시트 열기
    /// -showDeckOptions <덱 이름> : 덱 옵션 시트 열기
    /// -setDefaults "defaultNewCardsPerDay=9999;maximumInterval=21" : 설정을 저장 (다음 실행에도 유지)
    /// -setDeckNewLimit "ETS(DAY)=70;ETS(DAY)::03.만점=default" : 덱별 하루 새 카드 수 저장
    /// -setDeckReviewLimit "<덱 이름>=<수|default>" : 덱별 하루 복습 수 저장
    /// -printSettings YES      : 현재 설정·덱 한도·오늘 공부 요약을 콘솔에 출력
    /// -openTab part5          : Part 5 탭으로 시작 (-part5Route practice|test|review|<유형> 과 같이 쓴다)
    @MainActor
    private func handleDebugLaunchArguments() {
        let defaults = UserDefaults.standard
        var changed = false
        if let spec = defaults.string(forKey: "setDefaults"), !spec.isEmpty {
            changed = applySettings(spec) || changed
        }
        if let spec = defaults.string(forKey: "setDeckNewLimit"), !spec.isEmpty {
            changed = applyDeckLimits(spec, review: false) || changed
        }
        if let spec = defaults.string(forKey: "setDeckReviewLimit"), !spec.isEmpty {
            changed = applyDeckLimits(spec, review: true) || changed
        }
        if changed {
            events.dataChanged()
            Task { await NotificationScheduler.shared.reschedule(context: container.mainContext) }
        }
        if changed || defaults.bool(forKey: "printSettings") {
            printSettings()
        }
        if defaults.bool(forKey: "showSettings") {
            events.openSettingsRequest = true
        }
        if let deckName = defaults.string(forKey: "showDeckOptions"), !deckName.isEmpty {
            let context = container.mainContext
            let descriptor = FetchDescriptor<StudyDeck>(predicate: #Predicate { $0.name == deckName })
            if let deck = try? context.fetch(descriptor).first {
                events.openDeckOptionsRequest = deck.id
            }
        }
        if defaults.bool(forKey: "expandAll") {
            let context = container.mainContext
            for deck in (try? context.fetch(FetchDescriptor<StudyDeck>())) ?? [] {
                deck.isExpanded = true
            }
            try? context.save()
            events.dataChanged()
        }
        if let path = defaults.string(forKey: "importPath"), !path.isEmpty {
            // 상대 경로면 앱 홈(데이터 컨테이너) 기준. 실기기에서 devicectl copy로 넣은 파일용.
            let url = path.hasPrefix("/")
                ? URL(fileURLWithPath: path)
                : URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(path)
            importer.importFile(at: url, securityScoped: false)
        }
        if let deckName = defaults.string(forKey: "openDeck"), !deckName.isEmpty {
            let context = container.mainContext
            let descriptor = FetchDescriptor<StudyDeck>(predicate: #Predicate { $0.name == deckName })
            if let deck = try? context.fetch(descriptor).first {
                // -openDeckAfter <초>: 덱 목록을 잠깐 보여준 뒤 연다(사람이 누르는 것처럼, 속도 측정용).
                let delay = defaults.double(forKey: "openDeckAfter")
                if delay > 0 {
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(delay))
                        events.openDeckRequest = deck.id
                    }
                } else {
                    events.openDeckRequest = deck.id
                }
            }
        }
    }

    /// "키=값;키=값" 형식의 설정을 UserDefaults에 저장한다. 알 수 없는 키는 무시한다.
    @MainActor
    private func applySettings(_ spec: String) -> Bool {
        let defaults = UserDefaults.standard
        let intKeys = [SettingsKey.defaultNewPerDay, SettingsKey.defaultReviewsPerDay, SettingsKey.notificationMinutes]
        let doubleKeys = [SettingsKey.desiredRetention, SettingsKey.maximumInterval]
        let boolKeys = [SettingsKey.autoplaySound, SettingsKey.playInSilentMode]
        var changed = false
        for pair in spec.split(separator: ";") {
            let parts = pair.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2 else { continue }
            let (key, value) = (parts[0], parts[1])
            if intKeys.contains(key), let number = Int(value) {
                defaults.set(number, forKey: key)
            } else if doubleKeys.contains(key), let number = Double(value) {
                defaults.set(number, forKey: key)
            } else if boolKeys.contains(key), let flag = Bool(value) {
                defaults.set(flag, forKey: key)
            } else {
                print("SETTINGS_IGNORED \(key)=\(value)")
                continue
            }
            print("SETTINGS_SET \(key)=\(value)")
            changed = true
        }
        return changed
    }

    /// "덱 이름=수;덱 이름=default" 형식으로 덱별 하루 한도를 저장한다.
    @MainActor
    private func applyDeckLimits(_ spec: String, review: Bool) -> Bool {
        let context = container.mainContext
        var changed = false
        for pair in spec.split(separator: ";") {
            let parts = pair.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2 else { continue }
            let name = parts[0]
            let value: Int? = parts[1] == "default" ? nil : Int(parts[1])
            guard parts[1] == "default" || value != nil else { continue }
            guard let deck = try? context.fetch(FetchDescriptor<StudyDeck>(predicate: #Predicate { $0.name == name })).first else {
                print("DECK_NOT_FOUND \(name)")
                continue
            }
            if review { deck.reviewsPerDay = value } else { deck.newCardsPerDay = value }
            print("DECK_SET \(name) \(review ? "reviewsPerDay" : "newCardsPerDay")=\(value.map(String.init) ?? "default")")
            changed = true
        }
        try? context.save()
        return changed
    }

    @MainActor
    private func printSettings() {
        let s = AppSettings.current
        print("SETTINGS newPerDay=\(s.defaultNewPerDay) reviewsPerDay=\(s.defaultReviewsPerDay) retention=\(s.desiredRetention) maxInterval=\(s.maximumInterval) notification=\(s.notificationMinutes / 60):\(String(format: "%02d", s.notificationMinutes % 60)) autoplay=\(s.autoplaySound) silent=\(s.playInSilentMode)")
        let context = container.mainContext
        for deck in ((try? context.fetch(FetchDescriptor<StudyDeck>())) ?? []).sorted(by: { $0.name < $1.name })
        where deck.newCardsPerDay != nil || deck.reviewsPerDay != nil {
            print("DECK_LIMIT \(deck.name) new=\(deck.newCardsPerDay.map(String.init) ?? "default") review=\(deck.reviewsPerDay.map(String.init) ?? "default")")
        }
        if let snapshot = try? StudySnapshot.load(context: context) {
            let summary = snapshot.overallSummary
            print("SUMMARY status=\(summary.status) counts=\(StudySummaryText.counts(summary.current)) tomorrowReviews=\(summary.tomorrowReviewCount)")
            print("PROGRESS \(StudyProgressText.today(snapshot.todayStats)) (\(StudyProgressText.todayBreakdown(snapshot.todayStats))) · 전체 진도 \(StudyProgressText.overall(snapshot.overallProgress))")
            let forecast = snapshot.forecast(days: 3).map { "복습 \($0.reviewCount) · 새 \($0.newCount)" }
            print("FORECAST \(forecast.joined(separator: " | "))")
        }
    }

    private static func deleteStore() {
        let fileManager = FileManager.default
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        if let items = try? fileManager.contentsOfDirectory(at: support, includingPropertiesForKeys: nil) {
            for item in items where item.lastPathComponent.hasPrefix("default.store") || item.lastPathComponent == "Media" {
                try? fileManager.removeItem(at: item)
            }
        }
        QueueCardSnapshotFile.delete()
    }
    #endif
}
