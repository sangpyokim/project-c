import Foundation
import CryptoKit
import ZIPFoundation

public enum ApkgError: Error, LocalizedError, Equatable {
    case cannotUnzip(String)
    case missingCollection
    case invalidMeta
    case invalidMediaList(String)
    case database(String)
    case unsupportedLayout(String)
    /// 미디어 파일이 깨져 있음 (압축 해제 실패, 크기/SHA-1 불일치)
    case corruptMedia(name: String, detail: String)

    public var errorDescription: String? {
        switch self {
        case .cannotUnzip(let detail):
            return "apkg 파일의 압축을 풀 수 없습니다. 올바른 Anki 덱 파일인지 확인하세요. (\(detail))"
        case .missingCollection:
            return "apkg 안에 컬렉션 파일(collection.anki21b / anki21 / anki2)이 없습니다."
        case .invalidMeta:
            return "apkg의 meta 파일을 해석할 수 없습니다."
        case .invalidMediaList(let detail):
            return "미디어 목록(media)을 해석할 수 없습니다: \(detail)"
        case .database(let detail):
            return "컬렉션 DB를 읽지 못했습니다: \(detail)"
        case .unsupportedLayout(let detail):
            return "지원하지 않는 컬렉션 구조입니다: \(detail)"
        case .corruptMedia(let name, let detail):
            return "미디어 파일 '\(name)'이(가) 손상돼 있어 가져오기를 중단했습니다. 기존 파일은 그대로입니다. (\(detail))"
        }
    }
}

/// zip 안의 미디어 파일 하나. `zipEntryName`("0", "1", …)이 실제 파일 `name`에 대응한다.
public struct ApkgMediaFile: Sendable, Equatable {
    public var zipEntryName: String
    public var name: String
    /// 신형 media 목록에 적힌 원본 크기 (구형은 nil)
    public var expectedSize: Int?
    /// 신형 media 목록에 적힌 SHA-1 (구형은 nil)
    public var sha1: Data?

    public init(zipEntryName: String, name: String, expectedSize: Int? = nil, sha1: Data? = nil) {
        self.zipEntryName = zipEntryName
        self.name = name
        self.expectedSize = expectedSize
        self.sha1 = sha1
    }
}

/// 압축을 푼 apkg.
public struct ApkgPackage: Sendable {
    /// 압축을 푼 임시 폴더. 다 쓰고 나면 호출한 쪽에서 지운다.
    public let directory: URL
    /// meta 파일의 version (1 legacy1, 2 legacy2, 3 latest). meta가 없으면 nil.
    public let metaVersion: Int?
    public let collection: AnkiCollection
    public let media: [ApkgMediaFile]
    /// 미디어 파일이 zstd로 압축돼 있는지 (meta version 3)
    public let mediaIsCompressed: Bool

