#!/usr/bin/env python3
"""Part 6·7 지문 파일 검사.

사용법: python3 -I Tools/reading/validate.py [--final] build/reading/out/a01.json …
  --final : 묶음 명세(build/reading/in/spec-<묶음>.json)와 세트 수·지문 종류·문제 수·꼭 넣을 유형이 맞는지도 본다.
오류가 있으면 종료 코드 1.
"""
import os, re, sys, collections
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import *

LETTER_REF = re.compile(r"\([A-Da-d]\)|(?<![A-Za-z])[A-D]\s*(번|보기)|보기\s*[A-D]|[①②③④]|첫\s*번째\s*보기|두\s*번째\s*보기|세\s*번째\s*보기|네\s*번째\s*보기|마지막\s*보기")
MARKERS = ["[1]", "[2]", "[3]", "[4]"]

errors, warnings = [], []
def err(where, msg): errors.append(f"{where}: {msg}")
def warn(where, msg): warnings.append(f"{where}: {msg}")


def is_text(value, hangul=None):
    if not isinstance(value, str) or not value.strip():
        return False
    if hangul is True and not HANGUL.search(value): return False
    if hangul is False and HANGUL.search(value): return False
    return True


def check_block(where, block):
    if not isinstance(block, dict) or block.get("type") not in BLOCK_TYPES:
        err(where, f"블록 type이 {BLOCK_TYPES} 중 하나가 아님"); return
    kind = block["type"]
    allowed = {"p": {"type", "sentences", "ko"}, "list": {"type", "items", "ko"}, "heading": {"type", "text", "ko"},
               "table": {"type", "columns", "rows"}, "fields": {"type", "rows"}, "chat": {"type", "messages"}}[kind]
    extra = set(block) - allowed
    if extra: err(where, f"{kind} 블록에 모르는 키 {sorted(extra)}")
    if kind in ("p", "list"):
        lines = block.get("sentences" if kind == "p" else "items")
        ko = block.get("ko")
        if not isinstance(lines, list) or not lines or not all(is_text(s, hangul=False) for s in lines):
            err(where, f"{kind}: 영어 문장 배열이 비었거나 한글이 섞임"); return
        if not isinstance(ko, list) or len(ko) != len(lines) or not all(is_text(k, hangul=True) for k in ko):
            err(where, f"{kind}: ko는 문장 수와 같은 개수({len(lines)})의 한국어 해석이어야 함")
        if kind == "p":
            for s in lines:
                if len(re.findall(r"[.!?][\"')\]]?\s+[A-Z]", BLANK.sub("x", s))) >= 1 and not re.search(r"(Mr|Ms|Mrs|Dr|St|No|Inc|Co|Ltd|a\.m|p\.m|A\.M|P\.M)\.\s+[A-Z]", s):
                    warn(where, f"한 칸에 문장이 둘 이상인 듯함(문장마다 나눠 쓴다): {s[:60]}…")
    elif kind == "heading":
        if not is_text(block.get("text"), hangul=False): err(where, "heading: text가 없음")
        if "ko" in block and not is_text(block["ko"], hangul=True): err(where, "heading: ko는 한국어")
    elif kind in ("table", "fields"):
        rows = block.get("rows")
        if not isinstance(rows, list) or not rows or not all(isinstance(r, list) and r and all(isinstance(c, str) for c in r) for r in rows):
            err(where, f"{kind}: rows는 문자열 배열의 배열"); return
        if kind == "fields" and not all(len(r) == 2 and r[0].strip() and r[1].strip() for r in rows):
            err(where, "fields: 줄마다 [이름, 값] 두 칸")
        if kind == "table":
            widths = {len(r) for r in rows}
            columns = block.get("columns")
            if columns is not None:
                if not isinstance(columns, list) or not all(isinstance(c, str) for c in columns): err(where, "table: columns는 문자열 배열")
                else: widths.add(len(columns))
            if len(widths) != 1: err(where, f"table: 줄마다 칸 수가 다름 {sorted(widths)}")
            elif max(widths) > 4: err(where, "table: 칸은 4개까지 (휴대폰 화면)")
    elif kind == "chat":
        messages = block.get("messages")
        if not isinstance(messages, list) or len(messages) < 2:
            err(where, "chat: messages가 2개 이상이어야 함"); return
        for m in messages:
            if not isinstance(m, dict) or set(m) - {"speaker", "time", "text", "ko"}:
                err(where, "chat: 메시지 키는 speaker, time, text, ko"); continue
            if not is_text(m.get("speaker"), hangul=False) or not is_text(m.get("text"), hangul=False):
                err(where, "chat: speaker·text가 없음")
            if not is_text(m.get("ko"), hangul=True):
                err(where, "chat: 메시지마다 ko(한국어 해석)가 있어야 함")


