import Foundation
import FSRS

/// 복습 화면의 미리보기와 채점.
public enum ReviewScheduling {
    /// 버튼에 표시할 다음 간격(초). 표시용일 뿐, 저장에는 쓰지 않는다.
    public static func previewIntervals(card: Card, at time: Date, fsrs: FSRS) throws -> [Rating: TimeInterval] {
        let preview = try fsrs.repeat(card: card, now: time)
        var result: [Rating: TimeInterval] = [:]
        for rating in [Rating.again, .hard, .good, .easy] {
            if let item = preview[rating] {
                result[rating] = item.card.due.timeIntervalSince(time)
            }
        }
        return result
    }

    /// 버튼을 누른 시각을 기준으로 다음 상태를 계산한다.
    /// 정답을 연 시각으로 계산하면 정답 화면에 오래 머문 만큼 간격이 짧아진다.
    public static func answer(card: Card, rating: Rating, answeredAt: Date, fsrs: FSRS) throws -> RecordLogItem {
        try fsrs.next(card: card, now: answeredAt, grade: rating)
    }
}
