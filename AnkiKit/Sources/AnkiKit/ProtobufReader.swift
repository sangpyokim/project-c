import Foundation

/// 필요한 필드만 읽는 작은 protobuf 리더.
/// 스키마 없이 (필드 번호, 값) 목록으로 풀어 두고, 원하는 필드를 꺼내 쓴다.
public struct ProtoMessage: Sendable {
    public enum Value: Sendable, Equatable {
        case varint(UInt64)
        case fixed64(UInt64)
        case bytes(Data)
        case fixed32(UInt32)
    }

    public enum Failure: Error, LocalizedError, Equatable {
        case truncated
        case unsupportedWireType(Int)

        public var errorDescription: String? {
            switch self {
            case .truncated: return "protobuf 데이터가 중간에 끊겨 있습니다."
            case .unsupportedWireType(let type): return "지원하지 않는 protobuf wire type: \(type)"
            }
        }
    }

    public let entries: [(field: Int, value: Value)]

    public init(_ data: Data) throws {
        let bytes = [UInt8](data)
        var index = 0
        var result: [(field: Int, value: Value)] = []

        func readVarint() throws -> UInt64 {
            var value: UInt64 = 0
            var shift: UInt64 = 0
            while true {
                guard index < bytes.count else { throw Failure.truncated }
                let byte = bytes[index]
                index += 1
                if shift < 64 {
                    value |= UInt64(byte & 0x7F) << shift
                }
                if byte & 0x80 == 0 { break }
                shift += 7
            }
            return value
        }

        func readFixed(_ count: Int) throws -> UInt64 {
            guard index + count <= bytes.count else { throw Failure.truncated }
            var value: UInt64 = 0
            for offset in 0..<count {
                value |= UInt64(bytes[index + offset]) << (8 * UInt64(offset))
            }
            index += count
            return value
        }

        while index < bytes.count {
            let key = try readVarint()
            let field = Int(key >> 3)
            let wireType = Int(key & 0x7)
            switch wireType {
            case 0:
                result.append((field, .varint(try readVarint())))
            case 1:
                result.append((field, .fixed64(try readFixed(8))))
            case 2:
                let length = Int(try readVarint())
                guard length >= 0, index + length <= bytes.count else { throw Failure.truncated }
                result.append((field, .bytes(Data(bytes[index..<(index + length)]))))
                index += length
            case 5:
                result.append((field, .fixed32(UInt32(try readFixed(4)))))
            default:
                throw Failure.unsupportedWireType(wireType)
            }
        }
        entries = result
    }

    public func has(_ field: Int) -> Bool {
        entries.contains { $0.field == field }
    }

    /// 마지막으로 나온 varint 값 (protobuf 규칙상 마지막 값이 이긴다).
    public func varint(_ field: Int) -> UInt64? {
        for entry in entries.reversed() where entry.field == field {
            if case .varint(let value) = entry.value { return value }
        }
        return nil
    }

    public func bytes(_ field: Int) -> Data? {
        for entry in entries.reversed() where entry.field == field {
            if case .bytes(let value) = entry.value { return value }
        }
        return nil
    }

    public func string(_ field: Int) -> String? {
        bytes(field).map { String(decoding: $0, as: UTF8.self) }
    }

    public func repeatedBytes(_ field: Int) -> [Data] {
        entries.compactMap { entry in
            guard entry.field == field, case .bytes(let value) = entry.value else { return nil }
            return value
        }
    }
}
