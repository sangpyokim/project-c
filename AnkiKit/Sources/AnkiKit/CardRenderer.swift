import Foundation

/// `[sound:x.mp3]` 처리.
public enum SoundTags {
    static let regex = try! NSRegularExpression(pattern: #"\[sound:(.+?)\]"#)

    /// HTML 안의 소리 파일 이름 (나온 순서대로).
    public static func filenames(in html: String) -> [String] {
        var names: [String] = []
        _ = regex.replaceMatches(in: html) { groups in
            names.append(HTMLText.unescapeBasicEntities(groups[1] ?? ""))
            return ""
        }
        return names
    }

    /// 소리 태그를 Anki와 같은 마크업의 재생 버튼으로 바꾼다.
    public static func replaceWithButtons(_ html: String) -> (html: String, sounds: [String]) {
        var names: [String] = []
        let replaced = regex.replaceMatches(in: html) { groups in
            let name = HTMLText.unescapeBasicEntities(groups[1] ?? "")
            names.append(name)
            return buttonHTML(for: name)
        }
        return (replaced, names)
    }

    /// Anki 데스크톱과 같은 `.replay-button` 마크업. 덱 CSS(`.replay-button svg`)가 그대로 먹는다.
    public static func buttonHTML(for filename: String) -> String {
        """
        <a class="replay-button soundLink" href="#" data-sound="\(HTMLText.escape(filename))" onclick="return ankiPlaySound(this);">\
        <svg class="playImage" viewBox="0 0 64 64" version="1.1">\
        <circle cx="32" cy="32" r="29" />\
        <path d="M56.502,32.301l-37.502,20.101l0.329,-40.804l37.173,20.703Z" />\
        </svg></a>
        """
    }
}

public struct CardRenderRequest: Sendable {
    public var notetype: AnkiNotetype
    /// 노트 필드 값 (notetype.fields와 같은 순서)
    public var fieldValues: [String]
    public var tags: [String]
    /// `부모::자식` 형태의 덱 이름
    public var deckName: String
    public var cardOrd: Int

    public init(notetype: AnkiNotetype, fieldValues: [String], tags: [String], deckName: String, cardOrd: Int) {
        self.notetype = notetype
        self.fieldValues = fieldValues
        self.tags = tags
        self.deckName = deckName
        self.cardOrd = cardOrd
    }
}

public struct RenderedCard: Sendable, Equatable {
    /// 앞면 본문 HTML (소리 태그는 재생 버튼으로 바뀜)
    public var question: String
    /// 뒷면 본문 HTML
    public var answer: String
    /// 앞면에 나오는 소리 (자동 재생 순서)
    public var questionSounds: [String]
    /// 뒷면에 나오는 모든 소리 ("다시 듣기"용)
    public var answerSounds: [String]
    /// 뒷면 자동 재생 목록: 앞면에 나온 파일은 뺀다.
    public var answerAutoplaySounds: [String]
    public var css: String
    public var cardOrd: Int
}

/// 웹뷰에 보여줄 카드 한 면.
public struct CardPage: Sendable, Equatable {
    public var body: String
    public var css: String
    public var bodyClass: String
    /// 뒷면이면 `#answer`로 스크롤한다(없으면 맨 위).
    public var scrollToAnswer: Bool

    public init(body: String, css: String, bodyClass: String, scrollToAnswer: Bool) {
        self.body = body
        self.css = css
        self.bodyClass = bodyClass
        self.scrollToAnswer = scrollToAnswer
    }

    /// `callAsyncJavaScript`의 인자로 넘길 값
    public var scriptArgument: [String: Any] {
        ["body": body, "css": css, "bodyClass": bodyClass, "scrollToAnswer": scrollToAnswer]
    }
}

public enum CardRenderer {
    /// 일반 노트타입은 card.ord에 맞는 템플릿, cloze 노트타입은 항상 ord 0 템플릿.
    public static func template(for notetype: AnkiNotetype, cardOrd: Int) -> AnkiTemplate? {
        switch notetype.kind {
        case .cloze:
            return notetype.templates.first { $0.ord == 0 } ?? notetype.templates.first
        case .normal:
            return notetype.templates.first { $0.ord == cardOrd }
        }
    }

    public static func render(_ request: CardRenderRequest) -> RenderedCard {
        let notetype = request.notetype
        guard let template = template(for: notetype, cardOrd: request.cardOrd) else {
            let message = "<div>카드 템플릿을 찾을 수 없습니다 (노트타입: \(HTMLText.escape(notetype.name)), ord \(request.cardOrd))</div>"
            return RenderedCard(
                question: message, answer: message, questionSounds: [], answerSounds: [],
                answerAutoplaySounds: [], css: notetype.css, cardOrd: request.cardOrd
            )
        }

        var fields: [String: String] = [:]
        for (index, name) in notetype.fields.enumerated() {
            fields[name] = index < request.fieldValues.count ? request.fieldValues[index] : ""
        }
        fields["Tags"] = request.tags.joined(separator: " ")
        fields["Type"] = notetype.name
        fields["Deck"] = request.deckName
        fields["Subdeck"] = request.deckName.components(separatedBy: "::").last ?? request.deckName
        fields["Card"] = template.name

        let questionRaw = TemplateEngine.render(template.qfmt, fields: fields, cardOrd: request.cardOrd, side: .question)
        var answerFields = fields
        answerFields["FrontSide"] = questionRaw
        let answerRaw = TemplateEngine.render(template.afmt, fields: answerFields, cardOrd: request.cardOrd, side: .answer)

        let question = SoundTags.replaceWithButtons(questionRaw)
        let answer = SoundTags.replaceWithButtons(answerRaw)
        let questionSoundSet = Set(question.sounds)

        return RenderedCard(
            question: question.html,
            answer: answer.html,
            questionSounds: question.sounds,
            answerSounds: answer.sounds,
            answerAutoplaySounds: answer.sounds.filter { !questionSoundSet.contains($0) },
            css: notetype.css,
            cardOrd: request.cardOrd
        )
    }

