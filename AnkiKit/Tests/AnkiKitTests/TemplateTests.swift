import XCTest
@testable import AnkiKit

final class TemplateTests: XCTestCase {
    func render(_ template: String, _ fields: [String: String], ord: Int = 0, side: CardSide = .question) -> String {
        TemplateEngine.render(template, fields: fields, cardOrd: ord, side: side)
    }

    func testKoreanFieldNamesAndSpaces() {
        XCTAssertEqual(render("<b>{{예문}}</b>/{{뜻}}", ["예문": "hold", "뜻": "들다"]), "<b>hold</b>/들다")
        XCTAssertEqual(render("{{Add Reverse}}", ["Add Reverse": "y"]), "y")
        XCTAssertEqual(render("{{ 예문 }}", ["예문": "trim"]), "trim")
    }

    func testUnknownFieldRendersEmpty() {
        XCTAssertEqual(render("[{{없는필드}}]", ["예문": "x"]), "[]")
    }

    func testConditionalSections() {
        let template = "{{#Extra}}<i>{{Extra}}</i>{{/Extra}}{{^Extra}}없음{{/Extra}}"
        XCTAssertEqual(render(template, ["Extra": "메모"]), "<i>메모</i>")
        XCTAssertEqual(render(template, ["Extra": ""]), "없음")
        // 태그와 공백만 있으면 비어 있는 것으로 본다.
        XCTAssertEqual(render(template, ["Extra": "<div><br></div> &nbsp; "]), "없음")
        // 모르는 필드는 비어 있는 것
        XCTAssertEqual(render("{{#X}}A{{/X}}{{^X}}B{{/X}}", [:]), "B")
    }

    func testNestedSections() {
        let template = "{{#A}}a{{#B}}b{{/B}}{{^B}}-{{/B}}{{/A}}"
        XCTAssertEqual(render(template, ["A": "1", "B": "1"]), "ab")
        XCTAssertEqual(render(template, ["A": "1", "B": ""]), "a-")
        XCTAssertEqual(render(template, ["A": "", "B": "1"]), "")
    }

    func testAddReverseStyleSection() {
        XCTAssertEqual(render("{{#Add Reverse}}{{Back}}{{/Add Reverse}}", ["Add Reverse": "y", "Back": "뒤"]), "뒤")
        XCTAssertEqual(render("{{#Add Reverse}}{{Back}}{{/Add Reverse}}", ["Add Reverse": "", "Back": "뒤"]), "")
    }

    func testTextFilter() {
        XCTAssertEqual(render("{{text:F}}", ["F": "<b>굵게</b> 글자"]), "굵게 글자")
    }

    func testFilterChainAppliesRightToLeft() {
        // hint 먼저 적용 → text가 hint 마크업을 걷어내서 필드 이름 + 값만 남는다.
        let output = render("{{text:hint:F}}", ["F": "<b>답</b>"])
        XCTAssertFalse(output.contains("<"))
        XCTAssertTrue(output.contains("답"))
        XCTAssertTrue(output.hasPrefix("F"))
    }

    func testHintFilter() {
        let output = render("{{hint:Note}}", ["Note": "힌트 내용"])
        XCTAssertTrue(output.contains("class=\"hint\""))
        XCTAssertTrue(output.contains(">Note</a>"))
        XCTAssertTrue(output.contains("힌트 내용"))
        XCTAssertEqual(render("{{hint:Note}}", ["Note": ""]), "")
    }

    func testTypeAndTTSFiltersRenderEmpty() {
        XCTAssertEqual(render("[{{type:Back}}]", ["Back": "x"]), "[]")
        XCTAssertEqual(render("[{{type:cloze:Text}}]", ["Text": "{{c1::x}}"]), "[]")
        XCTAssertEqual(render("[{{tts en_US voices=Apple_Samantha:Front}}]", ["Front": "x"]), "[]")
    }

    func testFuriganaKanaKanji() {
        let field = "日本[にほん] 語[ご]"
        XCTAssertEqual(render("{{furigana:F}}", ["F": field]), "<ruby><rb>日本</rb><rt>にほん</rt></ruby><ruby><rb>語</rb><rt>ご</rt></ruby>")
        XCTAssertEqual(render("{{kana:F}}", ["F": field]), "にほんご")
        XCTAssertEqual(render("{{kanji:F}}", ["F": field]), "日本語")
        // 소리 태그는 건드리지 않는다
        XCTAssertEqual(render("{{furigana:F}}", ["F": "a [sound:x.mp3]"]), "a [sound:x.mp3]")
    }

