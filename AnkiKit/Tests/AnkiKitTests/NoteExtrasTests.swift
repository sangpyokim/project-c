import XCTest
@testable import AnkiKit

final class NoteExtrasTests: XCTestCase {
    let hold = NoteExtra(
        id: 1767185727823,
        word: "hold",
        examples: [.init(en: "A woman is **holding** a cup near the window.", ko: "한 여자가 창가에서 컵을 들고 있다.")],
        synonyms: [.init(en: "grip", ko: "꽉 잡다"), .init(en: "carry", ko: "들고 있다")]
    )

    func test_JSON_배열을_노트_ID별로_읽는다() throws {
        let json = """
        [{"id": 1767185727823, "word": "hold", "examples": [{"en": "A woman is **holding** a cup.", "ko": "한 여자가 컵을 들고 있다."}], "synonyms": []},
         {"id": 1767185727824, "word": "arrange", "examples": [{"en": "Chairs are **arranged** in a row.", "ko": "의자가 한 줄로 놓여 있다."}], "synonyms": [{"en": "organize", "ko": "정리하다"}]}]
        """
        let all = try NoteExtra.decodeAll(from: Data(json.utf8))
        XCTAssertEqual(all.count, 2)
        XCTAssertEqual(all[1767185727824]?.synonyms.first?.en, "organize")
        XCTAssertEqual(all[1767185727823]?.examples.first?.ko, "한 여자가 컵을 들고 있다.")
    }

    func test_예문의_표제어를_강조하고_읽을_문장에서는_표시를_뺀다() {
        let html = NoteExtraRenderer.html(hold)
        XCTAssertTrue(html.contains(#"A woman is <b class="pc-hl">holding</b> a cup near the window."#))
        XCTAssertTrue(html.contains(#"data-text="A woman is holding a cup near the window.""#))
        XCTAssertTrue(html.contains("한 여자가 창가에서 컵을 들고 있다."))
        XCTAssertFalse(html.contains("**"))
        XCTAssertTrue(html.contains(#"onclick="return pcSpeak(this);""#))
    }

    func test_동의어는_영어와_뜻을_함께_보여준다() {
        let html = NoteExtraRenderer.html(hold)
        XCTAssertTrue(html.contains(#"<span class="pc-syn-en" lang="en">grip</span><span class="pc-syn-ko">꽉 잡다</span>"#))
        XCTAssertTrue(html.contains("동의어"))
    }

    func test_동의어가_없으면_동의어_칸을_만들지_않는다() {
        var extra = hold
        extra.synonyms = []
        let html = NoteExtraRenderer.html(extra)
        XCTAssertTrue(html.contains("예문"))
        XCTAssertFalse(html.contains("pc-syn"))
    }

    func test_예문과_동의어가_모두_없으면_아무것도_붙이지_않는다() {
        XCTAssertEqual(NoteExtraRenderer.html(NoteExtra(id: 1, word: "x", examples: [], synonyms: [])), "")
    }

    func test_HTML_특수문자는_이스케이프한다() {
        let extra = NoteExtra(
            id: 2, word: "R&D",
            examples: [.init(en: "Our **R&D** team's <budget> grew.", ko: "연구개발 \"예산\"이 늘었다.")],
            synonyms: [.init(en: "research & development", ko: "연구 개발")]
        )
        let html = NoteExtraRenderer.html(extra)
        XCTAssertTrue(html.contains(#"Our <b class="pc-hl">R&amp;D</b> team&#39;s &lt;budget&gt; grew."#))
        XCTAssertTrue(html.contains(#"data-text="Our R&amp;D team&#39;s &lt;budget&gt; grew.""#))
        XCTAssertTrue(html.contains("연구개발 &quot;예산&quot;이 늘었다."))
        XCTAssertTrue(html.contains("research &amp; development"))
        XCTAssertFalse(html.contains("<budget>"))
    }

    func test_품사가_둘이면_예문_두_개를_차례로_보여준다() {
        let extra = NoteExtra(
            id: 3, word: "plant",
            examples: [
                .init(en: "Volunteers **planted** trees along the road.", ko: "자원봉사자들이 길을 따라 나무를 심었다."),
                .init(en: "A **plant** is placed on the desk.", ko: "책상 위에 식물이 놓여 있다."),
            ],
            synonyms: []
        )
        let html = NoteExtraRenderer.html(extra)
        let first = html.range(of: "planted")!
        let second = html.range(of: "식물이 놓여")!
        XCTAssertLessThan(first.lowerBound, second.lowerBound)
        XCTAssertEqual(html.components(separatedBy: #"class="pc-example""#).count - 1, 2)
    }

    func test_셸_문서에_예문_스타일과_듣기_함수가_들어_있다() {
        XCTAssertTrue(CardRenderer.shellDocument.contains(".pc-extra-card"))
        XCTAssertTrue(CardRenderer.shellDocument.contains("messageHandlers.speak.postMessage"))
    }

    func test_셸_문서는_덱의_글자_단위_줄바꿈을_단어_단위로_바꾼다() {
        XCTAssertTrue(CardRenderer.shellDocument.contains(".card .main-card { word-break: keep-all; overflow-wrap: anywhere; }"))
    }
}
