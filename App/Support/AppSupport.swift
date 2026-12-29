import Foundation
import AnkiKit
import FSRS

/// 앱 폴더 경로
enum AppPaths {
    /// Application Support/Media — 미디어를 원래 파일 이름으로 저장하고, 카드 HTML(`_card.html`)도 여기에 쓴다.
    /// 카드마다 여러 번 쓰므로 경로는 한 번만 만들고(폴더 확인 시스템 호출을 매번 하지 않는다),
    /// 파일을 쓰는 쪽(가져오기, 셸 문서)이 폴더가 있는지 확인한다.
    static let media: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("Media", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    /// 가져오기 작업용 임시 폴더
    static var importWork: URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Import", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// "열기"/AirDrop으로 받은 파일이 복사되는 Documents/Inbox
    static var inbox: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Inbox", isDirectory: true)
    }
}

/// AppStorage 키와 기본값
enum SettingsKey {
    static let defaultNewPerDay = "defaultNewCardsPerDay"
    static let defaultReviewsPerDay = "defaultReviewsPerDay"
    static let desiredRetention = "desiredRetention"
    static let maximumInterval = "maximumInterval"
    /// 자정부터 분 단위 (오전 9시 = 540)
    static let notificationMinutes = "notificationMinutes"
    static let autoplaySound = "autoplaySound"
    static let playInSilentMode = "playInSilentMode"
    /// 카드 뒷면 아래에 예문·동의어를 보여준다
    static let showNoteExtras = "showNoteExtras"
    /// 예문 읽기 음성 (AVSpeechSynthesisVoice.identifier). 비어 있으면 가장 좋은 음성을 자동으로 고른다
    static let speechVoice = "speechVoice"
    static let didRequestNotificationPermission = "didRequestNotificationPermission"

    static let defaults: [String: Any] = [
        defaultNewPerDay: 20,
        defaultReviewsPerDay: 200,
        desiredRetention: 0.9,
        maximumInterval: 36500,
        notificationMinutes: 9 * 60,
        autoplaySound: true,
        playInSilentMode: true,
        showNoteExtras: true,
    ]

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: defaults)
    }
}

/// 설정 값 묶음 (UserDefaults에서 읽음)
struct AppSettings: Equatable {
    var defaultNewPerDay: Int
    var defaultReviewsPerDay: Int
    var desiredRetention: Double
    var maximumInterval: Double
    var notificationMinutes: Int
    var autoplaySound: Bool
    var playInSilentMode: Bool
    var showNoteExtras: Bool

    static var current: AppSettings {
        let d = UserDefaults.standard
        return AppSettings(
            defaultNewPerDay: d.integer(forKey: SettingsKey.defaultNewPerDay),
            defaultReviewsPerDay: d.integer(forKey: SettingsKey.defaultReviewsPerDay),
            desiredRetention: d.double(forKey: SettingsKey.desiredRetention),
            maximumInterval: d.double(forKey: SettingsKey.maximumInterval),
            notificationMinutes: d.integer(forKey: SettingsKey.notificationMinutes),
            autoplaySound: d.bool(forKey: SettingsKey.autoplaySound),
            playInSilentMode: d.bool(forKey: SettingsKey.playInSilentMode),
            showNoteExtras: d.bool(forKey: SettingsKey.showNoteExtras)
        )
    }

    func makeFSRS() -> FSRS {
        SchedulerFactory.makeFSRS(desiredRetention: desiredRetention, maximumInterval: maximumInterval)
    }
}

extension StudyDay {
    static var app: StudyDay { StudyDay(rolloverHour: 4, calendar: .current) }
}
