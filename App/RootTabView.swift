import SwiftUI
import ToeicKit

/// 아래 탭: 단어(플래시카드)와 토익(Part 5·6·7)
struct RootTabView: View {
    enum Tab: String {
        case cards
        /// 예전에는 Part 5만 있던 탭이라 저장된 값은 그대로 "part5"다.
        case toeic = "part5"
    }

    /// 마지막으로 보던 탭으로 다시 연다.
    @SceneStorage("selectedTab") private var tab: Tab = .cards

    var body: some View {
        TabView(selection: $tab) {
            DeckListView()
                .tabItem { Label("단어", systemImage: "rectangle.stack") }
                .tag(Tab.cards)
            // 토익 탭은 처음 누를 때 문제집과 기록을 읽는다(앱을 켤 때는 아무것도 하지 않는다).
            ToeicTabView()
                .tabItem { Label("토익", systemImage: "checklist") }
                .tag(Tab.toeic)
        }
        #if DEBUG
        .onAppear {
            // -openTab part5|part6|part7 : 토익 탭의 그 파트로 시작한다.
            if let value = UserDefaults.standard.string(forKey: "openTab"), ToeicPart(rawValue: value) != nil {
                tab = .toeic
            }
        }
        #endif
    }
}

/// 토익 탭 안에서 고르는 파트
enum ToeicPart: String, CaseIterable, Hashable {
    case part5, part6, part7

    var title: String {
        switch self {
        case .part5: "Part 5"
        case .part6: "Part 6"
        case .part7: "Part 7"
        }
    }
}

/// 토익 탭: 위쪽 선택 막대로 Part 5·6·7을 오간다. 파트마다 첫 화면이 따로 있다.
struct ToeicTabView: View {
    /// 마지막으로 보던 파트로 다시 연다.
    @SceneStorage("toeicPart") private var part: ToeicPart = .part5

    var body: some View {
        Group {
            switch part {
            case .part5: Part5HomeView(selection: $part)
            case .part6: ReadingHomeView(part: .part6, selection: $part)
            case .part7: ReadingHomeView(part: .part7, selection: $part)
            }
        }
        #if DEBUG
        .onAppear {
            if let value = UserDefaults.standard.string(forKey: "openTab"), let requested = ToeicPart(rawValue: value) {
                part = requested
            }
        }
        #endif
    }
}

/// 파트 첫 화면의 제목 자리에 넣는 선택 막대
struct ToeicPartPicker: View {
    @Binding var selection: ToeicPart

    var body: some View {
        Picker("파트", selection: $selection) {
            ForEach(ToeicPart.allCases, id: \.self) { part in
                Text(part.title).tag(part)
            }
        }
        .pickerStyle(.segmented)
        .frame(minWidth: 240)
    }
}