    func testSpecialFields() {
        let notetype = AnkiNotetype(
            id: 1, name: "기본", kind: .normal, css: "",
            fields: ["Front"],
            templates: [AnkiTemplate(ord: 0, name: "카드 1", qfmt: "{{Front}}|{{Tags}}|{{Type}}|{{Deck}}|{{Subdeck}}|{{Card}}", afmt: "{{FrontSide}}<hr id=answer>뒤")]
        )
        let rendered = CardRenderer.render(CardRenderRequest(
            notetype: notetype, fieldValues: ["앞"], tags: ["a", "b::c"], deckName: "ETS(DAY)::01.핵심::DAY01", cardOrd: 0
        ))
        XCTAssertEqual(rendered.question, "앞|a b::c|기본|ETS(DAY)::01.핵심::DAY01|DAY01|카드 1")
        XCTAssertEqual(rendered.answer, rendered.question + "<hr id=answer>뒤")
    }

    func testUnclosedTagsDoNotCrash() {
        XCTAssertEqual(render("a {{ b", ["b": "x"]), "a {{ b")
        XCTAssertEqual(render("{{#A}}열림", ["A": "1"]), "열림")
        XCTAssertEqual(render("닫힘{{/A}}끝", ["A": "1"]), "닫힘끝")
    }
}

final class ClozeTests: XCTestCase {
    func testQuestionHidesCurrentClozeAndShowsOthers() {
        let text = "{{c1::서울}}은 {{c2::한국::나라}}의 수도"
        XCTAssertEqual(Cloze.render(text, cardOrd: 0, side: .question), "<span class=\"cloze\">[...]</span>은 한국의 수도")
        XCTAssertEqual(Cloze.render(text, cardOrd: 0, side: .answer), "<span class=\"cloze\">서울</span>은 한국의 수도")
        XCTAssertEqual(Cloze.render(text, cardOrd: 1, side: .question), "서울은 <span class=\"cloze\">[나라]</span>의 수도")
        XCTAssertEqual(Cloze.render(text, cardOrd: 1, side: .answer), "서울은 <span class=\"cloze\">한국</span>의 수도")
    }

    func testSameNumberMultipleTimes() {
        let text = "{{c1::A}} 그리고 {{c1::B::힌트}} 또 {{c2::C}}"
        XCTAssertEqual(
            Cloze.render(text, cardOrd: 0, side: .question),
            "<span class=\"cloze\">[...]</span> 그리고 <span class=\"cloze\">[힌트]</span> 또 C"
        )
        XCTAssertEqual(
            Cloze.render(text, cardOrd: 0, side: .answer),
            "<span class=\"cloze\">A</span> 그리고 <span class=\"cloze\">B</span> 또 C"
        )
        XCTAssertEqual(Cloze.numbers(in: text), [1, 2])
    }

    func testClozeWithHTMLAndNewlines() {
        let text = "{{c1::<b>굵게</b>\n줄바꿈}}"
        XCTAssertEqual(Cloze.render(text, cardOrd: 0, side: .answer), "<span class=\"cloze\"><b>굵게</b>\n줄바꿈</span>")
    }

    func testClozeNotetypeAlwaysUsesFirstTemplate() {
        let notetype = Fixture.clozeNotetype
        XCTAssertEqual(CardRenderer.template(for: notetype, cardOrd: 0)?.ord, 0)
        XCTAssertEqual(CardRenderer.template(for: notetype, cardOrd: 1)?.ord, 0)
        XCTAssertEqual(CardRenderer.template(for: notetype, cardOrd: 5)?.name, "Cloze")

        let second = CardRenderer.render(CardRenderRequest(
            notetype: notetype, fieldValues: ["{{c1::서울}}은 {{c2::한국::나라}}의 수도", "추가 설명"], tags: [], deckName: "부모", cardOrd: 1
        ))
        XCTAssertEqual(second.question, "서울은 <span class=\"cloze\">[나라]</span>의 수도")
        XCTAssertEqual(second.answer, "서울은 <span class=\"cloze\">한국</span>의 수도<br>\n추가 설명")
    }

    func testNormalNotetypeSelectsTemplateByOrd() {
        let notetype = AnkiNotetype(
            id: 1, name: "Basic (and reversed)", kind: .normal, css: "", fields: ["Front", "Back"],
            templates: [
                AnkiTemplate(ord: 0, name: "Card 1", qfmt: "{{Front}}", afmt: "{{Back}}"),
                AnkiTemplate(ord: 1, name: "Card 2", qfmt: "{{Back}}", afmt: "{{Front}}"),
            ]
        )
        XCTAssertEqual(CardRenderer.template(for: notetype, cardOrd: 1)?.name, "Card 2")
        XCTAssertNil(CardRenderer.template(for: notetype, cardOrd: 2))
        let rendered = CardRenderer.render(CardRenderRequest(notetype: notetype, fieldValues: ["앞", "뒤"], tags: [], deckName: "D", cardOrd: 1))
        XCTAssertEqual(rendered.question, "뒤")
        XCTAssertEqual(rendered.answer, "앞")
    }
}

