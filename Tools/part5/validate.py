#!/usr/bin/env python3
"""Part 5 문제 파일 검사.

사용법: python3 -I Tools/part5/validate.py [--final] out/g03-p*.json
  --final : 묶음(gNN)마다 유형별 문제 수가 명세와 같은지, 어휘 단어를 다 썼는지도 확인한다.
오류가 있으면 종료 코드 1.
"""
import json, os, re, sys, collections

# 데이터(명세·생성 결과·검증 결과)는 git에 넣지 않는 build/part5/에 둔다.
HERE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build", "part5")
TYPES = {"vocab", "pos", "verb", "verbal", "pronoun", "prepconj", "relative", "comparison"}
REQUIRED = {"id", "type", "sentence", "choices", "answer", "ko", "explanation", "notes", "skill"}
SKILLS = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "skills.json"), encoding="utf-8"))
HANGUL = re.compile(r"[가-힣]")
BLANK = re.compile(r"(?<!-)-{7}(?!-)")
LETTER_REF = re.compile(r"\([A-Da-d]\)|(?<![A-Za-z])[A-D]\s*(번|보기|는|은|가|이)\b|보기\s*[A-D]|[①②③④]|첫\s*번째|두\s*번째|세\s*번째|네\s*번째|마지막\s*보기")

errors, warnings = [], []
def err(qid, msg): errors.append(f"{qid}: {msg}")
def warn(qid, msg): warnings.append(f"{qid}: {msg}")

def load_spec(chunk, cache={}):
    if chunk not in cache:
        path = os.path.join(HERE, "in", f"spec-{chunk}.json")
        cache[chunk] = json.load(open(path, encoding="utf-8")) if os.path.exists(path) else None
    return cache[chunk]

def norm(s):
    return re.sub(r"[^a-z]", "", s.lower())

def check(q, chunk_of_file):
    qid = q.get("id", "?") if isinstance(q, dict) else "?"
    if not isinstance(q, dict):
        err(qid, "객체가 아님"); return
    keys = set(q.keys())
    need = REQUIRED | ({"noteId"} if q.get("type") == "vocab" else set())
    if keys != need:
        err(qid, f"키가 다름: 빠짐 {sorted(need - keys)}, 남음 {sorted(keys - need)}")
    if not re.fullmatch(r"g\d\d-\d{3}", str(q.get("id", ""))):
        err(qid, "id 형식은 gNN-123")
    elif chunk_of_file and not q["id"].startswith(chunk_of_file + "-"):
        err(qid, f"id가 파일 묶음({chunk_of_file})과 다름")
    if q.get("type") not in TYPES:
        err(qid, f"type은 {sorted(TYPES)} 중 하나")
    elif q.get("skill") not in SKILLS[q["type"]]:
        err(qid, f"skill은 {', '.join(SKILLS[q['type']])} 중 하나 (Tools/part5/skills.json)")

    s = q.get("sentence")
    if not isinstance(s, str):
        err(qid, "sentence가 문자열이 아님")
    else:
        if len(BLANK.findall(s)) != 1 or s.count("-------") != 1:
            err(qid, "sentence에 빈칸 '-------'(대시 7개)이 정확히 하나 있어야 함")
        if HANGUL.search(s): err(qid, "sentence에 한글")
        n = len(s.split())
        if not 7 <= n <= 35: err(qid, f"sentence 단어 수 {n} (7~35)")
        if s != s.strip(): err(qid, "sentence 앞뒤 공백")
        if not s.rstrip().endswith((".", "?", "!", '."', '?"')): err(qid, "sentence가 문장 부호로 끝나지 않음")

    c = q.get("choices")
    if not (isinstance(c, list) and len(c) == 4 and all(isinstance(x, str) and x.strip() for x in c)):
        err(qid, "choices는 빈칸 없는 문자열 4개")
        c = None
    else:
        if len({x.strip().lower() for x in c}) != 4: err(qid, "choices에 같은 보기가 있음")
        for x in c:
            if x != x.strip(): err(qid, f"보기 앞뒤 공백: {x!r}")
            if HANGUL.search(x): err(qid, f"보기에 한글: {x}")
            if re.match(r"^\(?[A-Da-d][\).]\s", x): err(qid, f"보기에 (A) 같은 기호: {x}")
            if len(x) > 40: err(qid, f"보기가 너무 김: {x}")

    a = q.get("answer")
    if not (isinstance(a, int) and not isinstance(a, bool) and 0 <= a <= 3):
        err(qid, "answer는 0~3 정수"); a = None

    ko = q.get("ko")
    if not (isinstance(ko, str) and HANGUL.search(ko)): err(qid, "ko에 한국어 해석이 없음")
    elif "---" in ko: err(qid, "ko에 빈칸이 남아 있음 (정답을 넣은 해석이어야 함)")
    elif len(ko) > 220: err(qid, f"ko가 너무 김 ({len(ko)}자)")

    ex = q.get("explanation")
    if not (isinstance(ex, str) and HANGUL.search(ex)): err(qid, "explanation에 한국어 해설이 없음")
    else:
        if not 15 <= len(ex) <= 260: err(qid, f"explanation 길이 {len(ex)}자 (15~260)")
        m = LETTER_REF.search(ex)
        if m: err(qid, f"explanation이 보기 위치를 가리킴('{m.group(0)}'). 보기는 섞이므로 단어로 가리킬 것")

    notes = q.get("notes")
    if not (isinstance(notes, list) and len(notes) == 4 and all(isinstance(x, str) and HANGUL.search(x) for x in notes)):
        err(qid, "notes는 한국어가 들어간 문자열 4개 (choices와 같은 순서)")
    else:
        for x in notes:
            if len(x) > 40: err(qid, f"note가 너무 김(40자 이하): {x}")
            if LETTER_REF.search(x): err(qid, f"note가 보기 위치를 가리킴: {x}")

    if q.get("type") == "vocab" and chunk_of_file:
        spec = load_spec(chunk_of_file)
        words = {w["noteId"]: w["word"] for w in (spec or {}).get("vocabWords", [])}
        nid = q.get("noteId")
        if nid not in words:
            err(qid, f"noteId {nid}가 명세의 vocabWords에 없음")
        elif c and a is not None:
            word = words[nid].lower()
            ans = c[a].lower()
            if not ans.startswith(word[: max(3, min(len(word) - 2, 5))]):
                warn(qid, f"정답 '{c[a]}'가 지정 단어 '{words[nid]}'와 달라 보임")
    if c and a is not None and isinstance(s, str):
        rest = BLANK.sub(" ", s).lower()
        if re.search(r"\b" + re.escape(c[a].lower()) + r"\b", rest):
            warn(qid, f"정답 '{c[a]}'가 문장의 다른 곳에도 있음")

