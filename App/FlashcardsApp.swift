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

    init() {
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
        } catch {
            fatalError("데이터 저장소를 열 수 없습니다: \(error)")
        }
        self.container = container
        _importer = State(initialValue: ImportController(container: container))
    }

    var body: some Scene {
        WindowGroup {
            DeckListView()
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
                .onChange(of: events.dataVersion) {
                    Task { await NotificationScheduler.shared.updateBadge(context: container.mainContext) }
                }
        }
        .modelContainer(container)
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                events.dataChanged()
            case .background:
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
        await NotificationScheduler.shared.requestAuthorizationOnFirstLaunch()
        await NotificationScheduler.shared.updateBadge(context: container.mainContext)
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
    @MainActor
    private func handleDebugLaunchArguments() {
        let defaults = UserDefaults.standard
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
                events.openDeckRequest = deck.id
            }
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
    }
    #endif
}
