import Foundation

/// 노트 하나에 덧붙이는 예문과 동의어. 덱(apkg)에는 없고 앱에 따로 넣는다.
/// 노트 ID로 찾으므로 같은 덱을 다시 가져와도 그대로 붙는다.
public struct NoteExtra: Codable, Sendable, Equatable {
    public struct Pair: Codable, Sendable, Equatable {
        /// 영어. 예문에서는 표제어 부분을 `**…**`로 감싼다.
        public var en: String
        /// 한국어 번역(예문) 또는 짧은 뜻(동의어)
        public var ko: String

        public init(en: String, ko: String) {
            self.en = en
            self.ko = ko
        }
    }

    public var id: Int64
    public var word: String
    public var examples: [Pair]
    public var synonyms: [Pair]

    public init(id: Int64, word: String, examples: [Pair], synonyms: [Pair]) {
        self.id = id
        self.word = word
        self.examples = examples
        self.synonyms = synonyms
    }

    /// JSON 배열(`[{id, word, examples, synonyms}]`)을 노트 ID별로 읽는다.
    public static func decodeAll(from data: Data) throws -> [Int64: NoteExtra] {
        let items = try JSONDecoder().decode([NoteExtra].self, from: data)
        return Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
}

/// 카드 뒷면 아래에 붙이는 예문·동의어 블록.
///
/// 덱 CSS와 겹치지 않게 모든 클래스에 `pc-` 접두사를 붙이고, 스타일은 `css`에 따로 둔다
/// (셸 문서에 한 번만 들어간다). 덱 카드(`.main-card`)와 같은 폭·모서리로 맞춘다.
public enum NoteExtraRenderer {
    static let markRegex = try! NSRegularExpression(pattern: #"\*\*(.+?)\*\*"#)

    public static func html(_ extra: NoteExtra) -> String {
        guard !extra.examples.isEmpty || !extra.synonyms.isEmpty else { return "" }
        var html = #"<div class="pc-extra-card">"#
        if !extra.examples.isEmpty {
            html += #"<section class="pc-extra-section"><div class="pc-extra-tag">예문</div>"#
            for example in extra.examples {
                html += #"<div class="pc-example"><div class="pc-example-text">"#
                html += #"<p class="pc-example-en" lang="en">\#(highlighted(example.en))</p>"#
                html += #"<p class="pc-example-ko">\#(HTMLText.escape(example.ko))</p>"#
                html += "</div>"
                html += #"<button type="button" class="pc-speak" aria-label="예문 듣기" data-text="\#(HTMLText.escape(plain(example.en)))" onclick="return pcSpeak(this);">"#
                html += #"<span class="pc-speak-circle">\#(speakerIcon)</span></button>"#
                html += "</div>"
            }
            html += "</section>"
        }
        if !extra.synonyms.isEmpty {
            html += #"<section class="pc-extra-section"><div class="pc-extra-tag">동의어</div><ul class="pc-syn">"#
            for synonym in extra.synonyms {
                html += #"<li><span class="pc-syn-en" lang="en">\#(HTMLText.escape(synonym.en))</span>"#
                html += #"<span class="pc-syn-ko">\#(HTMLText.escape(synonym.ko))</span></li>"#
            }
            html += "</ul></section>"
        }
        html += "</div>"
        return html
    }

    /// `**held**` → `<b class="pc-hl">held</b>`. 나머지는 HTML 이스케이프한다.
    static func highlighted(_ text: String) -> String {
        let escaped = HTMLText.escape(text)
        let replaced = markRegex.replaceMatches(in: escaped) { groups in
            #"<b class="pc-hl">\#(groups[1] ?? "")</b>"#
        }
        return replaced.replacingOccurrences(of: "**", with: "")
    }

    /// 읽어 줄 문장: 표시 기호를 뺀다.
    public static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "**", with: "")
    }

    // Material Icons "volume_up" (Apache 2.0)
    static let speakerIcon = #"<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M3 9v6h4l5 5V4L7 9H3zm13.5 3c0-1.77-1.02-3.29-2.5-4.03v8.05c1.48-.73 2.5-2.25 2.5-4.02zM14 3.23v2.06c2.89.86 5 3.54 5 6.71s-2.11 5.85-5 6.71v2.06c4.01-.91 7-4.49 7-8.77s-2.99-7.86-7-8.77z"/></svg>"#

    /// 셸 문서에 들어가는 스타일. 덱 `.main-card`(폭 85%, 최대 500px, 좌우 여백 20px)와 같은 상자.
    /// 좁은 화면(iPhone 12, 390pt)에서도 가로로 넘치지 않게 줄바꿈을 허용한다.
    static let css = """
    .pc-extra-card { box-sizing: content-box; width: 85%; max-width: 500px; margin: 16px auto 0; padding: 22px 20px 24px; \
    background: #fff; border-radius: 30px; box-shadow: 0 10px 25px rgba(0,0,0,0.05); text-align: left; color: #333; \
    font-family: "Pretendard", "Noto Sans KR", -apple-system, "Apple SD Gothic Neo", sans-serif; \
    word-break: keep-all; overflow-wrap: anywhere; -webkit-text-size-adjust: 100%; }
    .pc-extra-section + .pc-extra-section { margin-top: 22px; }
    .pc-extra-tag { display: inline-block; background-color: #8d7b68; color: #fff; padding: 5px 15px; border-radius: 20px; \
    font-size: 13px; font-weight: bold; margin-bottom: 12px; }
    .pc-example { display: flex; align-items: flex-start; gap: 6px; }
    .pc-example + .pc-example { margin-top: 14px; padding-top: 14px; border-top: 1px solid #eef0f2; }
    .pc-example-text { flex: 1 1 auto; min-width: 0; }
    .pc-example-en { margin: 0; font-size: 17px; line-height: 1.5; font-weight: 600; color: #333; }
    .pc-hl { font-weight: 800; color: #6f5f4e; background: linear-gradient(transparent 60%, #efe4d6 60%); padding: 0 1px; }
    .pc-example-ko { margin: 6px 0 0; font-size: 14.5px; line-height: 1.55; color: #7a7a7a; }
    .pc-speak { flex: none; width: 44px; height: 44px; margin: -6px -8px 0 0; padding: 0; border: 0; background: none; \
    display: flex; align-items: center; justify-content: center; -webkit-tap-highlight-color: transparent; cursor: pointer; }
    .pc-speak-circle { width: 34px; height: 34px; border-radius: 50%; background: #f3eee8; display: flex; align-items: center; justify-content: center; }
    .pc-speak svg { width: 20px; height: 20px; fill: #8d7b68; }
    .pc-speak:active .pc-speak-circle { background: #e6ddd2; }
    .pc-syn { list-style: none; margin: 0; padding: 0; display: flex; flex-wrap: wrap; gap: 8px; }
    .pc-syn li { display: inline-flex; flex-wrap: wrap; align-items: baseline; column-gap: 6px; max-width: 100%; box-sizing: border-box; \
    background: #f8f9fa; border-radius: 14px; padding: 8px 12px; }
    .pc-syn-en { font-size: 16px; font-weight: 700; color: #333; }
    .pc-syn-ko { font-size: 13px; color: #888; }
    """
}