def main():
    args = sys.argv[1:]
    final = "--final" in args
    files = [x for x in args if x != "--final"]
    if not files:
        print(__doc__); sys.exit(2)
    seen_ids, seen_sent = {}, {}
    per_chunk = collections.defaultdict(list)
    for f in files:
        m = re.search(r"(g\d\d)-p\d+\.json$", f)
        chunk = m.group(1) if m else None
        try:
            data = json.load(open(f, encoding="utf-8"))
        except Exception as e:
            err(f, f"JSON을 읽을 수 없음: {e}"); continue
        if not isinstance(data, list):
            err(f, "파일은 문제 배열이어야 함"); continue
        if len(data) > 40: err(f, f"파일 하나에 {len(data)}개 (40개 이하)")
        for q in data:
            check(q, chunk)
            if isinstance(q, dict):
                qid = q.get("id")
                if qid in seen_ids: err(qid, f"id 중복 ({seen_ids[qid]})")
                seen_ids[qid] = f
                key = norm(q.get("sentence", ""))
                if key and key in seen_sent: err(qid, f"같은 문장이 이미 있음 ({seen_sent[key]})")
                seen_sent[key] = qid
                if chunk: per_chunk[chunk].append(q)
    if final:
        for chunk, qs in sorted(per_chunk.items()):
            spec = load_spec(chunk)
            if not spec: continue
            got = collections.Counter(q.get("type") for q in qs)
            for t, n in spec["counts"].items():
                if got.get(t, 0) != n: err(chunk, f"{t} {got.get(t, 0)}개 (명세 {n}개)")
            used = collections.Counter(q.get("noteId") for q in qs if q.get("type") == "vocab")
            dup = [k for k, v in used.items() if v > 1]
            if dup: err(chunk, f"같은 어휘 단어를 두 번 씀: {dup[:5]}")
            missing = [w["word"] for w in spec["vocabWords"] if w["noteId"] not in used]
            if missing: err(chunk, f"안 쓴 어휘 단어 {len(missing)}개: {missing[:8]}")
    total = len(seen_ids)
    for w in warnings: print("경고", w)
    for e in errors: print("오류", e)
    print(f"문제 {total}개, 오류 {len(errors)}개, 경고 {len(warnings)}개")
    sys.exit(1 if errors else 0)

if __name__ == "__main__":
    main()
