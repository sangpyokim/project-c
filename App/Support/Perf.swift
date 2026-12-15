import Foundation
import QuartzCore
import os

/// 화면 전환 시간 측정.
/// Instruments의 Points of Interest에 구간이 찍히고, Debug 빌드에서는 콘솔에 `PERF …` 줄을 남긴다.
/// 실기기에서는 `xcrun devicectl device process launch --console …`로 실행하면 콘솔에서 볼 수 있다.
enum Perf {
    static let signposter = OSSignposter(subsystem: "com.mark.projectc.flashcards", category: .pointsOfInterest)

    static func now() -> CFTimeInterval { CACurrentMediaTime() }

    static func ms(since start: CFTimeInterval) -> Int {
        Int(((CACurrentMediaTime() - start) * 1000).rounded())
    }

    /// `body`를 실행하고 걸린 시간을 남긴다.
    @discardableResult
    static func measure<T>(_ name: StaticString, _ body: () throws -> T) rethrows -> T {
        let state = signposter.beginInterval(name)
        let start = now()
        defer {
            signposter.endInterval(name, state)
            log("\(name) \(ms(since: start))ms")
        }
        return try body()
    }

    /// Debug 빌드는 항상, Release 빌드는 `-perfLog YES`로 실행했을 때만 콘솔에 남긴다.
    static let enabled: Bool = {
        #if DEBUG
        return true
        #else
        return UserDefaults.standard.bool(forKey: "perfLog")
        #endif
    }()

    static func log(_ message: @autoclosure () -> String) {
        guard enabled else { return }
        print("PERF \(message())")
    }

    /// 프로세스가 시작된 뒤 지난 시간(ms). 앱 실행 속도 측정용.
    static func sinceProcessStart() -> Int {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return -1 }
        let start = info.kp_proc.p_starttime
        let started = Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000
        return Int(((Date().timeIntervalSince1970 - started) * 1000).rounded())
    }

    /// 앱을 켠 뒤 처음 한 번만 남긴다.
    @MainActor private static var loggedMilestones: Set<String> = []
    @MainActor static func launchMilestone(_ name: String) {
        guard enabled, loggedMilestones.insert(name).inserted else { return }
        log("launch → \(name) \(sinceProcessStart())ms")
    }
}

/// 버튼을 누른 순간부터 다음 카드가 화면에 뜰 때까지.
@MainActor
final class TransitionClock {
    private var label: String?
    private var start: CFTimeInterval = 0
    private var state: OSSignpostIntervalState?

    func begin(_ label: String) {
        if let state { Perf.signposter.endInterval("transition", state) }
        self.label = label
        start = Perf.now()
        state = Perf.signposter.beginInterval("transition", id: Perf.signposter.makeSignpostID(), "\(label)")
    }

    /// 카드 내용이 웹뷰에 들어갔을 때 부른다.
    func end() {
        guard let label else { return }
        Perf.log("\(label) → shown \(Perf.ms(since: start))ms")
        cancel()
    }

    func cancel() {
        if let state { Perf.signposter.endInterval("transition", state) }
        self.label = nil
        state = nil
    }
}