    /// 미디어 파일을 원래 이름으로 `destination`에 저장한다. 같은 이름이 있으면 덮어쓴다.
    ///
    /// 1. 모든 파일을 압축을 푼 폴더 안의 임시 폴더에 풀고, 신형이면 크기와 SHA-1을 검증한다.
    /// 2. 하나라도 실패하면 `ApkgError.corruptMedia`를 던지고 `destination`은 건드리지 않는다.
    /// 3. 모두 통과한 뒤에만 기존 파일을 바꾼다.
    /// - Returns: 실제로 저장한 파일 수
    @discardableResult
    public func extractMedia(to destination: URL, progress: ((_ done: Int, _ total: Int) -> Void)? = nil) throws -> Int {
        let fileManager = FileManager.default
        let staging = directory.appendingPathComponent("_media_staging_\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: staging) }

        // 1. 임시 폴더에 풀고 검증
        var staged: [(file: URL, name: String)] = []
        for (index, file) in media.enumerated() {
            defer { progress?(index + 1, media.count) }
            let source = directory.appendingPathComponent(file.zipEntryName)
            let safeName = (file.name as NSString).lastPathComponent
            guard fileManager.fileExists(atPath: source.path), !safeName.isEmpty, safeName != ".", safeName != ".." else {
                continue
            }
            let stagedFile = staging.appendingPathComponent(String(index))
            do {
                if mediaIsCompressed {
                    try Zstd.decompressFile(at: source, to: stagedFile)
                } else {
                    try fileManager.copyItem(at: source, to: stagedFile)
                }
                try Self.verify(stagedFile, against: file)
            } catch let error as ApkgError {
                throw error
            } catch {
                throw ApkgError.corruptMedia(name: safeName, detail: error.localizedDescription)
            }
            staged.append((stagedFile, safeName))
        }

        // 2. 모두 통과했으니 기존 파일과 바꾼다.
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
        for item in staged {
            try FileReplacement.move(item.file, over: destination.appendingPathComponent(item.name))
        }
        return staged.count
    }

    /// 목록에 적힌 크기/SHA-1과 비교한다 (구형 apkg에는 없어서 건너뛴다).
    static func verify(_ file: URL, against entry: ApkgMediaFile) throws {
        guard entry.expectedSize != nil || entry.sha1 != nil else { return }
        let data = try Data(contentsOf: file, options: .alwaysMapped)
        if let expected = entry.expectedSize, expected != data.count {
            throw ApkgError.corruptMedia(name: entry.name, detail: "크기가 다릅니다: 목록 \(expected)바이트, 실제 \(data.count)바이트")
        }
        if let expected = entry.sha1, Data(Insecure.SHA1.hash(data: data)) != expected {
            throw ApkgError.corruptMedia(name: entry.name, detail: "SHA-1이 목록과 다릅니다")
        }
    }
}

public enum ApkgReader {
    /// apkg를 `workingDirectory` 아래 새 폴더에 풀고 컬렉션과 미디어 목록을 읽는다.
    public static func open(apkg url: URL, workingDirectory: URL) throws -> ApkgPackage {
        let fileManager = FileManager.default
        let directory = workingDirectory.appendingPathComponent("apkg-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            try fileManager.unzipItem(at: url, to: directory)
        } catch {
            throw ApkgError.cannotUnzip(error.localizedDescription)
        }
        return try read(unzippedDirectory: directory)
    }

    /// 이미 압축을 푼 폴더에서 읽는다.
    public static func read(unzippedDirectory directory: URL) throws -> ApkgPackage {
        let metaVersion = try readMetaVersion(in: directory)
        guard let kind = collectionFileKind(in: directory) else {
            throw ApkgError.missingCollection
        }

        let collectionURL: URL
        let source = directory.appendingPathComponent(kind.rawValue)
        if kind == .anki21b {
            collectionURL = directory.appendingPathComponent("collection.decompressed.sqlite")
            do {
                try Zstd.decompressFile(at: source, to: collectionURL)
            } catch {
                throw ApkgError.database("collection.anki21b 압축 해제 실패: \(error.localizedDescription)")
            }
        } else {
            collectionURL = source
        }

        let collection: AnkiCollection
        do {
            let db = try SQLiteDatabase(readOnlyAt: collectionURL)
            collection = try CollectionLoader.load(db: db, fileKind: kind)
        } catch let error as ApkgError {
            throw error
        } catch {
            throw ApkgError.database(error.localizedDescription)
        }

        // meta version 3(최신)이면 media 목록이 zstd+protobuf이고 미디어도 압축돼 있다.
        // meta가 없는데 anki21b라면 최신 형식으로 본다.
        let isLatest = (metaVersion ?? (kind == .anki21b ? 3 : 1)) >= 3
        let media = try readMediaList(in: directory, latest: isLatest)

        return ApkgPackage(
            directory: directory,
            metaVersion: metaVersion,
            collection: collection,
            media: media,
            mediaIsCompressed: isLatest
        )
    }

    /// 읽을 컬렉션 파일: anki21b → anki21 → anki2 순서.
    public static func collectionFileKind(in directory: URL) -> CollectionFileKind? {
        let fileManager = FileManager.default
        for kind in [CollectionFileKind.anki21b, .anki21, .anki2] {
            if fileManager.fileExists(atPath: directory.appendingPathComponent(kind.rawValue).path) {
                return kind
            }
        }
        return nil
    }

    /// `meta` 파일: protobuf, field 1 = version.
    static func readMetaVersion(in directory: URL) throws -> Int? {
        let url = directory.appendingPathComponent("meta")
        guard let data = try? Data(contentsOf: url) else { return nil }
        guard let message = try? ProtoMessage(data) else { throw ApkgError.invalidMeta }
        return message.varint(1).map(Int.init) ?? 0
    }

