import Foundation
import FSRS

/// 예약할 알림 하나.
public struct PlannedNotification: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// 매일 정해진 시각: "복습 N장 · 새 카드 M장"
        case daily
        /// 오늘 다시 볼 학습 카드가 due가 되는 시각
        case learning
    }

    public var identifier: String
    public var kind: Kind
    public var fireDate: Date
    public var title: String
    public var body: String
    /// 알림이 오면 아이콘 배지에 표시할 수 (앱을 안 열어도 배지가 맞게 바뀌도록)
    public var badge: Int
    public var reviewCount: Int
    public var newCount: Int
}

/// 앞으로 며칠 동안의 알림 일정을 계산한다.
public enum NotificationPlanner {
    /// - Parameters:
    ///   - notificationMinutes: 알림 시각 (자정부터 분, 예: 오전 9시 = 540)
    public static func plan(
        hierarchy: DeckHierarchy,
        cards: [QueueCard],
        doneToday: [DoneReview],
        now: Date,
        studyDay: StudyDay,
        notificationMinutes: Int,
        days: Int = 7
    ) -> [PlannedNotification] {
        var result: [PlannedNotification] = []
        let calendar = studyDay.calendar
        let hour = max(0, min(23, notificationMinutes / 60))
        let minute = max(0, min(59, notificationMinutes % 60))
        let forecast = StudyForecast.forecast(
            hierarchy: hierarchy, cards: cards, doneToday: doneToday, now: now, studyDay: studyDay, days: days
        )

        let identifierFormatter = DateFormatter()
        identifierFormatter.calendar = calendar
        identifierFormatter.timeZone = calendar.timeZone
        identifierFormatter.locale = Locale(identifier: "en_US_POSIX")
        identifierFormatter.dateFormat = "yyyy-MM-dd"

        for day in forecast {
            guard let fireDate = fireDate(for: day.dayStart, hour: hour, minute: minute, calendar: calendar) else { continue }
            // 둘 다 0인 날, 그리고 오늘인데 알림 시각이 이미 지났으면 건너뛴다.
            if day.total == 0 || fireDate <= now { continue }
            result.append(PlannedNotification(
                identifier: "daily-\(identifierFormatter.string(from: day.dayStart))",
                kind: .daily,
                fireDate: fireDate,
                title: "오늘의 복습",
                body: "복습 \(day.reviewCount)장 · 새 카드 \(day.newCount)장",
                badge: day.total,
                reviewCount: day.reviewCount,
                newCount: day.newCount
            ))
        }

        // 오늘 다시 볼 학습 카드가 남아 있으면 가장 빠른 카드의 due 시각에 하나 더.
        let dayEnd = studyDay.end(of: now)
        let learning = cards.filter {
            ($0.state == .learning || $0.state == .relearning) && !$0.isSuspended && $0.due > now && $0.due < dayEnd
        }
        if let earliest = learning.map(\.due).min() {
            let dueThen = learning.filter { $0.due <= earliest }.count
            let badge = StudyForecast.dueNowCount(
                hierarchy: hierarchy, cards: cards, doneToday: doneToday, now: earliest, studyDay: studyDay
            )
            result.append(PlannedNotification(
                identifier: "learning",
                kind: .learning,
                fireDate: earliest,
                title: "학습 중인 카드",
                body: "다시 볼 학습 카드 \(dueThen)장이 기다리고 있어요.",
                badge: badge,
                reviewCount: 0,
                newCount: 0
            ))
        }
        return result
    }

    /// 학습일(새벽 4시 시작)에 속하는 알림 시각. 알림 시각이 새벽 4시 전이면 그 다음 달력 날짜가 된다.
    static func fireDate(for dayStart: Date, hour: Int, minute: Int, calendar: Calendar) -> Date? {
        guard var date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: dayStart) else { return nil }
        if date < dayStart {
            date = calendar.date(byAdding: .day, value: 1, to: date) ?? date
        }
        return date
    }
}
