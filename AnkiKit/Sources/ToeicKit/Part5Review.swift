import Foundation
import FSRS

/// 틀린 문제를 며칠 뒤 다시 내는 일정 (FSRS).
///
/// 문제는 단어처럼 몇 분 뒤 다시 보는 게 의미가 없어서 학습 단계 없이 날짜 단위로만 잡는다
/// (`enableShortTerm: false`). 틀리면 하루쯤 뒤, 다시 풀어서 맞히면 점점 길게.
public enum Part5Scheduler {
    public static func makeFSRS(desiredRetention: Double = 0.9, enableFuzz: Bool = true) -> FSRS {
        FSRS(parameters: FSRSParameters(
            requestRetention: desiredRetention,
            maximumInterval: 365,
            w: FSRSDefaults.defaultWv6,
            enableFuzz: enableFuzz,
            enableShortTerm: false
        ))
    }

    /// 답한 결과로 복습 카드를 갱신한다.
    /// - Parameter card: 이 문제의 복습 카드. 한 번도 틀린 적 없으면 nil.
    /// - Returns: 새 복습 카드. 처음부터 맞힌 문제는 복습할 필요가 없으므로 nil.
    public static func update(card: Card?, correct: Bool, now: Date, fsrs: FSRS) -> Card? {
        if card == nil && correct { return nil }
        let base = card ?? Card(due: now)
        return (try? fsrs.next(card: base, now: now, grade: correct ? .good : .again))?.card
    }
}
