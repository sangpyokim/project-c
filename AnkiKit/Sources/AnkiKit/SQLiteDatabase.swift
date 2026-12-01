import Foundation
import SQLite3

/// 읽기 전용 SQLite 연결. 연결 직후 Anki의 `unicase` collation을 등록한다.
final class SQLiteDatabase {
    struct Failure: Error, LocalizedError {
        let message: String
        var errorDescription: String? { "컬렉션 DB를 읽지 못했습니다: \(message)" }
    }

    private var handle: OpaquePointer?

    /// WAL 모드로 저장된 파일도 -wal/-shm 없이 열 수 있도록 `immutable=1` URI로 연다.
    init(readOnlyAt url: URL) throws {
        let uri = url.absoluteString + "?immutable=1"
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_URI
        let status = sqlite3_open_v2(uri, &handle, flags, nil)
        guard status == SQLITE_OK, let handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "열기 실패(\(status))"
            if let handle { sqlite3_close(handle) }
            self.handle = nil
            throw Failure(message: message)
        }
        try Self.registerUnicase(on: handle)
    }

    deinit {
        if let handle { sqlite3_close(handle) }
    }

    /// Anki(rslib)는 `unicase` collation으로 인덱스를 만든다. 등록하지 않으면
    /// "no such collation sequence: unicase"나 "no query solution"으로 조회가 실패한다.
    static func registerUnicase(on db: OpaquePointer) throws {
        let status = sqlite3_create_collation_v2(db, "unicase", SQLITE_UTF8, nil, { _, length1, pointer1, length2, pointer2 in
            let left = String(decoding: UnsafeRawBufferPointer(start: pointer1, count: Int(length1)), as: UTF8.self)
            let right = String(decoding: UnsafeRawBufferPointer(start: pointer2, count: Int(length2)), as: UTF8.self)
            return unicaseCompare(left, right)
        }, nil)
        guard status == SQLITE_OK else {
            throw Failure(message: "unicase collation 등록 실패(\(status))")
        }
    }

    func query(_ sql: String, _ body: (Row) throws -> Void) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw Failure(message: lastError)
        }
        defer { sqlite3_finalize(statement) }
        let row = Row(statement: statement)
        while true {
            let step = sqlite3_step(statement)
            if step == SQLITE_ROW {
                try body(row)
            } else if step == SQLITE_DONE {
                break
            } else {
                throw Failure(message: lastError)
            }
        }
    }

    func tableExists(_ name: String) throws -> Bool {
        var found = false
        try query("SELECT name FROM sqlite_master WHERE type = 'table' AND name = '\(name)'") { _ in found = true }
        return found
    }

    func columns(of table: String) throws -> Set<String> {
        var names = Set<String>()
        try query("PRAGMA table_info(\(table))") { row in names.insert(row.string(1)) }
        return names
    }

    private var lastError: String {
        handle.map { String(cString: sqlite3_errmsg($0)) } ?? "연결 없음"
    }

    struct Row {
        let statement: OpaquePointer

        func int64(_ column: Int32) -> Int64 { sqlite3_column_int64(statement, column) }
        func int(_ column: Int32) -> Int { Int(sqlite3_column_int64(statement, column)) }
        func isNull(_ column: Int32) -> Bool { sqlite3_column_type(statement, column) == SQLITE_NULL }

        func string(_ column: Int32) -> String {
            guard let text = sqlite3_column_text(statement, column) else { return "" }
            return String(cString: text)
        }

        func data(_ column: Int32) -> Data {
            let count = Int(sqlite3_column_bytes(statement, column))
            guard count > 0, let blob = sqlite3_column_blob(statement, column) else { return Data() }
            return Data(bytes: blob, count: count)
        }
    }
}

/// 대소문자를 무시한 비교. 소문자로 바꾼 뒤 유니코드 스칼라 순서로 비교한다.
func unicaseCompare(_ left: String, _ right: String) -> Int32 {
    let a = left.lowercased().unicodeScalars
    let b = right.lowercased().unicodeScalars
    var leftIterator = a.makeIterator()
    var rightIterator = b.makeIterator()
    while true {
        let x = leftIterator.next()
        let y = rightIterator.next()
        switch (x, y) {
        case (nil, nil): return 0
        case (nil, _): return -1
        case (_, nil): return 1
        case let (x?, y?):
            if x.value < y.value { return -1 }
            if x.value > y.value { return 1 }
        }
    }
}
