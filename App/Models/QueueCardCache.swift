import Foundation
import SwiftData
import AnkiKit

/// 큐 계산에 쓰는 카드 목록(QueueCard)을 메모리에 들고 있는다.
///
/// 카드 3155장을 SwiftData에서 매번 읽으면 구형 iPhone 저전력 모드에서 수백 ms가 걸린다.
/// 처음 한 번만 읽고, 그 뒤에는 답하거나 되돌린 카드만 고친다.
/// 카드 일정이 바뀌는 곳은 가져오기, 답하기, 되돌리기 세 군데뿐이다.
/// 가져오기는 다른 컨텍스트에서 쓰므로 시작할 때와 끝날 때(실패해도) `invalidate()`로 비운다.
///
/// 앱을 켜면 저장소를 연 직후 `preload(container:)`로 백그라운드에서 준비한다.
/// 지난번에 저장해 둔 스냅숏 파일(`QueueCardSnapshot`, 약 100KB)이 저장소와 맞으면 그것을 쓰고
/// (iPhone 12에서 저장소를 읽으면 약 470ms, 파일은 몇 ms), 맞지 않으면 저장소에서 읽는다.
/// 스냅숏은 백그라운드로 갈 때 `saveSnapshotIfNeeded()`로 다시 쓴다.
/// 저장소와 맞는지는 카드 수와 가장 최근 복습 시각(lastReview)으로 본다. 답하면 그 시각이 늘고,
/// 되돌리면 줄어드므로 저장된 뒤 바뀐 스냅숏은 쓰이지 않는다.
@MainActor
final class QueueCardCache {
    static let shared = QueueCardCache()

    private var cards: [QueueCard]?
    private var indexById: [Int64: Int] = [:]
    private var preloading: PreloadResult?
    /// 메모리의 카드 중 가장 최근 lastReview (스냅숏을 쓸 때 같이 적는다)
    private var latestReview: Date?
    /// 마지막으로 스냅숏을 쓴 뒤 카드가 바뀌었는지
    private var snapshotDirty = false
    /// 되돌리기를 해서 가장 최근 복습 시각을 메모리만으로는 알 수 없다 → 스냅숏을 쓰지 않고 지운다
    private var latestUnknown = false

    /// 백그라운드에서 카드 목록을 준비한다. 앱을 켤 때 한 번 부른다.
    func preload(container: ModelContainer) {
        guard cards == nil, preloading == nil else { return }
        let result = PreloadResult()
        preloading = result
        DispatchQueue.global(qos: .userInitiated).async {
            let start = Perf.now()
            let context = ModelContext(container)
            if let snapshot = Self.validSnapshot(in: context) {
                Perf.log("cache.snapshot \(snapshot.cardCount)장 \(Perf.ms(since: start))ms")
                result.finish(Loaded(cards: snapshot.cards, latestReview: snapshot.latestReview))
                return
            }
            let loaded = try? Self.fetch(in: context)
            Perf.log("cache.preload \(loaded?.cards.count ?? -1)장 \(Perf.ms(since: start))ms")
            if let loaded { QueueCardSnapshotFile.write(QueueCardSnapshot(cards: loaded.cards, latestReview: loaded.latestReview)) }
            result.finish(loaded)
        }
    }

    func cards(context: ModelContext) throws -> [QueueCard] {
        if let cards { return cards }
        if let pending = preloading {
            preloading = nil
            if let loaded = Perf.measure("cache.waitPreload", { pending.wait() }) {
                store(loaded)
                return loaded.cards
            }
        }
        let loaded = try Perf.measure("cache.loadCards") { try Self.fetch(in: context) }
        store(loaded)
        let snapshot = QueueCardSnapshot(cards: loaded.cards, latestReview: loaded.latestReview)
        DispatchQueue.global(qos: .utility).async { QueueCardSnapshotFile.write(snapshot) }
        return loaded.cards
    }

    /// 답하거나 되돌린 카드 하나를 고친다. 모르는 카드면 다음에 다시 읽게 비운다.
    func update(_ card: StudyCard, undone: Bool = false) {
        guard cards != nil else { return }
        guard let index = indexById[card.id] else {
            invalidate()
            return
        }
        cards?[index] = card.queueCard
        snapshotDirty = true
        if undone {
            latestUnknown = true
        } else if let reviewed = card.lastReview, reviewed > latestReview ?? .distantPast {
            latestReview = reviewed
        }
    }

    func invalidate() {
        cards = nil
        indexById = [:]
        latestReview = nil
        snapshotDirty = false
        latestUnknown = false
        // 읽는 중이던 결과는 가져오기 전 데이터일 수 있으므로 버린다.
        preloading = nil
        QueueCardSnapshotFile.delete()
    }