def check_question(where, item, q, part, number):
    if not isinstance(q, dict):
        err(where, "문제가 객체가 아님"); return
    need = {"skill", "choices", "choicesKo", "answer", "explanation", "evidence"}
    need |= {"blank"} if part == 6 else {"stem", "stemKo", "paraphrases"}
    optional = {"paraphrases"} if part == 6 else set()
    if set(q) - need - optional or need - set(q):
        err(where, f"키가 다름: 빠짐 {sorted(need - set(q))}, 남음 {sorted(set(q) - need - optional)}")
        return
    skill = q["skill"]
    if skill not in SKILLS[part]:
        err(where, f"skill {skill!r}이 {SKILLS[part]} 중 하나가 아님")
    choices, notes, answer = q["choices"], q["choicesKo"], q["answer"]
    if not (isinstance(choices, list) and len(choices) == 4 and all(is_text(c, hangul=False) for c in choices)):
        err(where, "choices는 영어 보기 4개"); return
    if len({c.strip().lower() for c in choices}) != 4: err(where, "보기가 겹침")
    if not (isinstance(notes, list) and len(notes) == 4 and all(is_text(n, hangul=True) for n in notes)):
        err(where, "choicesKo는 보기와 같은 순서의 한국어 4개")
    elif any(len(n) > 130 for n in notes): err(where, "choicesKo가 너무 김(130자까지)")
    if answer not in (0, 1, 2, 3):
        err(where, "answer는 0~3"); return
    explanation = q["explanation"]
    if not is_text(explanation, hangul=True): err(where, "explanation(한국어 해설)이 없음")
    else:
        if len(explanation) > 420: err(where, f"explanation이 너무 김({len(explanation)}자, 420자까지)")
        if LETTER_REF.search(explanation): err(where, "해설이 보기를 위치(A, 첫 번째 …)로 가리킴. 보기는 섞이므로 내용으로 가리킨다")

    evidence = q["evidence"]
    if not isinstance(evidence, list):
        err(where, "evidence는 배열"); evidence = []
    refs = []
    for e in evidence:
        if not isinstance(e, dict) or set(e) != {"passage", "quote"} or not isinstance(e["passage"], int) or not is_text(e["quote"]):
            err(where, 'evidence 항목은 {"passage": 지문 번호(1부터), "quote": "지문에서 그대로 옮긴 문장"}'); continue
        ref = resolve(item, e["passage"], e["quote"])
        if ref is None: err(where, f"근거 인용을 지문 {e['passage']}에서 못 찾음(한 문장 안에서 그대로 옮긴다): {e['quote'][:70]}")
        else: refs.append(ref)
    if len(refs) > 3: warn(where, "근거 문장이 3개를 넘음. 꼭 필요한 문장만")
    if not refs and not (part == 6 and skill == "p6.form"):
        err(where, "evidence가 비어 있음 (p6.form만 비울 수 있음)")

    full = " ".join(passage_text(p) for p in item.get("passages", []))
    if part == 6:
        if q["blank"] != number: err(where, f"blank는 문제 순서와 같아야 함({number})")
        lengths = [len(c.split()) for c in choices]
        if skill == "p6.sentence":
            if min(lengths) < 5: err(where, "문장 삽입 보기는 완전한 문장(5단어 이상)")
            if not all(re.search(r"[.!?]$", c.strip()) for c in choices): err(where, "문장 삽입 보기는 문장 부호로 끝남")
        elif max(lengths) > 5: err(where, f"{skill} 보기는 단어·구(5단어까지)")
    else:
        stem = q["stem"]
        if not is_text(stem, hangul=False) or not is_text(q["stemKo"], hangul=True):
            err(where, "stem(영어)·stemKo(한국어)가 없음"); return
        paraphrases = q["paraphrases"]
        if not isinstance(paraphrases, list): err(where, "paraphrases는 배열(없으면 [])"); paraphrases = []
        for p in paraphrases:
            if not isinstance(p, dict) or set(p) != {"from", "to", "ko"} or not all(is_text(p[k]) for k in ("from", "to", "ko")):
                err(where, 'paraphrases 항목은 {"from": 지문 표현, "to": 보기 표현, "ko": 뜻}'); continue
            if norm(p["from"]).lower() not in norm(full).lower(): err(where, f"paraphrases.from이 지문에 없음: {p['from']}")
            if norm(p["to"]).lower() not in norm(choices[answer] + " " + stem).lower(): err(where, f"paraphrases.to가 정답 보기(또는 질문)에 없음: {p['to']}")
            if not HANGUL.search(p["ko"]): err(where, "paraphrases.ko는 한국어 뜻")
            if norm(p["from"]).lower() == norm(p["to"]).lower(): err(where, f"paraphrases의 from과 to가 같음: {p['from']}")
        if skill == "p7.insertion":
            if choices != MARKERS: err(where, f"문장 위치 문제의 보기는 {MARKERS} 그대로")
            if not all(m in full for m in MARKERS): err(where, "지문에 [1] [2] [3] [4] 표시가 다 있어야 함")
            if '"' not in stem and "“" not in stem: err(where, "문장 위치 문제의 질문에 넣을 문장을 따옴표로 적는다")
        elif any(m in choices for m in MARKERS): err(where, "보기에 [1]~[4]는 문장 위치 문제에만")
        if skill == "p7.synonym":
            m = re.search(r'["“]([^"”]+)["”]', stem)
            if not m: err(where, '동의어 문제의 질문에 단어를 따옴표로 적는다 (The word "…" in paragraph …)')
            elif norm(m.group(1)).lower() not in norm(full).lower(): err(where, f"동의어 문제의 단어가 지문에 없음: {m.group(1)}")
        if skill == "p7.intent":
            m = re.search(r'["“]([^"”]+)["”]', stem)
            if not m: err(where, "의도 파악 문제의 질문에 그 말을 따옴표로 적는다")
            elif norm(m.group(1)).lower().rstrip(".!?") not in norm(full).lower(): err(where, f"의도 파악 문제의 말이 지문에 없음: {m.group(1)}")
        if skill == "p7.crossRef" and len({r[0] for r in refs}) < 2:
            err(where, "연계 문제의 evidence는 지문 두 개 이상에서 하나씩")
        if skill != "p7.insertion":
            correct = norm(choices[answer]).lower().rstrip(".")
            if len(correct.split()) >= 5 and correct in norm(full).lower():
                warn(where, "정답 보기가 지문 문장을 그대로 옮김(바꿔 쓴다)")


