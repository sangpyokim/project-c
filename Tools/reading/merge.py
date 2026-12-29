#!/usr/bin/env python3
"""검증을 통과한 세트를 앱 형식으로 바꿔 App/Resources/ReadingSets.json에 합친다.

통과 = 정답을 모르는 검증 에이전트의 답이 정답과 같고 문제 제기(ok=false)가 없으며,
       (Part 7) 지문 없이 풀어 본 에이전트가 "확실하다"며 맞히지 않았다.
- Part 7: 통과 못 한 문제만 빼고, 남은 문제가 2개 이상이면 세트를 넣는다.
- Part 6: 빈칸 하나라도 통과 못 하면 세트를 뺀다(빈칸을 지울 수 없어서).
- build/reading/fixes.json(있으면): {"id": 문제 id, "accept": true} 는 검증 결과와 상관없이 넣고,
  {"id": 문제 id 또는 세트 id, "drop": true, "reason": …} 는 뺀다.
뺀 것은 build/reading/rejected.json에 이유와 함께 남긴다. 이미 앱에 있는 세트는 그대로 둔다.

앱 형식: 블록마다 {"type", "units": [{"text"|"cells", "ko", "speaker", "time"}], "columns"},
        문제마다 id를 붙이고 evidence는 인용 대신 {"p", "b", "u"}(지문·블록·단위 번호, 0부터).

사용법: python3 -I Tools/reading/merge.py [--allow-unverified]
"""
import glob, os, random, re, sys, collections
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import *

allow = "--allow-unverified" in sys.argv
fresh = load(os.path.join(DATA, "shuffled.json"))
verdicts = {}
for path in sorted(glob.glob(os.path.join(DATA, "verify", "v[0-9]*.json"))):
    for v in load(path): verdicts[v["id"]] = v
guesses = {}
guess_path = os.path.join(DATA, "verify", "guess.json")
if os.path.exists(guess_path):
    guesses = {g["id"]: g for g in load(guess_path)}
fixes = {}
fix_path = os.path.join(DATA, "fixes.json")
if os.path.exists(fix_path):
    fixes = {f["id"]: f for f in load(fix_path)}

rejected, other_evidence, location_left = [], [], []
KO_COUNT = r"(\d+|첫|둘|두|셋|세|넷|네|다섯|여섯|일곱|여덟|아홉|열)\s*(번)?(째)?"
KO_LINE = KO_COUNT + r"\s*(문단|단락)(의)?\s*(" + KO_COUNT + r"\s*(줄|행))?(의|에 있는|에 나오는|에서)?\s*"


def judge(item, n, q):
    """문제 하나를 넣을지. 넣으면 None, 빼면 이유."""
    qid = f"{item['id']}-q{n}"
    fix = fixes.get(qid, {})
    if fix.get("drop"): return "직접 뺌: " + fix.get("reason", "")
    if fix.get("accept"): return None
    v = verdicts.get(qid)
    if v is None: return None if allow else "검증 안 됨"
    if v.get("answer") != q["answer"]: return "검증 답 다름"
    if not v.get("ok", False): return "문제 제기"
    g = guesses.get(qid)
    if g and g.get("sure") and g.get("answer") == q["answer"]: return "지문 없이 풀림"
    quote = (v.get("quote") or "").strip()
    if quote and item["part"] == 7:
        keys = {resolve(item, e["passage"], e["quote"]) for e in q["evidence"]}
        found = {resolve(item, p, quote) for p in range(1, len(item["passages"]) + 1)} - {None}
        if found and not (found & keys): other_evidence.append(qid)
    return None


def convert(item, keep):
    passages = []
    for passage in item["passages"]:
        blocks = []
        for block in passage["blocks"]:
            out = {"type": block["type"], "units": units(block)}
            if block["type"] == "table" and block.get("columns"): out["columns"] = block["columns"]
            blocks.append(out)
        passages.append({"kind": passage["kind"], "blocks": blocks})
    questions = []
    for n, q in enumerate(item["questions"], 1):
        if n not in keep: continue
        out = {"id": f"{item['id']}-q{n}", "skill": q["skill"]}
        if item["part"] == 6: out["blank"] = q["blank"]
        else:
            stem, stem_ko = q["stem"], q["stemKo"]
            if q["skill"] == "p7.synonym":
                # "in paragraph 2, line 3"은 휴대폰 화면의 줄과 맞지 않는다. 앱이 지문에서 그 단어를 표시해 주므로 위치는 뺀다.
                stem = re.sub(r",?\s+in paragraph \d+(,\s*line \d+)?,?", "", stem)
                stem_ko = re.sub(KO_LINE, "", stem_ko)
                if re.search(r"\bline \d|paragraph \d|문단|줄의|행의", stem + stem_ko): location_left.append(out["id"])
            out.update(stem=stem, stemKo=stem_ko)
        out.update(choices=q["choices"], choicesKo=q["choicesKo"], answer=q["answer"], explanation=q["explanation"])
        refs = []
        for e in q["evidence"]:
            ref = resolve(item, e["passage"], e["quote"])
            if ref and ref not in refs: refs.append(ref)
        out["evidence"] = [{"p": p, "b": b, "u": u} for p, b, u in refs]
        if q.get("paraphrases"): out["paraphrases"] = q["paraphrases"]
        questions.append(out)
    result = {"id": item["id"], "part": item["part"], "passages": passages, "questions": questions}
    if item.get("advanced") is True:
        result["advanced"] = True
    return result


