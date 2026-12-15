import SwiftUI

/// 아래 탭: 단어(플래시카드)와 Part 5
struct RootTabView: View {
    enum Tab: String {
        case cards, part5
    }

    /// 마지막으로 보던 탭으로 다시 연다.
    @SceneStorage("selectedTab") private var tab: Tab = .cards

    var body: some View {
        TabView(selection: $tab) {
            DeckListView()
                .tabItem { Label("단어", systemImage: "rectangle.stack") }
                .tag(Tab.cards)
            // Part 5 탭은 처음 누를 때 문제집과 기록을 읽는다(앱을 켤 때는 아무것도 하지 않는다).
            Part5HomeView()
                .tabItem { Label("Part 5", systemImage: "checklist") }
                .tag(Tab.part5)
        }
        #if DEBUG
        .onAppear {
            if let value = UserDefaults.standard.string(forKey: "openTab"), let requested = Tab(rawValue: value) {
                tab = requested
            }
        }
        #endif
    }
}
