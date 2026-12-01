import XCTest
import SQLite3
import FSRS
@testable import AnkiKit

final class ApkgReaderTests: XCTestCase {
    var workDirs: [URL] = []

    override func tearDownWithError() throws {
        for url in workDirs { try? FileManager.default.removeItem(at: url) }
    }

    func open(_ apkg: URL) throws -> ApkgPackage {
        let work = try TestApkg.temporaryDirectory()
        workDirs.append(work)
        workDirs.append(apkg.deletingLastPathComponent())
        return try ApkgReader.open(apkg: apkg, workingDirectory: work)
    }

    // MARK: 포맷 판별과 우선순위

    func testLatestFormatPrefersAnki21bOverDummyAnki2() throws {
        let package = try open(try TestApkg.makeLatest())
        XCTAssertEqual(package.collection.fileKind, .anki21b)
        XCTAssertEqual(package.metaVersion, 3)
        XCTAssertTrue(package.mediaIsCompressed)
        XCTAssertEqual(package.collection.schemaVersion, 18)
        // 더미 anki2(노트 1개)가 아니라 실제 컬렉션을 읽었는지
        XCTAssertEqual(package.collection.notes.count, Fixture.notes.count)
    }

    func testLegacyAnki21PreferredOverAnki2() throws {
        let package = try open(try TestApkg.makeLegacy(collectionName: "collection.anki21", includeAnki2Dummy: true))
        XCTAssertEqual(package.collection.fileKind, .anki21)
        XCTAssertEqual(package.metaVersion, 2)
        XCTAssertFalse(package.mediaIsCompressed)
        XCTAssertEqual(package.collection.schemaVersion, 11)
        XCTAssertEqual(package.collection.notes.count, Fixture.notes.count)
    }

    func testLegacyAnki2Only() throws {
        let package = try open(try TestApkg.makeLegacy(collectionName: "collection.anki2", includeAnki2Dummy: false))
        XCTAssertEqual(package.collection.fileKind, .anki2)
        XCTAssertEqual(package.collection.notes.count, Fixture.notes.count)
    }

    func testCollectionFileKindOrder() throws {
        let dir = try TestApkg.temporaryDirectory()
        workDirs.append(dir)
        XCTAssertNil(ApkgReader.collectionFileKind(in: dir))
        FileManager.default.createFile(atPath: dir.appendingPathComponent("collection.anki2").path, contents: Data())
        XCTAssertEqual(ApkgReader.collectionFileKind(in: dir), .anki2)
        FileManager.default.createFile(atPath: dir.appendingPathComponent("collection.anki21").path, contents: Data())
        XCTAssertEqual(ApkgReader.collectionFileKind(in: dir), .anki21)
        FileManager.default.createFile(atPath: dir.appendingPathComponent("collection.anki21b").path, contents: Data())
        XCTAssertEqual(ApkgReader.collectionFileKind(in: dir), .anki21b)
    }

