import SwiftUI
import AnkiKit

/// 덱 목록 상단 "오늘 공부" 요약.
struct TodaySummaryView: View {
    let summary: StudySummary
    let deckNames: [Int64: String]
    let deckCounts: [Int64: DeckCounts]
    let todayStats: TodayStudyStats
    let progress: StudyProgress
    var onStart: (Int64) -> Void

    @State private var choosingDeck = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("오늘 공부")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            switch summary.status {
            case .available:
                Text(StudySummaryText.counts(summary.current))
                    .font(.title3.weight(.semibold))
                    .accessibilityIdentifier("summaryCounts")
                Button {
                    start()
                } label: {
                    Label("오늘 공부 시작", systemImage: "play.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("startToday")
            case .waiting:
                if let next = summary.nextLearning {
                    NextLearningLabel(next: next)
                }
                Text("지금 볼 카드는 없습니다. 이 시각이 되면 목록이 새로 고쳐집니다.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            case .done:
                DoneLabel(summary: summary)
            case .noDecks:
                Text("가져온 덱이 없습니다. .apkg 파일을 가져오세요.")
                    .foregroundStyle(.secondary)
            }

            if summary.status != .noDecks {
                Divider()
                StudyProgressSection(stats: todayStats, progress: progress)
            }
        }
        .padding(.vertical, 6)
        .confirmationDialog("어느 덱을 공부할까요?", isPresented: $choosingDeck, titleVisibility: .visible) {
            ForEach(summary.availableDeckIds, id: \.self) { deckId in
                Button(choiceTitle(deckId)) { onStart(deckId) }
            }
        }
    }

    /// 가능한 최상위 덱이 하나면 바로 열고, 여러 개면 고르게 한다.
    private func start() {
        if summary.availableDeckIds.count == 1, let only = summary.availableDeckIds.first {
            onStart(only)
        } else if summary.availableDeckIds.count > 1 {
            choosingDeck = true
        }
    }

    private func choiceTitle(_ deckId: Int64) -> String {
        let name = deckNames[deckId] ?? "덱"
        let counts = deckCounts[deckId].map(StudySummaryText.counts) ?? ""
        return counts.isEmpty ? name : "\(name) — \(counts)"
    }
}

/// "오후 8시 40분에 2장 다시 보기"
struct NextLearningLabel: View {
    let next: StudySummary.NextLearning

    var body: some View {
        Label {
            Text(StudySummaryText.nextLearning(next, calendar: .current))
                .font(.title3.weight(.semibold))
        } icon: {
            Image(systemName: "clock")
                .foregroundStyle(DeckCountColors.learning)
        }
        .accessibilityIdentifier("summaryNextLearning")
    }
}

/// "오늘 공부 완료" + "내일 복습 12장 예정"
struct DoneLabel: View {
    let summary: StudySummary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label {
                Text("오늘 공부 완료").font(.title3.weight(.semibold))
            } icon: {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(DeckCountColors.review)
            }
            .accessibilityIdentifier("summaryDone")
            if let tomorrow = StudySummaryText.tomorrow(summary) {
                Text(tomorrow)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("summaryTomorrow")
            }
        }
    }
}

/// 오늘 공부량과 전체 진도
struct StudyProgressSection: View {
    let stats: TodayStudyStats
    let progress: StudyProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(StudyProgressText.today(stats))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(StudyProgressText.todayBreakdown(stats))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("todayStudied")

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text("전체 진도")
                        .font(.subheadline)
                    Spacer()
                    Text(StudyProgressText.overall(progress))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                ProgressView(value: progress.fraction)
                    .tint(DeckCountColors.review)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("overallProgress")
        }
    }
}
