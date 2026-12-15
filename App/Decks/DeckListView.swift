import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import AnkiKit

extension UTType {
    /// Info.plist의 UTImportedTypeDeclarations와 같은 식별자
    static let apkg = UTType(importedAs: "net.ankiweb.apkg", conformingTo: .data)
}

struct DeckListView: View {
    @Environment(\.modelContext) private var context
    @Environment(ImportController.self) private var importer
    @Environment(AppEvents.self) private var events

    @State private var model = DeckListModel()
    @State private var path: [Int64] = []
    @State private var reloadScheduled = false
    @State private var showingImporter = false
    @State private var showingSettings = false
    @State private var optionsDeck: DeckRow?

    var body: some View {
        NavigationStack(path: $path) {
            content
                .navigationTitle("덱")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { showingSettings = true } label: { Image(systemName: "gearshape") }
                            .accessibilityLabel("설정")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showingImporter = true } label: { Image(systemName: "square.and.arrow.down") }
                            .accessibilityLabel("가져오기")
                            .disabled(importer.isRunning)
                    }
                }
                .navigationDestination(for: Int64.self) { deckId in
                    ReviewView(deckId: deckId)
                }
        }
        .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.apkg, .data]) { result in
            switch result {
            case .success(let url):
                importer.importFile(at: url, securityScoped: true)
            case .failure(let error):
                importer.phase = .failed("파일을 열 수 없습니다: \(error.localizedDescription)")
            }
        }
        .sheet(isPresented: $showingSettings, onDismiss: reload) {
            SettingsView()
        }
        .sheet(item: $optionsDeck, onDismiss: reload) { row in
            DeckOptionsSheet(deckId: row.id)
        }
        .overlay { importOverlay }
        .alert(item: resultAlertBinding) { alert in
            Alert(title: Text(alert.title), message: Text(alert.message), dismissButton: .default(Text("확인")) {
                importer.dismissResult()
            })
        }
        .onAppear(perform: reload)
        .task {
            // 첫 화면이 그려진 뒤 공부 화면용 웹뷰를 미리 띄워 둔다(공부 화면을 누르면 바로 카드가 뜨게).
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            CardWebHost.shared.prewarm()
        }
        // 공부 화면이 위에 있으면 덱 목록은 안 보이므로 돌아올 때(path가 비었을 때) 한 번만 다시 계산한다.
        // 돌아올 때는 path 변경과 공부 끝 신호가 같이 오므로 한 번으로 합친다.
        .onChange(of: events.dataVersion) {
            if path.isEmpty {
                scheduleReload()
            } else {
                Task { await NotificationScheduler.shared.refreshInvalidatedBadge(context: context) }
            }
        }
        .onChange(of: path) { if path.isEmpty { scheduleReload() } }
        .onChange(of: events.openSettingsRequest) {
            if events.openSettingsRequest {
                showingSettings = true
                events.openSettingsRequest = false
            }
        }
        .onChange(of: events.openDeckOptionsRequest) {
            if let deckId = events.openDeckOptionsRequest {
                optionsDeck = model.rows.first { $0.id == deckId }
                    ?? DeckRow(id: deckId, name: "", fullName: "", depth: 0, hasChildren: false, isExpanded: false, counts: DeckCounts())
                events.openDeckOptionsRequest = nil
            }
        }
        .onChange(of: events.openDeckRequest) {
            if let deckId = events.openDeckRequest {
                path = [deckId]
                events.openDeckRequest = nil
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.rows.isEmpty {
            ContentUnavailableView {
                Label("덱이 없습니다", systemImage: "rectangle.stack")
            } description: {
                Text("Anki에서 내보낸 .apkg 파일을 가져오세요.\nMac에서 AirDrop으로 보내도 됩니다.")
            } actions: {
                Button("apkg 가져오기") { showingImporter = true }
                    .buttonStyle(.borderedProminent)
                    .disabled(importer.isRunning)
            }
        } else {
            List {
                if let summary = model.summary {
                    Section {
                        TodaySummaryView(
                            summary: summary,
                            deckNames: model.deckNames,
                            deckCounts: model.deckCounts,
                            todayStats: model.todayStats,
                            progress: model.overallProgress,
                            onStart: { deckId in path.append(deckId) }
                        )
                        .listRowSeparator(.hidden)
                    }
                }
                Section {
                    ForEach(model.rows) { row in
                        deckRow(row)
                    }
                } header: {
                    HStack(spacing: 0) {
                        Text("덱")
                        Spacer()
                        Text("새").foregroundStyle(DeckCountColors.new).frame(width: 40, alignment: .trailing)
                        Text("학습").foregroundStyle(DeckCountColors.learning).frame(width: 40, alignment: .trailing)
                        Text("복습").foregroundStyle(DeckCountColors.review).frame(width: 40, alignment: .trailing)
                    }
                    .font(.caption)
                }
            }
            .listStyle(.plain)
            .refreshable { reload() }
            // 대기 시간이 끝나거나 새벽 4시가 되면 요약과 숫자를 다시 계산한다.
            .task(id: model.summary?.refreshAt) {
                guard let refreshAt = model.summary?.refreshAt else { return }
                let delay = refreshAt.timeIntervalSinceNow
                if delay > 0 { try? await Task.sleep(for: .seconds(delay + 1)) }
                guard !Task.isCancelled else { return }
                reload()
            }
        }
    }

    private func deckRow(_ row: DeckRow) -> some View {
        HStack(spacing: 8) {
            if row.hasChildren {
                Button {
                    model.toggleExpanded(row.id, context: context)
                } label: {
                    Image(systemName: "chevron.right")
                        .rotationEffect(.degrees(row.isExpanded ? 90 : 0))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(row.isExpanded ? "접기" : "펼치기")
            } else {
                Color.clear.frame(width: 24, height: 32)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(row.name)
                    .lineLimit(1)
                Text(StudyProgressText.deck(row.progress))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("총 \(row.progress.total)장 중 \(row.progress.studied)장 공부")
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            DeckCountsView(counts: row.counts)
        }
        .padding(.leading, CGFloat(row.depth) * 18)
        .contentShape(Rectangle())
        .onTapGesture { path.append(row.id) }
        .contextMenu {
            Button { path.append(row.id) } label: { Label("공부하기", systemImage: "play") }
            Button { optionsDeck = row } label: { Label("덱 옵션", systemImage: "slider.horizontal.3") }
        }
        .swipeActions(edge: .trailing) {
            Button { optionsDeck = row } label: { Label("옵션", systemImage: "slider.horizontal.3") }
                .tint(.indigo)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private var importOverlay: some View {
        if importer.isRunning {
            ZStack {
                Color.black.opacity(0.25).ignoresSafeArea()
                VStack(spacing: 12) {
                    Text("가져오는 중").font(.headline)
                    ProgressView(value: importer.progress)
                        .frame(width: 220)
                    Text(importer.message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Text("\(Int(importer.progress * 100))%")
                        .font(.footnote.monospacedDigit())
                }
                .padding(24)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
    }

    private struct ResultAlert: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    private var resultAlertBinding: Binding<ResultAlert?> {
        Binding(
            get: {
                switch importer.phase {
                case .finished(let summary):
                    var lines = [
                        "덱 \(summary.deckCount)개 · 노트 \(summary.noteCount)개",
                        "새로 추가한 카드 \(summary.insertedCards)장",
                    ]
                    if summary.keptCards > 0 { lines.append("학습 상태를 유지한 카드 \(summary.keptCards)장") }
                    lines.append("미디어 \(summary.mediaCount)개")
                    if summary.importedReviews > 0 { lines.append("학습 기록 \(summary.importedReviews)개") }
                    lines.append(String(format: "걸린 시간 %.1f초", summary.duration))
                    return ResultAlert(title: "가져오기 완료", message: lines.joined(separator: "\n"))
                case .failed(let message):
                    return ResultAlert(title: "가져오기 실패", message: message)
                default:
                    return nil
                }
            },
            set: { if $0 == nil { importer.dismissResult() } }
        )
    }

    private func reload() {
        Perf.launchMilestone("deckList.onAppear")
        model.reload(context: context)
        // 덱 목록을 계산하면서 구한 값으로 배지를 맞춘다(바뀌었을 때만 시스템에 알린다).
        let count = model.dueNowCount
        Task { await NotificationScheduler.shared.setBadge(count) }
    }

    /// 같은 순간에 여러 번 요청돼도 한 번만 다시 계산한다.
    private func scheduleReload() {
        guard !reloadScheduled else { return }
        reloadScheduled = true
        Task { @MainActor in
            reloadScheduled = false
            reload()
        }
    }
}

enum DeckCountColors {
    static let new = Color(red: 0.17, green: 0.45, blue: 0.95)
    static let learning = Color(red: 0.86, green: 0.18, blue: 0.18)
    static let review = Color(red: 0.13, green: 0.6, blue: 0.27)
}

/// Anki처럼 파랑(새 카드)/빨강(학습)/초록(복습) 숫자. 0이면 흐리게.
struct DeckCountsView: View {
    let counts: DeckCounts

    var body: some View {
        HStack(spacing: 0) {
            number(counts.newCount, DeckCountColors.new)
            number(counts.learningCount, DeckCountColors.learning)
            number(counts.reviewCount, DeckCountColors.review)
        }
        .font(.callout.monospacedDigit())
        .accessibilityLabel("새 카드 \(counts.newCount), 학습 \(counts.learningCount), 복습 \(counts.reviewCount)")
    }

    private func number(_ value: Int, _ color: Color) -> some View {
        // 칸 너비를 지키려고 1,000 이상은 "999+"로 줄인다.
        Text(value > 999 ? "999+" : "\(value)")
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(value > 0 ? color : Color.secondary.opacity(0.5))
            .frame(width: 40, alignment: .trailing)
    }
}