    func testMissingCollectionThrowsKoreanError() throws {
        let work = try TestApkg.temporaryDirectory()
        workDirs.append(work)
        let staging = work.appendingPathComponent("s")
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: staging.appendingPathComponent("readme.txt"))
        let apkg = try TestApkg.zip(staging, to: work.appendingPathComponent("empty.apkg"))
        XCTAssertThrowsError(try ApkgReader.open(apkg: apkg, workingDirectory: work)) { error in
            XCTAssertEqual(error as? ApkgError, .missingCollection)
            XCTAssertTrue(error.localizedDescription.contains("컬렉션 파일"))
        }
    }

    func testNotAZipThrows() throws {
        let work = try TestApkg.temporaryDirectory()
        workDirs.append(work)
        let bogus = work.appendingPathComponent("bogus.apkg")
        try Data("not a zip".utf8).write(to: bogus)
        XCTAssertThrowsError(try ApkgReader.open(apkg: bogus, workingDirectory: work)) { error in
            guard case .cannotUnzip = error as? ApkgError else { return XCTFail("\(error)") }
        }
    }

    // MARK: 신형: meta/media protobuf, zstd

    func testLatestMediaListAndExtraction() throws {
        let package = try open(try TestApkg.makeLatest(options: .init(omitZstdContentSize: true)))
        XCTAssertEqual(package.media.map(\.name), Fixture.media.map(\.name))
        XCTAssertEqual(package.media.map(\.zipEntryName), ["0", "1", "2"])

        let mediaDir = try TestApkg.temporaryDirectory()
        workDirs.append(mediaDir)
        // 같은 이름이 이미 있으면 덮어쓴다.
        try Data("old".utf8).write(to: mediaDir.appendingPathComponent("hold.mp3"))
        var progress: [Int] = []
        let saved = try package.extractMedia(to: mediaDir) { done, _ in progress.append(done) }
        XCTAssertEqual(saved, 3)
        XCTAssertEqual(progress, [1, 2, 3])
        for item in Fixture.media {
            XCTAssertEqual(try Data(contentsOf: mediaDir.appendingPathComponent(item.name)), item.content, item.name)
        }
    }

    func testLegacyMediaJSONUncompressed() throws {
        let package = try open(try TestApkg.makeLegacy())
        XCTAssertEqual(package.media.map(\.name), Fixture.media.map(\.name))
        let mediaDir = try TestApkg.temporaryDirectory()
        workDirs.append(mediaDir)
        try package.extractMedia(to: mediaDir)
        for item in Fixture.media {
            XCTAssertEqual(try Data(contentsOf: mediaDir.appendingPathComponent(item.name)), item.content)
        }
    }

    // MARK: unicase collation

    func testUnicaseCollationIsRequiredAndRegistered() throws {
        let dir = try TestApkg.temporaryDirectory()
        workDirs.append(dir)
        let url = dir.appendingPathComponent("c.sqlite")
        try TestApkg.buildSchema18(at: url, walMode: false)

        // collation 없이 열면 실패한다 (실제로 겪은 오류)
        var raw: OpaquePointer?
        XCTAssertEqual(sqlite3_open_v2(url.path, &raw, SQLITE_OPEN_READONLY, nil), SQLITE_OK)
        var statement: OpaquePointer?
        let status = sqlite3_prepare_v2(raw, "SELECT ntid, ord, name FROM fields WHERE name = 'front' ORDER BY name", -1, &statement, nil)
        let message = String(cString: sqlite3_errmsg(raw))
        sqlite3_finalize(statement)
        sqlite3_close(raw)
        XCTAssertNotEqual(status, SQLITE_OK)
        XCTAssertTrue(message.contains("unicase") || message.contains("no query solution"), message)

        // 등록하면 대소문자 무시 비교로 동작한다.
        let db = try SQLiteDatabase(readOnlyAt: url)
        var names: [String] = []
        try db.query("SELECT name FROM fields WHERE name = 'FRONT'") { names.append($0.string(0)) }
        XCTAssertEqual(names, ["Front"])
    }

    func testUnicaseCompare() {
        XCTAssertEqual(unicaseCompare("abc", "ABC"), 0)
        XCTAssertEqual(unicaseCompare("a", "B"), -1)
        XCTAssertEqual(unicaseCompare("예문", "예문"), 0)
        XCTAssertEqual(unicaseCompare("ab", "a"), 1)
    }

    func testOpensWALModeDatabaseReadOnly() throws {
        let dir = try TestApkg.temporaryDirectory()
        workDirs.append(dir)
        let url = dir.appendingPathComponent("wal.sqlite")
        try TestApkg.buildSchema18(at: url, walMode: true)
        let header = try Data(contentsOf: url).prefix(20)
        XCTAssertEqual(header[18], 2, "WAL 모드 헤더여야 한다")
        let db = try SQLiteDatabase(readOnlyAt: url)
        var count = 0
        try db.query("SELECT count(*) FROM cards") { count = $0.int(0) }
        XCTAssertEqual(count, Fixture.cards.count)
    }

    // MARK: 노트타입, 덱

    func testNotetypesFromTablesIgnoreOrphans() throws {
        for apkg in [try TestApkg.makeLatest(), try TestApkg.makeLegacy()] {
            let collection = try open(apkg).collection
            XCTAssertEqual(collection.notetypes.map(\.id), [Fixture.wordNotetypeId, Fixture.clozeNotetypeId])
            let word = try XCTUnwrap(collection.notetypes.first { $0.id == Fixture.wordNotetypeId })
            XCTAssertEqual(word, Fixture.wordNotetype)
            let cloze = try XCTUnwrap(collection.notetypes.first { $0.id == Fixture.clozeNotetypeId })
            XCTAssertEqual(cloze.kind, .cloze)
            XCTAssertEqual(cloze.fields, ["Text", "Back Extra"])
            XCTAssertEqual(cloze.templates.first?.qfmt, "{{cloze:Text}}")
        }
    }

    func testDeckNamesUseDoubleColonAndExcludeFiltered() throws {
        for apkg in [try TestApkg.makeLatest(), try TestApkg.makeLegacy()] {
            let collection = try open(apkg).collection
            XCTAssertEqual(Set(collection.decks.map(\.name)), ["Default", "부모", "부모::자식A", "부모::자식B"])
            // 빈 Default는 목록에서 빠진다.
            XCTAssertEqual(Set(collection.visibleDecks.map(\.name)), ["부모", "부모::자식A", "부모::자식B"])
        }
    }

    func testNotesCardsRevlog() throws {
        for apkg in [try TestApkg.makeLatest(), try TestApkg.makeLegacy()] {
            let collection = try open(apkg).collection
            XCTAssertEqual(collection.creationTime, Fixture.crt)
            XCTAssertEqual(collection.notes, Fixture.notes)
            XCTAssertEqual(collection.cards, Fixture.cards)
            XCTAssertEqual(collection.revlog, Fixture.revlog)
        }
    }
}