    /// 앱이 백그라운드로 갈 때 부른다. 바뀐 카드 목록을 다음 실행 때 쓸 수 있게 파일로 남긴다.
    func saveSnapshotIfNeeded() {
        guard snapshotDirty, let cards else { return }
        snapshotDirty = false
        if latestUnknown {
            // 되돌린 뒤라 저장소의 가장 최근 복습 시각을 모른다. 다음 실행 때 저장소에서 다시 읽게 한다.
            latestUnknown = false
            DispatchQueue.global(qos: .utility).async { QueueCardSnapshotFile.delete() }
            return
        }
        let snapshot = QueueCardSnapshot(cards: cards, latestReview: latestReview)
        DispatchQueue.global(qos: .utility).async { QueueCardSnapshotFile.write(snapshot) }
    }

    private func store(_ loaded: Loaded) {
        cards = loaded.cards
        latestReview = loaded.latestReview
        indexById = Dictionary(loaded.cards.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// 큐에 필요한 열(16개 중 7개)만 읽어 새 카드 순서로 정렬한다.
    /// 큐를 계산할 때마다 3155장을 정렬하면 느린데, 이미 정렬된 배열은 거의 공짜로 정렬된다.
    /// 답해도 newPosition은 바뀌지 않으므로 순서가 유지된다.
    nonisolated private static func fetch(in context: ModelContext) throws -> Loaded {
        var descriptor = FetchDescriptor<StudyCard>()
        descriptor.propertiesToFetch = [\.id, \.deckId, \.stateRaw, \.due, \.newPosition, \.isSuspended, \.lastReview]
        var latest: Date?
        var cards: [QueueCard] = []
        for card in try context.fetch(descriptor) {
            cards.append(card.queueCard)
            if let reviewed = card.lastReview, reviewed > latest ?? .distantPast { latest = reviewed }
        }
        cards.sort { ($0.newPosition, $0.id) < ($1.newPosition, $1.id) }
        return Loaded(cards: cards, latestReview: latest)
    }

    /// 스냅숏 파일이 있고 저장소의 카드 수·가장 최근 복습 시각과 같으면 돌려준다.
    /// 둘 다 SQLite가 직접 세는 가벼운 질의다(카드 3155장을 객체로 만들지 않는다).
    nonisolated private static func validSnapshot(in context: ModelContext) -> QueueCardSnapshot? {
        guard let snapshot = QueueCardSnapshotFile.read() else { return nil }
        guard let count = try? context.fetchCount(FetchDescriptor<StudyCard>()) else { return nil }
        var latest = FetchDescriptor<StudyCard>(
            predicate: #Predicate { $0.lastReview != nil },
            sortBy: [SortDescriptor(\.lastReview, order: .reverse)])
        latest.fetchLimit = 1
        latest.propertiesToFetch = [\.lastReview]
        guard let newest = try? context.fetch(latest) else { return nil }
        guard snapshot.matches(cardCount: count, latestReview: newest.first?.lastReview) else {
            Perf.log("cache.snapshot 저장소와 다름 (파일 \(snapshot.cardCount)장, 저장소 \(count)장)")
            return nil
        }
        return snapshot
    }
}

/// 메모리에 올린 카드 목록과 그중 가장 최근 복습 시각
private struct Loaded: Sendable {
    var cards: [QueueCard]
    var latestReview: Date?
}

/// 스냅숏 파일 (Caches 폴더라 시스템이 지워도 다음 실행 때 저장소에서 다시 만든다)
enum QueueCardSnapshotFile {
    static let url: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("QueueCards.snapshot")

    static func read() -> QueueCardSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return QueueCardSnapshot.decode(data)
    }

    static func write(_ snapshot: QueueCardSnapshot) {
        let start = Perf.now()
        try? snapshot.encoded().write(to: url, options: .atomic)
        Perf.log("cache.snapshot.write \(snapshot.cardCount)장 \(Perf.ms(since: start))ms")
    }

    static func delete() {
        try? FileManager.default.removeItem(at: url)
    }
}

/// 백그라운드에서 준비한 카드 목록을 메인 스레드에 넘긴다. 아직 준비 중이면 끝날 때까지 기다린다.
private final class PreloadResult: @unchecked Sendable {
    private let lock = NSLock()
    private let done = DispatchSemaphore(value: 0)
    private var value: Loaded?

    func finish(_ loaded: Loaded?) {
        lock.lock()
        value = loaded
        lock.unlock()
        done.signal()
    }

    func wait() -> Loaded? {
        done.wait()
        done.signal()
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}
