import Foundation
import CryptoKit
import SQLite3
import ZIPFoundation
@testable import AnkiKit

// MARK: protobuf 쓰기 (테스트용)

struct ProtoWriter {
    private(set) var data = Data()

    mutating func varint(_ value: UInt64) {
        var v = value
        while v >= 0x80 {
            data.append(UInt8(v & 0x7F) | 0x80)
            v >>= 7
        }
        data.append(UInt8(v))
    }

    mutating func field(_ number: Int, varint value: UInt64) {
        varint(UInt64(number << 3 | 0))
        varint(value)
    }

    mutating func field(_ number: Int, bytes value: Data) {
        varint(UInt64(number << 3 | 2))
        varint(UInt64(value.count))
        data.append(value)
    }

    mutating func field(_ number: Int, string value: String) {
        field(number, bytes: Data(value.utf8))
    }

    static func message(_ build: (inout ProtoWriter) -> Void) -> Data {
        var writer = ProtoWriter()
        build(&writer)
        return writer.data
    }
}

// MARK: SQLite 쓰기 (테스트용)

final class SQLiteWriter {
    private var db: OpaquePointer?

    init(path: URL, registerUnicase: Bool = true) throws {
        guard sqlite3_open(path.path, &db) == SQLITE_OK, let db else {
            throw NSError(domain: "SQLiteWriter", code: 1)
        }
        if registerUnicase {
            try SQLiteDatabase.registerUnicase(on: db)
        }
    }

    deinit { sqlite3_close(db) }

    func exec(_ sql: String) throws {
        var error: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &error) != SQLITE_OK {
            let message = error.map { String(cString: $0) } ?? "?"
            sqlite3_free(error)
            throw NSError(domain: "SQLiteWriter", code: 2, userInfo: [NSLocalizedDescriptionKey: message + " — " + sql])
        }
    }

    enum Value {
        case int(Int64)
        case text(String)
        case blob(Data)
    }

    func insert(_ sql: String, _ values: [Value]) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw NSError(domain: "SQLiteWriter", code: 3, userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
        }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (offset, value) in values.enumerated() {
            let index = Int32(offset + 1)
            switch value {
            case .int(let v): sqlite3_bind_int64(statement, index, v)
            case .text(let v): sqlite3_bind_text(statement, index, v, -1, transient)
            case .blob(let v):
                _ = v.withUnsafeBytes { raw in
                    sqlite3_bind_blob(statement, index, raw.baseAddress, Int32(v.count), transient)
                }
            }
        }
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw NSError(domain: "SQLiteWriter", code: 4, userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
        }
    }
}

// MARK: 테스트용 컬렉션 내용

/// 신형/구형 apkg에 똑같이 들어가는 테스트 데이터.
enum Fixture {
    static let crt: Int64 = 1_600_000_000
    static let wordNotetypeId: Int64 = 1_000
    static let clozeNotetypeId: Int64 = 2_000
    static let orphanNotetypeId: Int64 = 9_999

    static let defaultDeckId: Int64 = 1
    static let parentDeckId: Int64 = 10
    static let childADeckId: Int64 = 11
    static let childBDeckId: Int64 = 12
    static let filteredDeckId: Int64 = 20

    static let wordCSS = ".card { background-color: #f1f3f5; } .replay-button svg { width: 30px !important; }"

    static let wordNotetype = AnkiNotetype(
        id: wordNotetypeId, name: "단어", kind: .normal, css: wordCSS,
        fields: ["예문", "뜻"],
        templates: [AnkiTemplate(
            ord: 0, name: "카드 1",
            qfmt: "<div class=\"word-text\">{{예문}}</div>",
            afmt: "<div class=\"word-text\">{{예문}}</div><div class=\"meaning-text\">{{뜻}}</div>"
        )]
    )

    static let clozeNotetype = AnkiNotetype(
        id: clozeNotetypeId, name: "Cloze", kind: .cloze, css: ".card { color: black; }",
        fields: ["Text", "Back Extra"],
        templates: [AnkiTemplate(ord: 0, name: "Cloze", qfmt: "{{cloze:Text}}", afmt: "{{cloze:Text}}<br>\n{{Back Extra}}")]
    )