    /// `media` 파일을 읽어 zip 항목 이름 → 실제 파일 이름 목록을 만든다.
    static func readMediaList(in directory: URL, latest: Bool) throws -> [ApkgMediaFile] {
        let url = directory.appendingPathComponent("media")
        guard let raw = try? Data(contentsOf: url), !raw.isEmpty else { return [] }

        if latest {
            // MediaEntries { repeated MediaEntry entries = 1 }
            // MediaEntry { string name = 1; uint32 size = 2; bytes sha1 = 3 }
            do {
                let data = try Zstd.decompress(raw)
                let entries = try ProtoMessage(data).repeatedBytes(1)
                return try entries.enumerated().map { index, entry in
                    let message = try ProtoMessage(entry)
                    let sha1 = message.bytes(3)
                    return ApkgMediaFile(
                        zipEntryName: String(index),
                        name: message.string(1) ?? "",
                        expectedSize: message.varint(2).map { Int($0) },
                        sha1: sha1?.count == 20 ? sha1 : nil
                    )
                }
            } catch {
                throw ApkgError.invalidMediaList(error.localizedDescription)
            }
        } else {
            // {"0": "a.jpg", ...}
            guard let object = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] else {
                throw ApkgError.invalidMediaList("JSON 형식이 아닙니다")
            }
            return object.compactMap { key, value -> ApkgMediaFile? in
                guard let name = value as? String else { return nil }
                return ApkgMediaFile(zipEntryName: key, name: name)
            }
            .sorted { (Int($0.zipEntryName) ?? .max, $0.zipEntryName) < (Int($1.zipEntryName) ?? .max, $1.zipEntryName) }
        }
    }
}

/// SQLite 컬렉션에서 노트타입/덱/노트/카드/revlog를 읽는다.
enum CollectionLoader {
    static func load(db: SQLiteDatabase, fileKind: CollectionFileKind) throws -> AnkiCollection {
        var schemaVersion = 0
        var creationTime: Int64 = 0
        try db.query("SELECT ver, crt FROM col LIMIT 1") { row in
            schemaVersion = row.int(0)
            creationTime = row.int64(1)
        }

        let notetypes: [AnkiNotetype]
        let decks: [AnkiDeck]
        if try db.tableExists("notetypes") {
            notetypes = try loadNotetypesFromTables(db)
            decks = try loadDecksFromTable(db)
        } else {
            (notetypes, decks) = try loadModelsAndDecksFromColJSON(db)
        }

        var notes: [AnkiNote] = []
        try db.query("SELECT id, mid, flds, tags FROM notes ORDER BY id") { row in
            notes.append(AnkiNote(
                id: row.int64(0),
                notetypeId: row.int64(1),
                fields: row.string(2).components(separatedBy: "\u{1f}"),
                tags: row.string(3).split(whereSeparator: { $0 == " " || $0 == "\u{3000}" }).map(String.init)
            ))
        }

        let cardColumns = try db.columns(of: "cards")
        let dataColumn = cardColumns.contains("data") ? "data" : "''"
        var cards: [AnkiCard] = []
        try db.query("""
            SELECT id, nid, did, ord, type, queue, due, ivl, factor, reps, lapses, odue, odid, \(dataColumn)
            FROM cards ORDER BY id
            """) { row in
            cards.append(AnkiCard(
                id: row.int64(0), noteId: row.int64(1), deckId: row.int64(2), ord: row.int(3),
                type: row.int(4), queue: row.int(5), due: row.int64(6), interval: row.int(7),
                factor: row.int(8), reps: row.int(9), lapses: row.int(10),
                originalDue: row.int64(11), originalDeckId: row.int64(12), data: row.string(13)
            ))
        }

        var revlog: [AnkiRevlog] = []
        try db.query("SELECT id, cid, ease, ivl, lastIvl, factor, time, type FROM revlog ORDER BY id") { row in
            revlog.append(AnkiRevlog(
                id: row.int64(0), cardId: row.int64(1), ease: row.int(2), interval: row.int(3),
                lastInterval: row.int(4), factor: row.int(5), time: row.int(6), type: row.int(7)
            ))
        }

        return AnkiCollection(
            fileKind: fileKind,
            schemaVersion: schemaVersion,
            creationTime: creationTime,
            notetypes: notetypes,
            decks: decks,
            notes: notes,
            cards: cards,
            revlog: revlog
        )
    }

    // MARK: schema 18 (별도 테이블 + protobuf config)

