#!/usr/bin/env python3
"""생성된 문제(build/part5/out/)의 보기 순서를 정해 shuffled.json을 만들고,
정답을 뺀 검증용 파일(blind/bNN.json)을 나눠 쓴다.

사용법: python3 -I Tools/part5/prepare.py [검증 묶음 수=5]

- 이미 앱에 들어간 문제(App/Resources/Part5Questions.json)는 보기 순서를 그대로 둔다.
  (기록에 고른 보기 번호가 남아 있어서, 순서가 바뀌면 지난 실전 결과가 틀리게 보인다.)
- 새 문제는 정답 위치가 A~D에 똑같이 나뉘게 정답 자리를 먼저 정하고 오답 순서만 섞는다.
- 문제 순서(연습 순서)는 기존 문제 뒤에 새 문제를 섞어서 붙인다.
- 검증용 파일에는 새 문제만 넣는다.
"""
import json, glob, os, random, sys, zlib, collections

TOOLS = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(TOOLS, "..", ".."))
DATA = os.path.join(ROOT, "build", "part5")
APP_JSON = os.path.join(ROOT, "App", "Resources", "Part5Questions.json")
groups = int(sys.argv[1]) if len(sys.argv) > 1 else 5

questions = []
for path in sorted(glob.glob(os.path.join(DATA, "out", "g*-p*.json"))):
    questions += json.load(open(path, encoding="utf-8"))

existing = {}
if os.path.exists(APP_JSON):
    existing = {q["id"]: q for q in json.load(open(APP_JSON, encoding="utf-8"))}

kept, fresh = [], []
for q in questions:
    old = existing.get(q["id"])
    if old and sorted(old["choices"]) == sorted(q["choices"]):
        item = dict(q)
        item["choices"] = list(old["choices"])
        order = [q["choices"].index(c) for c in old["choices"]]
        item["notes"] = [q["notes"][i] for i in order]
        item["answer"] = old["choices"].index(q["choices"][q["answer"]])
        kept.append(item)
    else:
        if old:
            print("보기가 바뀐 기존 문제 (새 순서로 섞음):", q["id"])
        fresh.append(q)

targets = [i % 4 for i in range(len(fresh))]
random.Random(4).shuffle(targets)
shuffled_fresh = []
for q, target in zip(fresh, targets):
    r = random.Random(zlib.crc32(q["id"].encode()))
    others = [i for i in range(4) if i != q["answer"]]
    r.shuffle(others)
    order = others[:target] + [q["answer"]] + others[target:]
    item = dict(q)
    item["choices"] = [q["choices"][i] for i in order]
    item["notes"] = [q["notes"][i] for i in order]
    item["answer"] = target
    shuffled_fresh.append(item)
random.Random(20261215).shuffle(shuffled_fresh)

position = {qid: i for i, qid in enumerate(existing)}
kept.sort(key=lambda q: position[q["id"]])
result = kept + shuffled_fresh
json.dump(result, open(os.path.join(DATA, "shuffled.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)

os.makedirs(os.path.join(DATA, "blind"), exist_ok=True)
for old in glob.glob(os.path.join(DATA, "blind", "b*.json")):
    os.remove(old)
size = -(-len(shuffled_fresh) // groups) if shuffled_fresh else 0
for g in range(groups):
    part = [{"id": q["id"], "sentence": q["sentence"], "choices": q["choices"]} for q in shuffled_fresh[g * size:(g + 1) * size]]
    if part:
        json.dump(part, open(os.path.join(DATA, "blind", f"b{g + 1:02d}.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)

print("기존 문제", len(kept), "새 문제", len(shuffled_fresh),
      "새 문제 정답 위치", sorted(collections.Counter(q["answer"] for q in shuffled_fresh).items()),
      "유형", dict(collections.Counter(q["type"] for q in shuffled_fresh)))
