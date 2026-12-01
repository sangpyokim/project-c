import Foundation
import libzstd

/// zstd 압축 해제(스트리밍)와 테스트용 압축.
/// 프레임 헤더에 원본 크기가 없을 수 있으므로 항상 `ZSTD_decompressStream`을 쓴다.
public enum Zstd {
    public enum Failure: Error, LocalizedError, Equatable {
        case decompression(String)
        case compression(String)
        case truncated

        public var errorDescription: String? {
            switch self {
            case .decompression(let message): return "zstd 압축 해제 실패: \(message)"
            case .compression(let message): return "zstd 압축 실패: \(message)"
            case .truncated: return "zstd 데이터가 중간에 끊겨 있습니다."
            }
        }
    }

    /// 압축된 데이터를 풀어 한 번에 돌려준다.
    public static func decompress(_ input: Data) throws -> Data {
        var output = Data()
        try decompress(input) { output.append($0) }
        return output
    }

    /// 압축된 데이터를 풀면서 조각 단위로 `sink`에 넘긴다.
    public static func decompress(_ input: Data, sink: (Data) throws -> Void) throws {
        guard let stream = ZSTD_createDStream() else {
            throw Failure.decompression("스트림을 만들 수 없습니다")
        }
        defer { ZSTD_freeDStream(stream) }

        let initResult = ZSTD_initDStream(stream)
        if ZSTD_isError(initResult) != 0 {
            throw Failure.decompression(errorName(initResult))
        }

        let capacity = ZSTD_DStreamOutSize()
        let outPointer = UnsafeMutableRawPointer.allocate(byteCount: capacity, alignment: 1)
        defer { outPointer.deallocate() }

        var lastResult: Int = 0
        try input.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            var inBuffer = ZSTD_inBuffer(src: raw.baseAddress, size: raw.count, pos: 0)
            while true {
                var outBuffer = ZSTD_outBuffer(dst: outPointer, size: capacity, pos: 0)
                let result = ZSTD_decompressStream(stream, &outBuffer, &inBuffer)
                if ZSTD_isError(result) != 0 {
                    throw Failure.decompression(errorName(result))
                }
                if outBuffer.pos > 0 {
                    try sink(Data(bytes: outPointer, count: outBuffer.pos))
                }
                lastResult = result
                let inputDone = inBuffer.pos == inBuffer.size
                let outputHadRoom = outBuffer.pos < outBuffer.size
                if inputDone && outputHadRoom { break }
            }
        }
        // 0이 아니면 프레임이 끝나지 않았다는 뜻이다.
        if lastResult != 0 { throw Failure.truncated }
    }

    /// 파일을 풀어 다른 파일로 쓴다. 대상이 있으면 덮어쓴다.
    /// 같은 폴더의 임시 파일에 다 푼 뒤에 대상과 바꾸므로, 실패해도 기존 대상 파일은 그대로다.
    public static func decompressFile(at source: URL, to destination: URL) throws {
        let input = try Data(contentsOf: source, options: .alwaysMapped)
        let fileManager = FileManager.default
        let partial = destination.deletingLastPathComponent()
            .appendingPathComponent(".\(destination.lastPathComponent).\(UUID().uuidString).partial")
        guard fileManager.createFile(atPath: partial.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: partial.path])
        }
        do {
            let handle = try FileHandle(forWritingTo: partial)
            defer { try? handle.close() }
            try decompress(input) { chunk in try handle.write(contentsOf: chunk) }
        } catch {
            try? fileManager.removeItem(at: partial)
            throw error
        }
        try FileReplacement.move(partial, over: destination)
    }

    /// 테스트용 압축. `includeContentSize`가 false면 프레임 헤더에 원본 크기를 적지 않는다.
    public static func compress(_ input: Data, level: Int32 = 3, includeContentSize: Bool = true) throws -> Data {
        guard let context = ZSTD_createCCtx() else {
            throw Failure.compression("컨텍스트를 만들 수 없습니다")
        }
        defer { ZSTD_freeCCtx(context) }
        _ = ZSTD_CCtx_setParameter(context, ZSTD_c_compressionLevel, level)
        _ = ZSTD_CCtx_setParameter(context, ZSTD_c_contentSizeFlag, includeContentSize ? 1 : 0)

        let bound = ZSTD_compressBound(input.count)
        var output = Data(count: bound)
        let written: Int = output.withUnsafeMutableBytes { out in
            input.withUnsafeBytes { src in
                ZSTD_compress2(context, out.baseAddress, bound, src.baseAddress, src.count)
            }
        }
        if ZSTD_isError(written) != 0 {
            throw Failure.compression(errorName(written))
        }
        return output.prefix(written)
    }

    /// 프레임 헤더에 적힌 원본 크기. 적혀 있지 않으면 nil.
    public static func frameContentSize(_ input: Data) -> UInt64? {
        let size = input.withUnsafeBytes { raw in
            ZSTD_getFrameContentSize(raw.baseAddress, raw.count)
        }
        // ZSTD_CONTENTSIZE_UNKNOWN (-1), ZSTD_CONTENTSIZE_ERROR (-2)
        if size == UInt64.max || size == UInt64.max - 1 { return nil }
        return size
    }

    private static func errorName(_ code: Int) -> String {
        guard let name = ZSTD_getErrorName(code) else { return "알 수 없는 오류" }
        return String(cString: name)
    }
}

enum FileReplacement {
    /// `source`를 `destination` 자리로 옮긴다. 대상이 있으면 원자적으로 바꾼다.
    static func move(_ source: URL, over destination: URL) throws {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: destination.path) {
            _ = try fileManager.replaceItemAt(destination, withItemAt: source)
        } else {
            try fileManager.moveItem(at: source, to: destination)
        }
    }
}
