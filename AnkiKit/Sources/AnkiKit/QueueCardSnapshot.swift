import Foundation
import FSRS

/// 큐 계산용 카드 목록(QueueCard)을 파일에 저장해 두는 형식.
///
/// 앱을 켤 때 SwiftData에서 카드 3155장을 읽으면 iPhone 12에서 약 470ms가 걸린다.
/// 이 파일(약 100KB)은 1~2ms면 읽는다. 저장소와 맞는지는 `cardCount`와 `latestReview`
/// (저장소 카드 중 가장 최근 복습 시각)로 확인하고, 다르면 쓰지 않는다.
///
/// 형식 (little endian): "QCS1" | 버전 UInt32 | 장수 UInt32 | 최근 복습 있음 UInt8 | 최근 복습 Double |
/// 카드마다 [id Int64, deckId Int64, state UInt8, 일시정지 UInt8, newPosition Int64, due Double] 34바이트
public struct QueueCardSnapshot: Equatable, Sendable {
    public static let version: UInt32 = 1
    static let magic: [UInt8] = Array("QCS1".utf8)
    static let headerSize = 4 + 4 + 4 + 1 + 8
    static let recordSize = 8 + 8 + 1 + 1 + 8 + 8

    public var cards: [QueueCard]
    /// 저장소 카드 중 가장 최근 `lastReview`. 아직 복습한 카드가 없으면 nil.
    public var latestReview: Date?

    public init(cards: [QueueCard], latestReview: Date?) {
        self.cards = cards
        self.latestReview = latestReview
    }

    public var cardCount: Int { cards.count }

    public func encoded() -> Data {
        var data = Data()
        data.reserveCapacity(Self.headerSize + cards.count * Self.recordSize)
        data.append(contentsOf: Self.magic)
        Self.append(Self.version, to: &data)
        Self.append(UInt32(cards.count), to: &data)
        data.append(latestReview == nil ? 0 : 1)
        Self.append((latestReview?.timeIntervalSinceReferenceDate ?? 0).bitPattern, to: &data)
        for card in cards {
            Self.append(card.id, to: &data)
            Self.append(card.deckId, to: &data)
            data.append(UInt8(truncatingIfNeeded: card.state.rawValue))
            data.append(card.isSuspended ? 1 : 0)
            Self.append(Int64(card.newPosition), to: &data)
            Self.append(card.due.timeIntervalSinceReferenceDate.bitPattern, to: &data)
        }
        return data
    }

    /// 형식이 맞지 않거나 잘린 파일이면 nil.
    public static func decode(_ data: Data) -> QueueCardSnapshot? {
        guard data.count >= headerSize, Array(data.prefix(4)) == magic else { return nil }
        return data.withUnsafeBytes { raw -> QueueCardSnapshot? in
            func load<T: FixedWidthInteger>(_ offset: Int, _ type: T.Type) -> T {
                T(littleEndian: raw.loadUnaligned(fromByteOffset: offset, as: T.self))
            }
            guard load(4, UInt32.self) == version else { return nil }
            let count = Int(load(8, UInt32.self))
            guard raw.count == headerSize + count * recordSize else { return nil }
            let hasLatest = raw[12] != 0
            let latest = Date(timeIntervalSinceReferenceDate: Double(bitPattern: load(13, UInt64.self)))
            var cards: [QueueCard] = []
            cards.reserveCapacity(count)
            var offset = headerSize
            for _ in 0..<count {
                guard let state = CardState(rawValue: Int(raw[offset + 16])) else { return nil }
                cards.append(QueueCard(
                    id: load(offset, Int64.self),
                    deckId: load(offset + 8, Int64.self),
                    state: state,
                    due: Date(timeIntervalSinceReferenceDate: Double(bitPattern: load(offset + 26, UInt64.self))),
                    newPosition: Int(load(offset + 18, Int64.self)),
                    isSuspended: raw[offset + 17] != 0
                ))
                offset += recordSize
            }
            return QueueCardSnapshot(cards: cards, latestReview: hasLatest ? latest : nil)
        }
    }

    /// 저장소의 카드 수·가장 최근 복습 시각과 같을 때만 이 파일을 믿는다.
    public func matches(cardCount storeCount: Int, latestReview storeLatest: Date?) -> Bool {
        guard storeCount == cardCount else { return false }
        switch (latestReview, storeLatest) {
        case (nil, nil): return true
        case let (mine?, theirs?):
            return mine.timeIntervalSinceReferenceDate.bitPattern == theirs.timeIntervalSinceReferenceDate.bitPattern
        default: return false
        }
    }

    private static func append<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }
}
