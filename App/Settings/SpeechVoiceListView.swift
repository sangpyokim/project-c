import SwiftUI
import AVFoundation

/// 예문 읽기 음성 고르기. 누르면 그 음성으로 고르고 예문을 읽어 준다.
struct SpeechVoiceListView: View {
    @AppStorage(SettingsKey.speechVoice) private var chosenID = ""
    @Environment(\.scenePhase) private var scenePhase
    @State private var voices: [AVSpeechSynthesisVoice] = []
    @State private var synthesizer = AVSpeechSynthesizer()

    private static let sample = "The quarterly report must be submitted to the manager by Friday afternoon."

    var body: some View {
        List {
            Section {
                Button {
                    chosenID = ""
                    preview(SpeechVoices.englishVoices().first)
                } label: {
                    row(title: "자동", subtitle: "설치된 음성 중 가장 좋은 것", selected: chosenID.isEmpty)
                }
            }

            Section {
                ForEach(voices, id: \.identifier) { voice in
                    Button {
                        chosenID = voice.identifier
                        preview(voice)
                    } label: {
                        row(
                            title: voice.name,
                            subtitle: "\(SpeechVoices.regionLabel(voice)) · \(SpeechVoices.qualityLabel(voice))",
                            selected: chosenID == voice.identifier
                        )
                    }
                }
            } header: {
                Text("설치된 영어 음성")
            } footer: {
                Text("누르면 그 음성으로 바꾸고 예문을 읽어 줍니다.\n\n더 좋은 음성은 iPhone 설정 › 손쉬운 사용 › 읽기 및 말하기 › 음성 › 영어에서 받을 수 있습니다. 이름 옆에 '고품질'이나 '최고 품질'이 붙은 음성이 가장 자연스럽습니다. Siri 음성은 다른 앱에서 쓸 수 없어 목록에 나오지 않습니다.")
            }
        }
        .navigationTitle("예문 읽기 음성")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .onChange(of: scenePhase) { _, phase in
            // 설정 앱에서 음성을 받고 돌아오면 목록을 새로 읽는다.
            if phase == .active { reload() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVSpeechSynthesizer.availableVoicesDidChangeNotification)) { _ in
            reload()
        }
        .onDisappear {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    private func row(title: String, subtitle: String, selected: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(.primary)
                Text(subtitle).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            if selected {
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .foregroundStyle(.tint)
            }
        }
        .contentShape(Rectangle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func reload() {
        voices = SpeechVoices.englishVoices()
    }

    private func preview(_ voice: AVSpeechSynthesisVoice?) {
        synthesizer.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.duckOthers])
        let utterance = AVSpeechUtterance(string: Self.sample)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.92
        synthesizer.speak(utterance)
    }
}

#Preview {
    NavigationStack { SpeechVoiceListView() }
}
