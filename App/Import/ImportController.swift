import Foundation
import SwiftData
import Observation
import os

/// 가져오기 상태를 화면에 보여주고, 끝나면 알림/덱 목록을 갱신한다.
@MainActor
@Observable
final class ImportController {
    enum Phase: Equatable {
        case idle
        case running
        case finished(ImportSummary)
        case failed(String)
    }

    var phase: Phase = .idle
    var progress: Double = 0
    var message = ""

    /// 가져오기가 끝나면 호출 (덱 목록 갱신, 알림 재예약)
    var onFinished: (() -> Void)?

    private let container: ModelContainer
    private let logger = Logger(subsystem: "com.mark.projectc.flashcards", category: "import")

    init(container: ModelContainer) {
        self.container = container
    }

    var isRunning: Bool { phase == .running }

    /// - Parameters:
    ///   - securityScoped: fileImporter로 받은 URL이면 true
    ///   - removeOriginal: "열기"/AirDrop으로 Documents/Inbox에 복사된 파일이면 끝나고 지운다.
    func importFile(at url: URL, securityScoped: Bool, removeOriginal: Bool = false) {
        guard !isRunning else { return }
        // 가져오기 도중에 앱이 꺼져도 예전 카드 목록(스냅숏)을 쓰지 않게 먼저 비운다.
        QueueCardCache.shared.invalidate()
        phase = .running
        progress = 0
        message = "파일을 준비하는 중…"

        let workDirectory = AppPaths.importWork
        let copy = workDirectory.appendingPathComponent("\(UUID().uuidString).apkg")

        do {
            let accessing = securityScoped && url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            guard url.pathExtension.lowercased() == "apkg" else {
                throw ImportFailure.notApkg(url.lastPathComponent)
            }
            try FileManager.default.copyItem(at: url, to: copy)
        } catch {
            fail(error)
            return
        }
        if removeOriginal {
            try? FileManager.default.removeItem(at: url)
        }

        let container = container
        let settings = AppSettings.current
        let mediaDirectory = AppPaths.media
        let logger = logger
        let fileName = url.lastPathComponent

        let reportProgress: @Sendable (ImportProgress) -> Void = { [weak self] update in
            let target = self
            Task { @MainActor in target?.applyProgress(update) }
        }

        Task.detached(priority: .userInitiated) { [weak self] in
            let target = self
            let actor = ImportActor(modelContainer: container)
            do {
                let summary = try await actor.run(
                    apkg: copy,
                    workDirectory: workDirectory,
                    mediaDirectory: mediaDirectory,
                    desiredRetention: settings.desiredRetention,
                    maximumInterval: settings.maximumInterval,
                    progress: reportProgress
                )
                try? FileManager.default.removeItem(at: copy)
                logger.notice("IMPORT_DONE file=\(fileName, privacy: .public) seconds=\(summary.duration, format: .fixed(precision: 2)) decks=\(summary.deckCount) notes=\(summary.noteCount) inserted=\(summary.insertedCards) kept=\(summary.keptCards) media=\(summary.mediaCount)")
                print(String(format: "IMPORT_DONE %@ %.2fs decks=%d notes=%d inserted=%d kept=%d media=%d",
                             fileName, summary.duration, summary.deckCount, summary.noteCount,
                             summary.insertedCards, summary.keptCards, summary.mediaCount))
                await target?.finish(summary)
            } catch {
                try? FileManager.default.removeItem(at: copy)
                await target?.fail(error)
            }
        }
    }

    private func applyProgress(_ update: ImportProgress) {
        guard phase == .running else { return }
        progress = update.fraction
        message = update.message
    }

    private func finish(_ summary: ImportSummary) {
        // 가져오기는 다른 컨텍스트에서 카드를 바꿨으므로 메모리의 카드 목록을 비운다.
        QueueCardCache.shared.invalidate()
        phase = .finished(summary)
        progress = 1
        onFinished?()
    }

    func dismissResult() {
        if !isRunning { phase = .idle }
    }

    private func fail(_ error: Error) {
        // 나눠서 저장하다 실패했으면 일부 카드가 이미 바뀌었을 수 있다.
        QueueCardCache.shared.invalidate()
        let text = Self.koreanDescription(of: error)
        logger.error("IMPORT_FAILED \(text, privacy: .public)")
        print("IMPORT_FAILED \(text)")
        phase = .failed(text)
    }

    static func koreanDescription(of error: Error) -> String {
        if let failure = error as? ImportFailure { return failure.errorDescription ?? "가져오기 실패" }
        if let apkg = error as? LocalizedError, let text = apkg.errorDescription, text.contains(where: { ("가"..."힣").contains($0) }) {
            return text
        }
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain {
            switch nsError.code {
            case NSFileReadNoPermissionError: return "파일을 읽을 권한이 없습니다. 다시 선택해 주세요."
            case NSFileReadNoSuchFileError: return "파일을 찾을 수 없습니다."
            case NSFileWriteOutOfSpaceError: return "저장 공간이 부족합니다."
            default: break
            }
        }
        return "가져오기에 실패했습니다: \(error.localizedDescription)"
    }
}

enum ImportFailure: Error, LocalizedError {
    case notApkg(String)

    var errorDescription: String? {
        switch self {
        case .notApkg(let name): return "'\(name)'은(는) .apkg 파일이 아닙니다. Anki에서 내보낸 덱 파일(.apkg)을 선택하세요."
        }
    }
}
