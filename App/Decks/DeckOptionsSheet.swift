import SwiftUI
import SwiftData
import AnkiKit

/// 덱별 하루 새 카드 수 / 하루 복습 수. "기본값 사용"을 고르면 설정의 기본값을 따른다.
struct DeckOptionsSheet: View {
    let deckId: Int64

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppEvents.self) private var events
    @AppStorage(SettingsKey.defaultNewPerDay) private var defaultNewPerDay = 20
    @AppStorage(SettingsKey.defaultReviewsPerDay) private var defaultReviewsPerDay = 200

    @State private var deck: StudyDeck?
    @State private var useDefaultNew = true
    @State private var newPerDay = 20
    @State private var useDefaultReviews = true
    @State private var reviewsPerDay = 200
    @State private var doneNew = 0
    @State private var doneReviews = 0
    @State private var counts = DeckCounts()

    var body: some View {
        NavigationStack {
            Form {
                if let deck {
                    Section {
                        Toggle("기본값 사용 (\(defaultNewPerDay)장)", isOn: $useDefaultNew)
                            .accessibilityIdentifier("useDefaultNew")
                        if !useDefaultNew {
                            NumberRow(title: "하루 새 카드 수", value: $newPerDay, range: 0...9999, step: 5)
                        }
                    } header: {
                        Text("하루 새 카드 수")
                    }

                    Section {
                        Toggle("기본값 사용 (\(defaultReviewsPerDay)장)", isOn: $useDefaultReviews)
                        if !useDefaultReviews {
                            NumberRow(title: "하루 복습 수", value: $reviewsPerDay, range: 0...99999, step: 10)
                        }
                    } header: {
                        Text("하루 복습 수")
                    } footer: {
                        Text("하위 덱의 카드는 이 덱과 그 사이 모든 덱의 한도가 남아 있을 때만 나옵니다. 이 덱을 공부하면 하루 전체가 이 덱의 한도를 넘지 않습니다.")
                    }

                    Section("오늘") {
                        LabeledContent("공부한 새 카드", value: "\(doneNew)장")
                        LabeledContent("공부한 복습 카드", value: "\(doneReviews)장")
                        LabeledContent("지금 볼 수 있는 카드") {
                            DeckCountsView(counts: counts)
                        }
                    }

                    Section {
                        LabeledContent("덱 경로", value: deck.name)
                    }
                } else {
                    Text("덱을 찾을 수 없습니다.")
                }
            }
            .navigationTitle(deck?.shortName ?? "덱 옵션")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") { save() }
                        .disabled(deck == nil)
                        .accessibilityIdentifier("saveDeckOptions")
                }
            }
            .onAppear(perform: load)
        }
        .presentationDetents([.medium, .large])
    }

    private func load() {
        let id = deckId
        guard let found = try? context.fetch(FetchDescriptor<StudyDeck>(predicate: #Predicate { $0.id == id })).first else { return }
        deck = found
        useDefaultNew = found.newCardsPerDay == nil
        newPerDay = found.newCardsPerDay ?? defaultNewPerDay
        useDefaultReviews = found.reviewsPerDay == nil
        reviewsPerDay = found.reviewsPerDay ?? defaultReviewsPerDay

        if let snapshot = try? StudySnapshot.load(context: context) {
            let subtree = snapshot.hierarchy.subtree(of: id)
            doneNew = snapshot.doneToday.filter { subtree.contains($0.deckId) && $0.stateBefore == .new }.count
            doneReviews = snapshot.doneToday.filter { subtree.contains($0.deckId) && $0.stateBefore == .review }.count
            counts = snapshot.queue(for: id).counts
        }
    }

    private func save() {
        guard let deck else { return }
        deck.newCardsPerDay = useDefaultNew ? nil : newPerDay
        deck.reviewsPerDay = useDefaultReviews ? nil : reviewsPerDay
        try? context.save()
        events.dataChanged()
        Task { await NotificationScheduler.shared.reschedule(context: context) }
        dismiss()
    }
}