final class SoundRenderingTests: XCTestCase {
    func testSoundTagBecomesReplayButton() {
        let (html, sounds) = SoundTags.replaceWithButtons("hold [sound:hypertts-abc.mp3]")
        XCTAssertEqual(sounds, ["hypertts-abc.mp3"])
        XCTAssertTrue(html.hasPrefix("hold <a class=\"replay-button soundLink\""))
        XCTAssertTrue(html.contains("data-sound=\"hypertts-abc.mp3\""))
        XCTAssertTrue(html.contains("<svg class=\"playImage\""))
        XCTAssertFalse(html.contains("[sound:"))
    }

    func testFilenameEscaping() {
        let (html, sounds) = SoundTags.replaceWithButtons("[sound:a&amp;b \"q\".mp3]")
        XCTAssertEqual(sounds, ["a&b \"q\".mp3"])
        XCTAssertTrue(html.contains("data-sound=\"a&amp;b &quot;q&quot;.mp3\""))
    }

    /// 내 덱처럼 뒷면에 {{FrontSide}} 없이 {{예문}}을 다시 쓴 경우
    func testBackSideDoesNotReplayFrontSoundWhenFieldRepeated() {
        let rendered = CardRenderer.render(CardRenderRequest(
            notetype: Fixture.wordNotetype, fieldValues: ["hold [sound:hold.mp3]", "v. 들다 [sound:meaning.mp3]"],
            tags: [], deckName: "부모", cardOrd: 0
        ))
        XCTAssertEqual(rendered.questionSounds, ["hold.mp3"])
        XCTAssertEqual(rendered.answerSounds, ["hold.mp3", "meaning.mp3"])
        XCTAssertEqual(rendered.answerAutoplaySounds, ["meaning.mp3"])
    }

    func testBackSideDoesNotReplayFrontSoundWithFrontSide() {
        let notetype = AnkiNotetype(
            id: 1, name: "Basic", kind: .normal, css: "", fields: ["Front", "Back"],
            templates: [AnkiTemplate(ord: 0, name: "Card 1", qfmt: "{{Front}}", afmt: "{{FrontSide}}<hr id=answer>{{Back}}")]
        )
        let rendered = CardRenderer.render(CardRenderRequest(
            notetype: notetype, fieldValues: ["[sound:q.mp3]", "답 [sound:a.mp3] [sound:q.mp3]"], tags: [], deckName: "D", cardOrd: 0
        ))
        XCTAssertEqual(rendered.answerSounds, ["q.mp3", "a.mp3", "q.mp3"])
        XCTAssertEqual(rendered.answerAutoplaySounds, ["a.mp3"])
        XCTAssertTrue(rendered.answer.contains("<hr id=answer>"))
    }

    func testCardPage() {
        let page = CardRenderer.page(body: "<b>x</b>", css: ".card { color: red; }", cardOrd: 1, nightMode: true, side: .answer)
        XCTAssertEqual(page.body, "<b>x</b>")
        XCTAssertEqual(page.css, ".card { color: red; }")
        XCTAssertEqual(page.bodyClass, "card card2 nightMode night_mode")
        XCTAssertTrue(page.scrollToAnswer)
        XCTAssertEqual(page.scriptArgument["bodyClass"] as? String, "card card2 nightMode night_mode")

        let light = CardRenderer.page(body: "", css: "", cardOrd: 0, nightMode: false, side: .question)
        XCTAssertEqual(light.bodyClass, "card card1")
        XCTAssertFalse(light.scrollToAnswer)
    }

    func testShellDocument() {
        let html = CardRenderer.shellDocument
        XCTAssertTrue(html.contains("<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">"))
        XCTAssertTrue(html.contains("<style id=\"notetype-css\"></style>"))
        XCTAssertTrue(html.contains("<div id=\"qa\"></div>"))
        XCTAssertTrue(html.contains("function _showCard(page)"))
        XCTAssertTrue(html.contains("getElementById('answer')"))
        XCTAssertTrue(html.contains("messageHandlers.sound"))
        XCTAssertTrue(CardRenderer.showCardScript.hasPrefix("_showCard("))
    }
}