    /// 카드 한 면을 웹뷰에 보여줄 내용.
    /// body에 `card cardN` 클래스를 준다. 다크 모드면 `nightMode night_mode`를 더한다.
    public static func page(body: String, css: String, cardOrd: Int, nightMode: Bool, side: CardSide) -> CardPage {
        var classes = "card card\(cardOrd + 1)"
        if nightMode { classes += " nightMode night_mode" }
        return CardPage(body: body, css: css, bodyClass: classes, scrollToAnswer: side == .answer)
    }

    /// 한 번만 여는 셸 문서. 카드를 바꿀 때마다 페이지를 새로 여는 대신(파일 쓰기 + 내비게이션)
    /// `showCardScript`로 내용만 바꾼다. Anki 데스크톱 리뷰어와 같은 방식이다.
    public static let shellDocument = """
    <!DOCTYPE html>
    <html>
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <style>\(baseCSS)</style>
    <style>\(NoteExtraRenderer.css)</style>
    <style>\(deckFixCSS)</style>
    <style id="notetype-css"></style>
    <script>
    function ankiPlaySound(el) {
      try { window.webkit.messageHandlers.sound.postMessage(el.getAttribute('data-sound')); } catch (e) {}
      return false;
    }
    function pcSpeak(el) {
      try { window.webkit.messageHandlers.speak.postMessage(el.getAttribute('data-text')); } catch (e) {}
      return false;
    }
    function _showCard(page) {
      var style = document.getElementById('notetype-css');
      if (style.textContent !== page.css) { style.textContent = page.css; }
      document.body.className = page.bodyClass;
      var qa = document.getElementById('qa');
      qa.innerHTML = page.body;
      // innerHTML로 넣은 <script>는 실행되지 않으므로 새로 만들어 실행한다.
      var scripts = qa.querySelectorAll('script');
      for (var i = 0; i < scripts.length; i++) {
        var old = scripts[i];
        var fresh = document.createElement('script');
        for (var j = 0; j < old.attributes.length; j++) {
          fresh.setAttribute(old.attributes[j].name, old.attributes[j].value);
        }
        fresh.text = old.text;
        old.parentNode.replaceChild(fresh, old);
      }
      var answer = page.scrollToAnswer ? document.getElementById('answer') : null;
      if (answer) { answer.scrollIntoView(); } else { window.scrollTo(0, 0); }
    }
    </script>
    </head>
    <body class="card">
    <div id="qa"></div>
    </body>
    </html>
    """

    /// 셸 문서에서 카드를 바꾸는 호출. `callAsyncJavaScript`에 `page` 인자로 `CardPage.scriptArgument`를 넘긴다.
    public static let showCardScript = "_showCard(page)"

    /// 덱 CSS 보정. ETS 덱의 `.main-card { word-break: break-all }`은 영어 단어를 글자 중간에서 자른다
    /// (`responsibilities … inclu/de`, 한글도 `포함된/다`). 단어 단위로 줄을 바꾸고, 한 단어가 칸보다 길 때만 자른다.
    /// 덱 CSS보다 명시도가 높아야 하므로 `.card .main-card`로 쓴다.
    static let deckFixCSS = ".card .main-card { word-break: keep-all; overflow-wrap: anywhere; }"

    /// 기본 스타일. 모두 `:where()`로 감싸 명시도를 0으로 만들어서 덱 CSS가 항상 이긴다.
    static let baseCSS = """
    :where(html) { -webkit-text-size-adjust: 100%; }
    :where(body) { margin: 0; padding: 16px; font-family: -apple-system, "Apple SD Gothic Neo", sans-serif; font-size: 20px; text-align: center; color: #000; background-color: #fff; overflow-wrap: break-word; }
    :where(body.nightMode) { color: #f2f2f2; background-color: #1c1c1e; }
    :where(img) { max-width: 100%; height: auto; }
    :where(.replay-button) { text-decoration: none; display: inline-flex; vertical-align: middle; margin: 3px; }
    :where(.replay-button svg) { width: 40px; height: 40px; }
    :where(.replay-button svg circle) { fill: #fff; stroke: #414141; }
    :where(.replay-button svg path) { fill: #414141; stroke: #414141; }
    :where(.nightMode .replay-button svg circle) { fill: #3a3a3a; stroke: #b1b1b1; }
    :where(.nightMode .replay-button svg path) { fill: #b1b1b1; stroke: #b1b1b1; }
    :where(.cloze) { font-weight: bold; color: #0000ff; }
    :where(.nightMode .cloze) { color: #4c9fff; }
    :where(a.hint) { color: #4c7dd8; }
    """
}