passed = []
for item in fresh:
    if fixes.get(item["id"], {}).get("drop"):
        rejected.append({"id": item["id"], "reason": "직접 뺌: " + fixes[item["id"]].get("reason", "")}); continue
    keep = set()
    for n, q in enumerate(item["questions"], 1):
        reason = judge(item, n, q)
        if reason is None: keep.add(n)
        else: rejected.append({"id": f"{item['id']}-q{n}", "reason": reason, "verifier": verdicts.get(f"{item['id']}-q{n}"),
                               "guess": guesses.get(f"{item['id']}-q{n}"), "question": q})
    if item["part"] == 6 and len(keep) < 4:
        rejected.append({"id": item["id"], "reason": "Part 6 세트: 통과 못 한 빈칸이 있어 세트를 뺌"}); continue
    if len(keep) < 2:
        rejected.append({"id": item["id"], "reason": "남은 문제가 2개 미만이라 세트를 뺌"}); continue
    passed.append(convert(item, keep))

# 연습 순서: Part 6은 섞고, Part 7은 단일 지문 두 세트마다 복수 지문 한 세트를 끼운다.
part6 = [s for s in passed if s["part"] == 6]
singles = [s for s in passed if s["part"] == 7 and len(s["passages"]) == 1]
multis = [s for s in passed if s["part"] == 7 and len(s["passages"]) > 1]
for group, seed in ((part6, 61), (singles, 71), (multis, 72)):
    random.Random(seed).shuffle(group)
part7 = []
while singles or multis:
    part7 += singles[:2]; singles = singles[2:]
    part7 += multis[:1]; multis = multis[1:]

# 이미 앱에 있는 세트를 이번에 다시 판단했으면(merge.py를 다시 돌린 경우) 그 자리에서 바꾸거나 빼고, 새 세트는 뒤에 붙인다.
existing = load(APP_JSON) if os.path.exists(APP_JSON) else []
judged = {s["id"] for s in fresh}
by_id = {s["id"]: s for s in part6 + part7}
result = [by_id.pop(s["id"]) if s["id"] in by_id else s for s in existing if s["id"] in by_id or s["id"] not in judged]
result += [s for s in part6 + part7 if s["id"] in by_id]
dump(result, APP_JSON, compact=True)
# 지난번에 뺀 것은 남겨 두고(이번에 다시 판단한 세트의 것만 바꾼다) 이번에 뺀 것을 더한다.
rejected_path = os.path.join(DATA, "rejected.json")
judged = {s["id"] for s in fresh}
earlier = [r for r in (load(rejected_path) if os.path.exists(rejected_path) else []) if r["id"].rsplit("-q", 1)[0] not in judged]
dump(earlier + rejected, rejected_path)

questions = [(s, q) for s in result for q in s["questions"]]
print("앱 세트", len(result), "(이번에 넣은 세트", len(part6) + len(part7), ") 문제", len(questions), "뺀 것", len(rejected),
      dict(collections.Counter(r["reason"].split(":")[0] for r in rejected)))
for part in (6, 7):
    sets = [s for s in result if s["part"] == part]
    print(f"Part {part}: 세트 {len(sets)}, 문제 {sum(len(s['questions']) for s in sets)},",
          "지문 수", dict(sorted(collections.Counter(len(s["passages"]) for s in sets).items())),
          "문제 수", dict(sorted(collections.Counter(len(s["questions"]) for s in sets).items())))
print("유형", dict(sorted(collections.Counter(q["skill"] for _, q in questions).items())))
print("정답 위치", sorted(collections.Counter(q["answer"] for _, q in questions).items()),
      "근거 없는 문제", sum(1 for _, q in questions if not q["evidence"]),
      "파일", os.path.getsize(APP_JSON) // 1024, "KB")
if location_left:
    print("동의어 문제 질문에 위치 표현이 남음(확인해 볼 것):", " ".join(location_left))
if other_evidence:
    print("검증자가 다른 문장을 근거로 든 문제(확인해 볼 것):", " ".join(other_evidence))