def check_set(item, chunk):
    where = item.get("id", "?") if isinstance(item, dict) else "?"
    if not isinstance(item, dict):
        err(where, "세트가 객체가 아님"); return
    if set(item) - {"advanced"} != {"id", "part", "passages", "questions"}:
        err(where, f"키는 id, part, passages, questions와 선택 사항 advanced (지금 {sorted(item)})"); return
    if not isinstance(item.get("advanced", False), bool):
        err(where, "advanced는 true 또는 false")
    if not re.fullmatch(r"[asm]\d\d-\d\d", str(item["id"])): err(where, "id는 <묶음>-NN (예: s01-03)")
    elif chunk and not item["id"].startswith(chunk + "-"): err(where, f"id가 묶음 {chunk}과 다름")
    part = item["part"]
    if part not in (6, 7):
        err(where, "part는 6 또는 7"); return
    passages, questions = item["passages"], item["questions"]
    if not isinstance(passages, list) or not (1 <= len(passages) <= (1 if part == 6 else 3)):
        err(where, "passages 수가 맞지 않음 (Part 6은 1개, Part 7은 1~3개)"); return
    for n, passage in enumerate(passages, 1):
        pw = f"{where} 지문{n}"
        if not isinstance(passage, dict) or set(passage) != {"kind", "blocks"}:
            err(pw, "지문 키는 kind, blocks"); return
        if passage["kind"] not in KINDS: err(pw, f"kind {passage['kind']!r}이 {KINDS} 중 하나가 아님")
        if not isinstance(passage["blocks"], list) or not passage["blocks"]:
            err(pw, "blocks가 비어 있음"); return
        for b, block in enumerate(passage["blocks"], 1):
            check_block(f"{pw} 블록{b}", block)
    if errors and any(e.startswith(where) for e in errors):
        return
    words = [word_count(passage_text(p)) for p in passages]
    if part == 6:
        if not (85 <= words[0] <= 190): err(where, f"지문 길이 {words[0]}단어 (Part 6은 100~160단어쯤)")
        marks = collections.Counter()
        standalone = set()
        for block in passages[0]["blocks"]:
            for unit in units(block):
                text = unit_text(unit)
                found = BLANK.findall(text)
                for n in found: marks[int(n)] += 1
                if found and block["type"] != "p": err(where, "빈칸은 p 블록 문장 안에만")
                if BLANK.fullmatch(text.strip()): standalone.add(int(found[0]))
                elif len(found) > 1: err(where, "한 문장에 빈칸은 하나만")
        if dict(marks) != {1: 1, 2: 1, 3: 1, 4: 1}: err(where, f"빈칸 [[1]]~[[4]]가 한 번씩 있어야 함 (지금 {dict(marks)})")
        if not isinstance(questions, list) or len(questions) != 4:
            err(where, "Part 6은 문제 4개"); return
        order = [int(n) for block in passages[0]["blocks"] for unit in units(block) for n in BLANK.findall(unit_text(unit))]
        if order != sorted(order): err(where, "빈칸 번호는 지문에 나오는 순서대로")
        for n, q in enumerate(questions, 1):
            check_question(f"{where}-q{n}", item, q, part, n)
            if isinstance(q, dict):
                is_sentence = q.get("skill") == "p6.sentence"
                if is_sentence != (n in standalone):
                    err(f"{where}-q{n}", "문장 삽입(p6.sentence) 빈칸은 문장 전체가 [[n]] 하나여야 하고, 다른 유형은 문장 안에 있어야 함")
        if sum(1 for q in questions if isinstance(q, dict) and q.get("skill") == "p6.sentence") != 1:
            err(where, "문장 삽입 문제는 지문마다 정확히 하나")
    else:
        if not isinstance(questions, list) or not (2 <= len(questions) <= 5):
            err(where, "Part 7은 문제 2~5개"); return
        low, high = (70, 330) if len(passages) == 1 else (45, 260)
        for n, count in enumerate(words, 1):
            if not (low <= count <= high): err(where, f"지문{n} 길이 {count}단어 ({low}~{high}단어)")
        if len(passages) > 1 and not (220 <= sum(words) <= 620): err(where, f"지문 합계 {sum(words)}단어 (복수 지문은 250~550단어쯤)")
        for n, q in enumerate(questions, 1):
            check_question(f"{where}-q{n}", item, q, part, n)
        if len(passages) > 1 and sum(1 for q in questions if isinstance(q, dict) and q.get("skill") == "p7.crossRef") < 1:
            err(where, "복수 지문 세트에는 연계 문제(p7.crossRef)가 하나 이상")
        if len(passages) == 1 and any(isinstance(q, dict) and q.get("skill") == "p7.crossRef" for q in questions):
            err(where, "단일 지문에는 연계 문제를 쓸 수 없음")
        if sum(1 for q in questions if isinstance(q, dict) and q.get("skill") == "p7.insertion") > 1:
            err(where, "문장 위치 문제는 세트에 하나까지")


