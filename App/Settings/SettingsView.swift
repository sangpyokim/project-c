import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppEvents.self) private var events

    @AppStorage(SettingsKey.defaultNewPerDay) private var defaultNewPerDay = 20
    @AppStorage(SettingsKey.defaultReviewsPerDay) private var defaultReviewsPerDay = 200
    @AppStorage(SettingsKey.desiredRetention) private var desiredRetention = 0.9
    @AppStorage(SettingsKey.maximumInterval) private var maximumInterval = 36500.0
    @AppStorage(SettingsKey.notificationMinutes) private var notificationMinutes = 9 * 60
    @AppStorage(SettingsKey.autoplaySound) private var autoplaySound = true
    @AppStorage(SettingsKey.playInSilentMode) private var playInSilentMode = true
    @AppStorage(SettingsKey.showNoteExtras) private var showNoteExtras = true
    @AppStorage(SettingsKey.speechVoice) private var speechVoiceID = ""

    @State private var cardCount = 0
    @State private var deckCount = 0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NumberRow(title: "하루 새 카드 수", value: $defaultNewPerDay, range: 0...9999, step: 5)
                        .accessibilityIdentifier("settingsNewPerDay")
                    NumberRow(title: "하루 복습 수", value: $defaultReviewsPerDay, range: 0...99999, step: 10)
                } header: {
                    Text("기본 하루 한도")
                } footer: {
                    Text("덱 옵션에서 따로 정하지 않은 덱에 적용됩니다. 덱 목록에서 덱을 길게 누르거나 왼쪽으로 밀면 덱 옵션을 바꿀 수 있습니다.")
                }

                Section {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("목표 기억률")
                            Spacer()
                            Text("\(Int((desiredRetention * 100).rounded()))%")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $desiredRetention, in: 0.70...0.97, step: 0.01)
                            .accessibilityLabel("목표 기억률")
                    }
                    MaximumIntervalRow(days: $maximumInterval)
                } header: {
                    Text("FSRS 스케줄러")
                } footer: {
                    Text("FSRS-6 기본 파라미터를 씁니다. 학습 단계 1분·10분, 재학습 10분. 바꾼 값은 다음 답부터 적용되고, 이미 잡힌 일정은 바뀌지 않습니다.")
                }

                Section {
                    DatePicker("알림 시각", selection: notificationTime, displayedComponents: .hourAndMinute)
                } header: {
                    Text("알림")
                } footer: {
                    Text("매일 이 시각에 그날 볼 복습·새 카드 수를 알려 줍니다. 볼 카드가 없는 날은 알리지 않습니다.")
                }

                Section("소리") {
                    Toggle("소리 자동 재생", isOn: $autoplaySound)
                    Toggle("무음 모드에서도 소리 재생", isOn: $playInSilentMode)
                    NavigationLink {
                        SpeechVoiceListView()
                    } label: {
                        LabeledContent("예문 읽기 음성", value: speechVoiceName)
                    }
                }

                Section {
                    Toggle("예문·동의어 보기", isOn: $showNoteExtras)
                } header: {
                    Text("카드")
                } footer: {
                    Text("정답 아래에 토익 예문과 해석, 동의어를 보여 줍니다. 예문 옆 스피커를 누르면 읽어 줍니다. 다음에 여는 공부 화면부터 적용됩니다.")
                }

                Section("정보") {
                    LabeledContent("하루 시작", value: "새벽 4시")
                    LabeledContent("덱", value: "\(deckCount)개")
                    LabeledContent("카드", value: "\(cardCount)장")
                    LabeledContent("버전", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-")
                }
            }
            .navigationTitle("설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") { dismiss() }
                }
            }
            .onAppear {
                cardCount = (try? context.fetchCount(FetchDescriptor<StudyCard>())) ?? 0
                deckCount = (try? context.fetchCount(FetchDescriptor<StudyDeck>())) ?? 0
            }
            .onDisappear {
                // 한도/알림 시각이 바뀌었을 수 있으므로 덱 숫자와 알림을 다시 계산한다.
                events.dataChanged()
                Task { await NotificationScheduler.shared.reschedule(context: context) }
            }
        }
    }

    private var speechVoiceName: String {
        guard !speechVoiceID.isEmpty else { return "자동" }
        return SpeechVoices.chosenVoice()?.name ?? "자동"
    }

    private var notificationTime: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: notificationMinutes / 60, minute: notificationMinutes % 60, second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let components = Calendar.current.dateComponents([.hour, .minute], from: date)
                notificationMinutes = (components.hour ?? 9) * 60 + (components.minute ?? 0)
            }
        )
    }
}

/// 숫자 입력 + 스테퍼
struct NumberRow: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let step: Int

    var body: some View {
        Stepper(value: $value, in: range, step: step) {
            HStack {
                Text(title)
                Spacer()
                TextField(title, value: clamped, format: .number)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(maxWidth: 80)
            }
        }
    }

    private var clamped: Binding<Int> {
        Binding(
            get: { value },
            set: { value = min(max($0, range.lowerBound), range.upperBound) }
        )
    }
}

private struct MaximumIntervalRow: View {
    @Binding var days: Double

    var body: some View {
        NumberRow(
            title: "최대 간격(일)",
            value: Binding(get: { Int(days) }, set: { days = Double($0) }),
            range: 1...36500,
            step: 365
        )
    }
}