    static func loadNotetypesFromTables(_ db: SQLiteDatabase) throws -> [AnkiNotetype] {
        var fieldsByType: [Int64: [(Int, String)]] = [:]
        try db.query("SELECT ntid, ord, name FROM fields") { row in
            fieldsByType[row.int64(0), default: []].append((row.int(1), row.string(2)))
        }

        var templatesByType: [Int64: [AnkiTemplate]] = [:]
        try db.query("SELECT ntid, ord, name, config FROM templates") { row in
            let config = (try? ProtoMessage(row.data(3)))
            templatesByType[row.int64(0), default: []].append(AnkiTemplate(
                ord: row.int(1),
                name: row.string(2),
                qfmt: config?.string(1) ?? "",
                afmt: config?.string(2) ?? ""
            ))
        }

        var result: [AnkiNotetype] = []
        try db.query("SELECT id, name, config FROM notetypes ORDER BY id") { row in
            let id = row.int64(0)
            let config = try? ProtoMessage(row.data(2))
            let kindValue = config?.varint(1) ?? 0
            result.append(AnkiNotetype(
                id: id,
                name: row.string(1),
                kind: kindValue == 1 ? .cloze : .normal,
                css: config?.string(3) ?? "",
                fields: (fieldsByType[id] ?? []).sorted { $0.0 < $1.0 }.map(\.1),
                templates: (templatesByType[id] ?? []).sorted { $0.ord < $1.ord }
            ))
        }
        // notetypes에 없는 ntid의 fields/templates 행(고아)은 무시된다.
        return result
    }

    static func loadDecksFromTable(_ db: SQLiteDatabase) throws -> [AnkiDeck] {
        var decks: [AnkiDeck] = []
        try db.query("SELECT id, name, kind FROM decks ORDER BY id") { row in
            // kind: oneof { NormalDeck normal = 1; FilteredDeck filtered = 2; }
            let kind = try? ProtoMessage(row.data(2))
            if kind?.has(2) == true { return }
            let name = row.string(1).replacingOccurrences(of: "\u{1f}", with: "::")
            decks.append(AnkiDeck(id: row.int64(0), name: name))
        }
        return decks
    }

    // MARK: schema 11 (col 테이블 JSON)

    static func loadModelsAndDecksFromColJSON(_ db: SQLiteDatabase) throws -> ([AnkiNotetype], [AnkiDeck]) {
        var modelsJSON = ""
        var decksJSON = ""
        try db.query("SELECT models, decks FROM col LIMIT 1") { row in
            modelsJSON = row.string(0)
            decksJSON = row.string(1)
        }

        guard let models = try? JSONSerialization.jsonObject(with: Data(modelsJSON.utf8)) as? [String: Any],
              let decksObject = try? JSONSerialization.jsonObject(with: Data(decksJSON.utf8)) as? [String: Any]
        else {
            throw ApkgError.unsupportedLayout("col.models / col.decks JSON을 해석할 수 없습니다")
        }

        var notetypes: [AnkiNotetype] = []
        for (key, value) in models {
            guard let model = value as? [String: Any] else { continue }
            let id = int64(model["id"]) ?? Int64(key) ?? 0
            let fields = (model["flds"] as? [[String: Any]] ?? [])
                .map { (int64($0["ord"]) ?? 0, $0["name"] as? String ?? "") }
                .sorted { $0.0 < $1.0 }
                .map(\.1)
            let templates = (model["tmpls"] as? [[String: Any]] ?? []).map {
                AnkiTemplate(
                    ord: Int(int64($0["ord"]) ?? 0),
                    name: $0["name"] as? String ?? "",
                    qfmt: $0["qfmt"] as? String ?? "",
                    afmt: $0["afmt"] as? String ?? ""
                )
            }
            .sorted { $0.ord < $1.ord }
            notetypes.append(AnkiNotetype(
                id: id,
                name: model["name"] as? String ?? "",
                kind: int64(model["type"]) == 1 ? .cloze : .normal,
                css: model["css"] as? String ?? "",
                fields: fields,
                templates: templates
            ))
        }

        var decks: [AnkiDeck] = []
        for (key, value) in decksObject {
            guard let deck = value as? [String: Any] else { continue }
            let isFiltered = (int64(deck["dyn"]) ?? 0) != 0
            if isFiltered { continue }
            let id = int64(deck["id"]) ?? Int64(key) ?? 0
            decks.append(AnkiDeck(id: id, name: deck["name"] as? String ?? ""))
        }

        return (notetypes.sorted { $0.id < $1.id }, decks.sorted { $0.id < $1.id })
    }

    /// JSON 숫자/불리언/문자열을 Int64로.
    private static func int64(_ value: Any?) -> Int64? {
        switch value {
        case let number as NSNumber: return number.int64Value
        case let string as String: return Int64(string)
        default: return nil
        }
    }
}