    /// (id, 이름(:: 구분), 필터 덱 여부)
    static let decks: [(Int64, String, Bool)] = [
        (defaultDeckId, "Default", false),
        (parentDeckId, "부모", false),
        (childADeckId, "부모::자식A", false),
        (childBDeckId, "부모::자식B", false),
        (filteredDeckId, "필터", true),
    ]

    static let notes: [AnkiNote] = [
        AnkiNote(id: 100, notetypeId: wordNotetypeId, fields: ["hold [sound:hold.mp3]", "v. 들다, 잡다"], tags: ["LC::Part01::Day01", "핵심어휘::Day01"]),
        AnkiNote(id: 101, notetypeId: wordNotetypeId, fields: ["arrange [sound:arrange.mp3]", "v. 정리하다"], tags: []),
        AnkiNote(id: 102, notetypeId: clozeNotetypeId, fields: ["{{c1::서울}}은 {{c2::한국::나라}}의 수도", "추가 설명"], tags: ["geo"]),
    ]

    static let learningDueTimestamp: Int64 = 1_700_000_123

    /// 카드 id 규칙: 1xxx
    static let cards: [AnkiCard] = [
        // 새 카드 (순서 번호 5)
        AnkiCard(id: 1001, noteId: 100, deckId: childADeckId, ord: 0, type: 0, queue: 0, due: 5, data: "{}"),
        // 당일 학습 카드 (unix 초 due)
        AnkiCard(id: 1002, noteId: 101, deckId: childADeckId, ord: 0, type: 1, queue: 1, due: learningDueTimestamp, reps: 1, data: "{}"),
        // 복습 카드 + revlog(중간에 초기화)
        AnkiCard(id: 1003, noteId: 100, deckId: childBDeckId, ord: 0, type: 2, queue: 2, due: 100, interval: 10, factor: 2500, reps: 9, lapses: 1, data: "{}"),
        // 복습 카드, revlog 없음, cards.data에 FSRS 상태
        AnkiCard(id: 1004, noteId: 101, deckId: childBDeckId, ord: 0, type: 2, queue: 2, due: 101, interval: 20, reps: 4, lapses: 0, data: #"{"s":12.5,"d":6.25,"dr":0.9}"#),
        // 복습 카드, revlog 없음, cards.data 비어 있음 → stability = ivl, difficulty = 5
        AnkiCard(id: 1005, noteId: 101, deckId: childBDeckId, ord: 0, type: 2, queue: 2, due: 102, interval: 7, reps: 3, lapses: 2, data: "{}"),
        // 필터 덱에 들어간 복습 카드: odid/odue를 써야 한다.
        AnkiCard(id: 1006, noteId: 100, deckId: filteredDeckId, ord: 0, type: 2, queue: 2, due: -100_000, interval: 3, originalDue: 150, originalDeckId: childADeckId, data: "{}"),
        // 일시정지된 복습 카드
        AnkiCard(id: 1007, noteId: 101, deckId: parentDeckId, ord: 0, type: 2, queue: -1, due: 103, interval: 4, data: "{}"),
        // cloze 카드 (c1, c2)
        AnkiCard(id: 1008, noteId: 102, deckId: parentDeckId, ord: 0, type: 0, queue: 0, due: 6, data: "{}"),
        AnkiCard(id: 1009, noteId: 102, deckId: parentDeckId, ord: 1, type: 0, queue: 0, due: 7, data: "{}"),
        // 묻어둔(buried) 새 카드 → 일반 새 카드로 취급
        AnkiCard(id: 1010, noteId: 100, deckId: childADeckId, ord: 0, type: 0, queue: -3, due: 8, data: "{}"),
    ]

    /// revlog id는 ms 타임스탬프
    static let revlog: [AnkiRevlog] = [
        AnkiRevlog(id: 1_650_000_000_000, cardId: 1003, ease: 3, interval: -600, lastInterval: 0, type: 0),
        AnkiRevlog(id: 1_650_100_000_000, cardId: 1003, ease: 1, interval: 1, lastInterval: -600, type: 1),
        // 초기화(Forget): ease 0, ivl 0
        AnkiRevlog(id: 1_651_000_000_000, cardId: 1003, ease: 0, interval: 0, lastInterval: 1, type: 4),
        AnkiRevlog(id: 1_652_000_000_000, cardId: 1003, ease: 3, interval: -600, lastInterval: 0, type: 0),
        AnkiRevlog(id: 1_652_000_600_000, cardId: 1003, ease: 3, interval: 1, lastInterval: -600, type: 0),
        AnkiRevlog(id: 1_652_100_000_000, cardId: 1003, ease: 4, interval: 10, lastInterval: 1, type: 1),
        // 날짜 변경(Set due date): ease 0, ivl != 0 → 무시
        AnkiRevlog(id: 1_652_200_000_000, cardId: 1003, ease: 0, interval: 12, lastInterval: 10, type: 5),
    ]

    static let media: [(name: String, content: Data)] = [
        ("hold.mp3", Data("ID3-hold-audio".utf8)),
        ("arrange.mp3", Data("ID3-arrange-audio".utf8)),
        ("사진.png", Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3])),
    ]
}

