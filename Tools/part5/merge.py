#!/usr/bin/env python3
"""검증을 통과한 문제를 App/Resources/Part5Questions.json에 합친다.

통과 = 정답을 모르는 검증 에이전트의 답이 정답과 같고, 문제 제기(ok=false)가 없음.
통과 못 한 문제는 build/part5/rejected.json에 이유와 함께 남기고 앱 파일에서도 뺀다.
build/part5/fixes.json(있으면)에 넣은 문제는 검증 결과와 상관없이 그 내용으로 넣고,
{"id": …, "drop": true, "reason": …}는 뺀다.

앱 파일에만 있고 이번 shuffled.json에 없는 문제(지난번에 만든 문제)는 그대로 둔다.

사용법: python3 -I Tools/part5/merge.py [--allow-unverified]
"""
import json, glob, os, re, sys, collections

TOOLS = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(TOOLS, "..", ".."))
DATA = os.path.join(ROOT, "build", "part5")
APP_JSON = os.path.join(ROOT, "App", "Resources", "Part5Questions.json")
allow = "--allow-unverified" in sys.argv

questions = json.load(open(os.path.join(DATA, "shuffled.json"), encoding="utf-8"))
verdicts = {}
for path in sorted(glob.glob(os.path.join(DATA, "verify", "v*.json"))):
    for v in json.load(open(path, encoding="utf-8")):
        verdicts[v["id"]] = v
fixes = {}
fix_path = os.path.join(DATA, "fixes.json")
if os.path.exists(fix_path):
    fixes = {q["id"]: q for q in json.load(open(fix_path, encoding="utf-8"))}

def tidy(q):
    q = dict(q)
    # 빈칸 바로 뒤 문장 부호 앞 공백을 없앤다 ("------- ," → "-------,")
    q["sentence"] = re.sub(r"------- ([,.;:?!])", r"-------\1", q["sentence"])
    return q

passed, rejected = {}, []
for q in questions:
    fix = fixes.get(q["id"])
    if fix is not None:
        if fix.get("drop"):
            rejected.append({"id": q["id"], "reason": "직접 뺌: " + fix.get("reason", "")})
        else:
            passed[q["id"]] = tidy(fix)
        continue
    v = verdicts.get(q["id"])
    if v is None:
        if allow:
            passed[q["id"]] = tidy(q)
        else:
            rejected.append({"id": q["id"], "reason": "검증 안 됨"})
        continue
    if v.get("answer") == q["answer"] and v.get("ok", False):
        passed[q["id"]] = tidy(q)
    else:
        reason = "검증 답 다름" if v.get("answer") != q["answer"] else "문제 제기"
        rejected.append({"id": q["id"], "reason": reason, "verifier": v, "question": q})

rejected_ids = {r["id"] for r in rejected}
existing = json.load(open(APP_JSON, encoding="utf-8")) if os.path.exists(APP_JSON) else []
result = []
for q in existing:
    if q["id"] in rejected_ids:
        continue
    fresh = passed.pop(q["id"], None)
    if fresh is None:
        result.append(q)
    else:
        # 나중에 붙인 세부 유형(skill)은 생성 파일에 없을 수 있으니 앱 파일 쪽 값을 남긴다.
        if "skill" not in fresh and "skill" in q:
            fresh = dict(fresh, skill=q["skill"])
        result.append(fresh)
order = [q["id"] for q in questions]
result += [passed[i] for i in order if i in passed]

keys = ["id", "type", "sentence", "choices", "answer", "ko", "explanation", "notes", "noteId", "skill"]
compact = [{k: q[k] for k in keys if k in q} for q in result]
os.makedirs(os.path.dirname(APP_JSON), exist_ok=True)
with open(APP_JSON, "w", encoding="utf-8") as f:
    json.dump(compact, f, ensure_ascii=False, separators=(",", ":"))
json.dump(rejected, open(os.path.join(DATA, "rejected.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
print("앱 문제", len(compact), "뺀 문제", len(rejected), dict(collections.Counter(r["reason"].split(":")[0] for r in rejected)))
print("유형", dict(collections.Counter(q["type"] for q in compact)),
      "정답 위치", sorted(collections.Counter(q["answer"] for q in compact).items()),
      "파일", os.path.getsize(APP_JSON) // 1024, "KB")