final class ZstdAndProtobufTests: XCTestCase {
    func testZstdRoundTripWithoutContentSize() throws {
        let original = Data((0..<300_000).map { UInt8($0 % 251) })
        let compressed = try Zstd.compress(original, includeContentSize: false)
        XCTAssertNil(Zstd.frameContentSize(compressed), "원본 크기가 프레임에 없어야 한다")
        XCTAssertEqual(try Zstd.decompress(compressed), original)
    }

    func testZstdRoundTripWithContentSize() throws {
        let original = Data("안녕하세요 zstd".utf8)
        let compressed = try Zstd.compress(original, includeContentSize: true)
        XCTAssertEqual(Zstd.frameContentSize(compressed), UInt64(original.count))
        XCTAssertEqual(try Zstd.decompress(compressed), original)
    }

    func testZstdTruncatedThrows() throws {
        let compressed = try Zstd.compress(Data(repeating: 7, count: 10_000), includeContentSize: false)
        XCTAssertThrowsError(try Zstd.decompress(compressed.prefix(compressed.count - 3)))
        XCTAssertThrowsError(try Zstd.decompress(Data("garbage".utf8)))
    }

    func testProtobufReader() throws {
        let inner = ProtoWriter.message { $0.field(1, string: "a.mp3"); $0.field(2, varint: 300) }
        let data = ProtoWriter.message { w in
            w.field(1, varint: 3)
            w.field(2, bytes: inner)
            w.field(2, bytes: inner)
            w.field(3, string: "css")
        }
        let message = try ProtoMessage(data)
        XCTAssertEqual(message.varint(1), 3)
        XCTAssertEqual(message.repeatedBytes(2).count, 2)
        XCTAssertEqual(try ProtoMessage(message.repeatedBytes(2)[0]).string(1), "a.mp3")
        XCTAssertEqual(try ProtoMessage(message.repeatedBytes(2)[0]).varint(2), 300)
        XCTAssertEqual(message.string(3), "css")
        XCTAssertNil(message.varint(9))
        XCTAssertThrowsError(try ProtoMessage(Data([0x0A, 0x05, 0x01])))
    }
}