// MARK: apkg 만들기

enum TestApkg {
    struct Options {
        /// 신형 apkg에 "업데이트하라"는 더미 collection.anki2도 넣을지
        var includeLegacyDummy = true
        /// zstd 프레임에 원본 크기를 적지 않기 (스트리밍 해제 검증)
        var omitZstdContentSize = true
        /// DB를 WAL 모드로 저장
        var walMode = true
        /// 일부러 망가뜨릴 미디어 (Fixture.media 인덱스 → 망가뜨리는 방식)
        var corruptMedia: [Int: MediaCorruption] = [:]
    }

    enum MediaCorruption {
        /// zstd 프레임을 중간에서 자른다 (압축 해제 실패)
        case truncated
        /// 압축은 정상이지만 내용이 목록의 SHA-1/크기와 다르다
        case wrongContent
    }

    static func sha1(_ data: Data) -> Data {
        Data(Insecure.SHA1.hash(data: data))
    }

    static func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("AnkiKitTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// 신형 (meta version 3, collection.anki21b, schema 18, zstd)
    static func makeLatest(options: Options = Options()) throws -> URL {
        let work = try temporaryDirectory()
        let staging = work.appendingPathComponent("staging", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)

        let dbURL = work.appendingPathComponent("schema18.sqlite")
        try buildSchema18(at: dbURL, walMode: options.walMode)
        let raw = try Data(contentsOf: dbURL)
        try Zstd.compress(raw, includeContentSize: !options.omitZstdContentSize)
            .write(to: staging.appendingPathComponent("collection.anki21b"))

        if options.includeLegacyDummy {
            try buildLegacyDummy(at: staging.appendingPathComponent("collection.anki2"))
        }

        // meta: version = 3
        try ProtoWriter.message { $0.field(1, varint: 3) }.write(to: staging.appendingPathComponent("meta"))

        // media: MediaEntries { repeated MediaEntry entries = 1 }
        let mediaList = ProtoWriter.message { writer in
            for item in Fixture.media {
                let entry = ProtoWriter.message { e in
                    e.field(1, string: item.name)
                    e.field(2, varint: UInt64(item.content.count))
                    e.field(3, bytes: sha1(item.content))
                }
                writer.field(1, bytes: entry)
            }
        }
        try Zstd.compress(mediaList, includeContentSize: !options.omitZstdContentSize)
            .write(to: staging.appendingPathComponent("media"))
        for (index, item) in Fixture.media.enumerated() {
            var compressed = try Zstd.compress(item.content, includeContentSize: !options.omitZstdContentSize)
            switch options.corruptMedia[index] {
            case .truncated:
                compressed = compressed.prefix(compressed.count / 2)
            case .wrongContent:
                compressed = try Zstd.compress(Data("가짜 \(item.name)".utf8), includeContentSize: !options.omitZstdContentSize)
            case nil:
                break
            }
            try compressed.write(to: staging.appendingPathComponent(String(index)))
        }

        return try zip(staging, to: work.appendingPathComponent("latest.apkg"))
    }

    /// 구형 ("Support older Anki versions"): collection.anki21 (schema 11), media JSON, 압축 없음
    static func makeLegacy(collectionName: String = "collection.anki21", includeAnki2Dummy: Bool = true) throws -> URL {
        let work = try temporaryDirectory()
        let staging = work.appendingPathComponent("staging", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)

        try buildSchema11(at: staging.appendingPathComponent(collectionName))
        if includeAnki2Dummy && collectionName != "collection.anki2" {
            try buildLegacyDummy(at: staging.appendingPathComponent("collection.anki2"))
        }
        try ProtoWriter.message { $0.field(1, varint: 2) }.write(to: staging.appendingPathComponent("meta"))

        var mediaMap: [String: String] = [:]
        for (index, item) in Fixture.media.enumerated() {
            mediaMap[String(index)] = item.name
            try item.content.write(to: staging.appendingPathComponent(String(index)))
        }
        try JSONSerialization.data(withJSONObject: mediaMap).write(to: staging.appendingPathComponent("media"))

        return try zip(staging, to: work.appendingPathComponent("legacy.apkg"))
    }

    static func zip(_ directory: URL, to destination: URL) throws -> URL {
        let archive = try Archive(url: destination, accessMode: .create)
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
        for name in names {
            try archive.addEntry(with: name, relativeTo: directory, compressionMethod: .deflate)
        }
        return destination
    }

    // MARK: 공통 테이블

    static func createCommonTables(_ db: SQLiteWriter, ver: Int, models: String, decks: String) throws {
        try db.exec("""
        CREATE TABLE col (id integer PRIMARY KEY, crt integer NOT NULL, mod integer NOT NULL, scm integer NOT NULL,
          ver integer NOT NULL, dty integer NOT NULL, usn integer NOT NULL, ls integer NOT NULL, conf text NOT NULL,
          models text NOT NULL, decks text NOT NULL, dconf text NOT NULL, tags text NOT NULL);
        CREATE TABLE notes (id integer PRIMARY KEY, guid text NOT NULL, mid integer NOT NULL, mod integer NOT NULL,
          usn integer NOT NULL, tags text NOT NULL, flds text NOT NULL, sfld integer NOT NULL, csum integer NOT NULL,
          flags integer NOT NULL, data text NOT NULL);
        CREATE TABLE cards (id integer PRIMARY KEY, nid integer NOT NULL, did integer NOT NULL, ord integer NOT NULL,
          mod integer NOT NULL, usn integer NOT NULL, type integer NOT NULL, queue integer NOT NULL, due integer NOT NULL,
          ivl integer NOT NULL, factor integer NOT NULL, reps integer NOT NULL, lapses integer NOT NULL, left integer NOT NULL,
          odue integer NOT NULL, odid integer NOT NULL, flags integer NOT NULL, data text NOT NULL);
        CREATE TABLE revlog (id integer PRIMARY KEY, cid integer NOT NULL, usn integer NOT NULL, ease integer NOT NULL,
          ivl integer NOT NULL, lastIvl integer NOT NULL, factor integer NOT NULL, time integer NOT NULL, type integer NOT NULL);
        """)
        try db.insert("INSERT INTO col VALUES (1, ?, 0, 0, ?, 0, 0, 0, '{}', ?, ?, '{}', '{}')",
                      [.int(Fixture.crt), .int(Int64(ver)), .text(models), .text(decks)])
        for note in Fixture.notes {
            try db.insert("INSERT INTO notes VALUES (?, 'guid', ?, 0, 0, ?, ?, '', 0, 0, '')", [
                .int(note.id), .int(note.notetypeId),
                .text(note.tags.isEmpty ? "" : " " + note.tags.joined(separator: " ") + " "),
                .text(note.fields.joined(separator: "\u{1f}")),
            ])
        }
        for card in Fixture.cards {
            try db.insert("INSERT INTO cards VALUES (?, ?, ?, ?, 0, 0, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, 0, ?)", [
                .int(card.id), .int(card.noteId), .int(card.deckId), .int(Int64(card.ord)),
                .int(Int64(card.type)), .int(Int64(card.queue)), .int(card.due), .int(Int64(card.interval)),
                .int(Int64(card.factor)), .int(Int64(card.reps)), .int(Int64(card.lapses)),
                .int(card.originalDue), .int(card.originalDeckId), .text(card.data),
            ])
        }
        for entry in Fixture.revlog {
            try db.insert("INSERT INTO revlog VALUES (?, ?, 0, ?, ?, ?, ?, ?, ?)", [
                .int(entry.id), .int(entry.cardId), .int(Int64(entry.ease)), .int(Int64(entry.interval)),
                .int(Int64(entry.lastInterval)), .int(Int64(entry.factor)), .int(Int64(entry.time)), .int(Int64(entry.type)),
            ])
        }
    }

    // MARK: schema 18

    static func buildSchema18(at url: URL, walMode: Bool) throws {
        let db = try SQLiteWriter(path: url)
        if walMode { try db.exec("PRAGMA journal_mode = WAL;") }
        try createCommonTables(db, ver: 18, models: "", decks: "")
        try db.exec("""
        CREATE TABLE fields (ntid integer NOT NULL, ord integer NOT NULL, name text NOT NULL COLLATE unicase,
          config blob NOT NULL, PRIMARY KEY (ntid, ord)) without rowid;
        CREATE UNIQUE INDEX idx_fields_name_ntid ON fields (name, ntid);
        CREATE TABLE templates (ntid integer NOT NULL, ord integer NOT NULL, name text NOT NULL COLLATE unicase,
          mtime_secs integer NOT NULL, usn integer NOT NULL, config blob NOT NULL, PRIMARY KEY (ntid, ord)) without rowid;
        CREATE UNIQUE INDEX idx_templates_name_ntid ON templates (name, ntid);
        CREATE TABLE notetypes (id integer NOT NULL PRIMARY KEY, name text NOT NULL COLLATE unicase,
          mtime_secs integer NOT NULL, usn integer NOT NULL, config blob NOT NULL);
        CREATE UNIQUE INDEX idx_notetypes_name ON notetypes (name);
        CREATE TABLE decks (id integer PRIMARY KEY NOT NULL, name text NOT NULL COLLATE unicase,
          mtime_secs integer NOT NULL, usn integer NOT NULL, common blob NOT NULL, kind blob NOT NULL);
        CREATE UNIQUE INDEX idx_decks_name ON decks (name);
        """)

        for notetype in [Fixture.wordNotetype, Fixture.clozeNotetype] {
            // config: field 1 = kind (cloze만 1), field 3 = css
            let config = ProtoWriter.message { w in
                if notetype.kind == .cloze { w.field(1, varint: 1) }
                w.field(3, string: notetype.css)
            }
            try db.insert("INSERT INTO notetypes VALUES (?, ?, 0, 0, ?)", [.int(notetype.id), .text(notetype.name), .blob(config)])
            for (ord, name) in notetype.fields.enumerated() {
                try db.insert("INSERT INTO fields VALUES (?, ?, ?, ?)", [.int(notetype.id), .int(Int64(ord)), .text(name), .blob(Data())])
            }
            for template in notetype.templates {
                let config = ProtoWriter.message { w in
                    w.field(1, string: template.qfmt)
                    w.field(2, string: template.afmt)
                }
                try db.insert("INSERT INTO templates VALUES (?, ?, ?, 0, 0, ?)", [
                    .int(notetype.id), .int(Int64(template.ord)), .text(template.name), .blob(config),
                ])
            }
        }
        // notetypes에 없는 고아 fields/templates 행 (실제 ETS 파일에 있음)
        try db.insert("INSERT INTO fields VALUES (?, 0, 'Front', ?)", [.int(Fixture.orphanNotetypeId), .blob(Data())])
        try db.insert("INSERT INTO templates VALUES (?, 0, 'Card 1', 0, 0, ?)", [
            .int(Fixture.orphanNotetypeId), .blob(ProtoWriter.message { $0.field(1, string: "{{Front}}") }),
        ])

        for (id, name, filtered) in Fixture.decks {
            // kind: oneof { normal = 1; filtered = 2 }
            let kind = ProtoWriter.message { w in
                w.field(filtered ? 2 : 1, bytes: ProtoWriter.message { $0.field(1, varint: 1) })
            }
            try db.insert("INSERT INTO decks VALUES (?, ?, 0, 0, ?, ?)", [
                .int(id), .text(name.replacingOccurrences(of: "::", with: "\u{1f}")), .blob(Data()), .blob(kind),
            ])
        }
        if walMode { try db.exec("PRAGMA wal_checkpoint(TRUNCATE);") }
    }

    // MARK: schema 11

    static func buildSchema11(at url: URL) throws {
        func modelJSON(_ notetype: AnkiNotetype) -> [String: Any] {
            [
                "id": notetype.id,
                "name": notetype.name,
                "type": notetype.kind.rawValue,
                "css": notetype.css,
                "flds": notetype.fields.enumerated().map { ["name": $1, "ord": $0] },
                "tmpls": notetype.templates.map { ["name": $0.name, "ord": $0.ord, "qfmt": $0.qfmt, "afmt": $0.afmt] },
            ]
        }
        let models: [String: Any] = [
            String(Fixture.wordNotetypeId): modelJSON(Fixture.wordNotetype),
            String(Fixture.clozeNotetypeId): modelJSON(Fixture.clozeNotetype),
        ]
        var decks: [String: Any] = [:]
        for (id, name, filtered) in Fixture.decks {
            decks[String(id)] = ["id": id, "name": name, "dyn": filtered ? 1 : 0]
        }
        let modelsText = String(decoding: try JSONSerialization.data(withJSONObject: models), as: UTF8.self)
        let decksText = String(decoding: try JSONSerialization.data(withJSONObject: decks), as: UTF8.self)

        let db = try SQLiteWriter(path: url, registerUnicase: false)
        try createCommonTables(db, ver: 11, models: modelsText, decks: decksText)
    }

    /// "최신 Anki로 업데이트하라"는 노트 하나만 든 더미 collection.anki2
    static func buildLegacyDummy(at url: URL) throws {
        let db = try SQLiteWriter(path: url, registerUnicase: false)
        try db.exec("""
        CREATE TABLE col (id integer PRIMARY KEY, crt integer NOT NULL, ver integer NOT NULL, models text NOT NULL, decks text NOT NULL);
        CREATE TABLE notes (id integer PRIMARY KEY, mid integer NOT NULL, flds text NOT NULL, tags text NOT NULL);
        CREATE TABLE cards (id integer PRIMARY KEY, nid integer NOT NULL, did integer NOT NULL, ord integer NOT NULL,
          type integer NOT NULL, queue integer NOT NULL, due integer NOT NULL, ivl integer NOT NULL, factor integer NOT NULL,
          reps integer NOT NULL, lapses integer NOT NULL, odue integer NOT NULL, odid integer NOT NULL, data text NOT NULL);
        CREATE TABLE revlog (id integer PRIMARY KEY, cid integer NOT NULL, ease integer NOT NULL, ivl integer NOT NULL,
          lastIvl integer NOT NULL, factor integer NOT NULL, time integer NOT NULL, type integer NOT NULL);
        """)
        try db.insert("INSERT INTO col VALUES (1, 0, 11, ?, ?)", [
            .text(#"{"1":{"id":1,"name":"Basic","type":0,"css":"","flds":[{"name":"Front","ord":0}],"tmpls":[{"name":"Card 1","ord":0,"qfmt":"{{Front}}","afmt":"{{Front}}"}]}}"#),
            .text(#"{"1":{"id":1,"name":"Default","dyn":0}}"#),
        ])
        try db.insert("INSERT INTO notes VALUES (1, 1, ?, '')", [.text("최신 Anki 버전으로 업데이트한 후 다시 가져오세요.")])
        try db.insert("INSERT INTO cards VALUES (1, 1, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, '')", [])
    }
}
