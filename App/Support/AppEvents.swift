import Foundation
import Observation

/// 화면 사이에 주고받는 신호
@MainActor
@Observable
final class AppEvents {
    /// 가져오기/공부/설정 변경 뒤에 올려서 덱 목록을 다시 계산하게 한다.
    var dataVersion = 0
    /// 덱 화면을 바로 열어 달라는 요청 (디버그 실행 인자용)
    var openDeckRequest: Int64?
    /// 설정/덱 옵션 시트를 바로 열어 달라는 요청 (디버그 실행 인자용)
    var openSettingsRequest = false
    var openDeckOptionsRequest: Int64?

    /// 공부를 마칠 때마다 올린다 (알림 재예약)
    var studySessionVersion = 0

    func dataChanged() { dataVersion += 1 }

    func studyFinished() {
        studySessionVersion += 1
        dataChanged()
    }
}
