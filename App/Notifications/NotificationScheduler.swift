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
        await updateBadge(count: snapshot.dueNowCount)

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

    /// 앱 안에서는 지금 볼 수 있는 카드 수로 배지를 맞춘다.
    func updateBadge(context: ModelContext) async {
        let count: Int? = Perf.measure("badge.count") {
            guard let snapshot = try? StudySnapshot.load(context: context) else { return nil }
            return snapshot.dueNowCount
        }
        guard let count else { return }
        await updateBadge(count: count)
    }

    private func updateBadge(count: Int) async {
        do {
            try await center.setBadgeCount(count)
        } catch {
            logger.error("배지 설정 실패: \(error.localizedDescription, privacy: .public)")
        }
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
