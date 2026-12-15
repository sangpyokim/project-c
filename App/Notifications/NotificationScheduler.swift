import Foundation
import UIKit
import UserNotifications
import SwiftData
import AnkiKit
import os

/// 복습 알림 예약과 아이콘 배지.
@MainActor
final class NotificationScheduler {
    static let shared = NotificationScheduler()

    private let center = UNUserNotificationCenter.current()
    private let logger = Logger(subsystem: "com.mark.projectc.flashcards", category: "notifications")
    /// 마지막으로 시스템에 설정한 배지 (같으면 다시 알리지 않는다)
    private var lastBadge: Int?
    private var pendingBadge: Int?
    private var isUpdatingBadge = false
    private var badgeGeneration = 0
    /// 마지막으로 예약한 알림 목록의 요약. 앱을 다시 켜도 비교할 수 있게 저장해 둔다.
    private let planSignatureKey = "notificationPlanSignature"

    /// 첫 실행 때 알림 권한(.alert, .sound, .badge)을 요청한다.
    func requestAuthorizationOnFirstLaunch() async {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: SettingsKey.didRequestNotificationPermission) else { return }
        defaults.set(true, forKey: SettingsKey.didRequestNotificationPermission)
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            logger.notice("알림 권한: \(granted)")
        } catch {
            logger.error("알림 권한 요청 실패: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// 앱이 백그라운드로 갈 때, 가져오기가 끝났을 때, 공부를 마쳤을 때 호출한다.
    /// 1. 예약된 알림을 모두 지우고
    /// 2. 앞으로 7일 동안 설정한 시각에 "복습 N장 · 새 카드 M장" 알림을 예약하고
    /// 3. 오늘 다시 볼 학습 카드가 있으면 가장 빠른 due 시각에 하나 더 예약한다.
    func reschedule(context: ModelContext, now: Date = Date()) async {
        let generation = badgeGeneration
        let settings = AppSettings.current
        let snapshot: StudySnapshot
        do {
            snapshot = try StudySnapshot.load(context: context, settings: settings, now: now)
        } catch {
            logger.error("알림 계산 실패: \(error.localizedDescription, privacy: .public)")
            return
        }

        let plans = NotificationPlanner.plan(
            hierarchy: snapshot.hierarchy,
            cards: snapshot.cards,
            doneToday: snapshot.doneToday,
            now: now,
            studyDay: snapshot.studyDay,
            notificationMinutes: settings.notificationMinutes
        )

        // 예약할 알림이 지난번과 같고 그대로 걸려 있으면 지우고 다시 넣지 않는다.
        // (백그라운드로 갈 때마다, 공부를 마칠 때마다 부르므로 대부분은 바뀐 게 없다.)
        let signature = Self.signature(of: plans)
        if UserDefaults.standard.string(forKey: planSignatureKey) == signature {
            let pending = Set(await center.pendingNotificationRequests().map(\.identifier))
            if pending == Set(plans.map(\.identifier)) {
                Perf.log("notifications unchanged (\(plans.count))")
                if generation == badgeGeneration { await setBadge(snapshot.dueNowCount) }
                return
            }
        }

        center.removeAllPendingNotificationRequests()
        let calendar = snapshot.studyDay.calendar
        #if DEBUG
        let planFormatter = DateFormatter()
        planFormatter.dateFormat = "yyyy-MM-dd HH:mm"
        for plan in plans {
            print("NOTIF_PLAN id=\(plan.identifier) at=\(planFormatter.string(from: plan.fireDate)) title=\(plan.title) body=\(plan.body) badge=\(plan.badge)")
        }
        #endif
        for plan in plans {
            let content = UNMutableNotificationContent()
            content.title = plan.title
            content.body = plan.body
            content.sound = .default
            content.badge = NSNumber(value: plan.badge)

            let trigger: UNNotificationTrigger
            switch plan.kind {
            case .daily:
                let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: plan.fireDate)
                trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            case .learning:
                trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, plan.fireDate.timeIntervalSince(now)), repeats: false)
            }
            do {
                try await center.add(UNNotificationRequest(identifier: plan.identifier, content: content, trigger: trigger))
            } catch {
                logger.error("알림 예약 실패 \(plan.identifier, privacy: .public): \(error.localizedDescription, privacy: .public)")
                #if DEBUG
                print("NOTIF_ADD_FAILED id=\(plan.identifier) \(error.localizedDescription)")
                #endif
            }
        }
        UserDefaults.standard.set(signature, forKey: planSignatureKey)
        if generation == badgeGeneration { await setBadge(snapshot.dueNowCount) }

        #if DEBUG
        let pending = await center.pendingNotificationRequests()
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .current
        for request in pending.sorted(by: { $0.identifier < $1.identifier }) {
            let date: Date?
            if let calendarTrigger = request.trigger as? UNCalendarNotificationTrigger {
                date = calendarTrigger.nextTriggerDate()
            } else if let intervalTrigger = request.trigger as? UNTimeIntervalNotificationTrigger {
                date = intervalTrigger.nextTriggerDate()
            } else {
                date = nil
            }
            print("NOTIF_PENDING id=\(request.identifier) at=\(date.map(formatter.string(from:)) ?? "-") body=\(request.content.body) badge=\(request.content.badge ?? 0)")
        }
        print("NOTIF_BADGE \(snapshot.dueNowCount)")
        #endif
    }

    /// 앱 안에서는 지금 볼 수 있는 카드 수로 배지를 맞춘다(덱 목록을 계산할 때 구한 값).
    func setBadge(_ count: Int) async {
        pendingBadge = count
        guard !isUpdatingBadge else { return }
        isUpdatingBadge = true
        defer { isUpdatingBadge = false }

        while let count = pendingBadge {
            pendingBadge = nil
            guard count != lastBadge else { continue }
            let generation = badgeGeneration
            do {
                try await center.setBadgeCount(count)
                if generation == badgeGeneration { lastBadge = count }
            } catch {
                logger.error("배지 설정 실패: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// 알림이 앱 밖에서 아이콘 배지를 바꿀 수 있다.
    func invalidateBadge() {
        badgeGeneration += 1
        lastBadge = nil
        pendingBadge = nil
    }

    /// 복귀 시 공부 화면이 열려 있으면 덱 목록이 배지를 갱신하지 않는다.
    func refreshInvalidatedBadge(context: ModelContext) async {
        guard lastBadge == nil, let snapshot = try? StudySnapshot.load(context: context) else { return }
        await setBadge(snapshot.dueNowCount)
    }

    /// 알림 목록을 비교하기 위한 요약 (식별자, 울릴 시각, 문구, 배지)
    private static func signature(of plans: [PlannedNotification]) -> String {
        plans.map { "\($0.identifier)|\(Int($0.fireDate.timeIntervalSince1970))|\($0.title)|\($0.body)|\($0.badge)" }
            .joined(separator: "\n")
    }
}

/// 앱이 앞에 있을 때 온 알림도 배너로 보여준다.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