def check_spec(chunk, items):
    path = os.path.join(DATA, "in", f"spec-{chunk}.json")
    if not os.path.exists(path):
        warn(chunk, "명세 파일이 없어 명세와 비교하지 않음"); return
    spec = load(path)
    by_id = {i.get("id"): i for i in items if isinstance(i, dict)}
    for want in spec["sets"]:
        item = by_id.get(want["id"])
        if item is None:
            err(want["id"], "명세에 있는 세트가 없음"); continue
        kinds = [p.get("kind") for p in item.get("passages", [])]
        if kinds != want["kinds"]: err(want["id"], f"지문 종류가 명세와 다름: {kinds} (명세 {want['kinds']})")
        skills = [q.get("skill") for q in item.get("questions", []) if isinstance(q, dict)]
        if len(skills) != want["questions"]: err(want["id"], f"문제 수 {len(skills)} (명세 {want['questions']})")
        if item.get("part") == 6:
            if sorted(skills) != sorted(want["skills"]): err(want["id"], f"유형 구성이 명세와 다름: {sorted(skills)} (명세 {sorted(want['skills'])})")
        else:
            need = collections.Counter(want.get("must", []))
            have = collections.Counter(skills)
            missing = {s: n for s, n in need.items() if have[s] < n}
            if missing: err(want["id"], f"꼭 넣을 유형이 모자람(유형: 필요한 문제 수): {missing}")
    extra = set(by_id) - {w["id"] for w in spec["sets"]}
    if extra: err(chunk, f"명세에 없는 세트: {sorted(extra)}")


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    final = "--final" in sys.argv
    if not args:
        print(__doc__); sys.exit(2)
    total_sets = total_questions = 0
    longest = with_answer = 0
    for path in args:
        chunk = re.match(r"([asm]\d\d)", os.path.basename(path))
        chunk = chunk.group(1) if chunk else None
        try:
            items = load(path)
        except Exception as e:
            err(path, f"JSON을 읽지 못함: {e}"); continue
        if not isinstance(items, list):
            err(path, "파일은 세트 배열이어야 함"); continue
        ids = [i.get("id") for i in items if isinstance(i, dict)]
        for dup in {i for i in ids if ids.count(i) > 1}: err(dup, "id가 겹침")
        for item in items:
            check_set(item, chunk)
            if isinstance(item, dict) and isinstance(item.get("questions"), list):
                total_sets += 1
                for q in item["questions"]:
                    total_questions += 1
                    if isinstance(q, dict) and isinstance(q.get("choices"), list) and len(q["choices"]) == 4 and q.get("answer") in (0, 1, 2, 3) and q.get("skill") != "p7.insertion":
                        lengths = [len(str(c)) for c in q["choices"]]
                        with_answer += 1
                        if lengths[q["answer"]] == max(lengths) and lengths.count(max(lengths)) == 1: longest += 1
        if final and chunk: check_spec(chunk, items)
    if with_answer >= 8 and longest / with_answer > 0.42:
        warn("전체", f"정답이 가장 긴 보기인 문제가 {longest}/{with_answer}개. 길이로 정답이 드러나지 않게 오답 길이를 맞춘다")
    for w in warnings: print("경고", w)
    for e in errors: print("오류", e)
    print(f"세트 {total_sets}개, 문제 {total_questions}개, 오류 {len(errors)}개, 경고 {len(warnings)}개")
    sys.exit(1 if errors else 0)


main()
