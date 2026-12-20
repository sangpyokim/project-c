#!/usr/bin/env python3
"""생성된 세트(build/reading/out/)의 보기 순서를 정해 shuffled.json을 만들고,
정답을 뺀 검증용 파일(blind/bNN.json)을 나눠 쓴다.

사용법: python3 -I Tools/reading/prepare.py [Part 6 검증 묶음 수=2] [Part 7 검증 묶음 수=3]

- 이미 앱에 들어간 세트(App/Resources/ReadingSets.json)는 건드리지 않는다(검증 파일에도 넣지 않는다).
  기록에 고른 보기 번호가 남아 있어서 보기 순서가 바뀌면 지난 결과가 틀리게 보인다.
- 새 세트는 정답 위치가 A~D에 고르게 나뉘게 정답 자리를 먼저 정하고 오답 순서만 섞는다.
  문장 위치 문제([1]~[4])는 섞지 않는다.
- 검증 파일에는 지문(해석 없이)과 질문·보기만 넣는다. Part 6과 Part 7은 파일을 나눈다.
"""
import glob, os, random, sys, zlib, collections
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import *

groups = {6: int(sys.argv[1]) if len(sys.argv) > 1 else 2, 7: int(sys.argv[2]) if len(sys.argv) > 2 else 3}

existing = {s["id"] for s in load(APP_JSON)} if os.path.exists(APP_JSON) else set()
# 지난번 검증에서 세트째 뺀 것도 다시 넣지 않는다 (다시 판단하려면 build/reading/rejected.json에서 그 줄을 지운다).
rejected_path = os.path.join(DATA, "rejected.json")
if os.path.exists(rejected_path):
    existing |= {r["id"] for r in load(rejected_path) if "-q" not in r["id"]}
fresh = []
for path in sorted(glob.glob(os.path.join(DATA, "out", "[asm][0-9][0-9].json"))):
    fresh += [s for s in load(path) if s["id"] not in existing]

movable = [(s, q) for s in fresh for q in s["questions"] if q["skill"] != "p7.insertion"]
targets = [i % 4 for i in range(len(movable))]
random.Random(7).shuffle(targets)
for (item, q), target in zip(movable, targets):
    r = random.Random(zlib.crc32((item["id"] + str(item["questions"].index(q))).encode()))
    others = [i for i in range(4) if i != q["answer"]]
    r.shuffle(others)
    order = others[:target] + [q["answer"]] + others[target:]
    q["choices"] = [q["choices"][i] for i in order]
    q["choicesKo"] = [q["choicesKo"][i] for i in order]
    q["answer"] = target
dump(fresh, os.path.join(DATA, "shuffled.json"))


def blind_passage(passage):
    blocks = []
    for block in passage["blocks"]:
        block = {k: v for k, v in block.items() if k != "ko"}
        if block["type"] == "chat":
            block["messages"] = [{k: v for k, v in m.items() if k != "ko"} for m in block["messages"]]
        blocks.append(block)
    return {"kind": passage["kind"], "blocks": blocks}


os.makedirs(os.path.join(DATA, "blind"), exist_ok=True)
for old in glob.glob(os.path.join(DATA, "blind", "b*.json")):
    os.remove(old)
number = 0
for part in (6, 7):
    sets = [s for s in fresh if s["part"] == part]
    if sets and groups[part] < 1:
        sys.exit(f"Part {part} 새 세트가 {len(sets)}개 있는데 검증 묶음 수가 0입니다.")
    random.Random(20261221 + part).shuffle(sets)
    size = -(-len(sets) // groups[part]) if sets else 0
    for g in range(groups[part]):
        chunk = sets[g * size:(g + 1) * size]
        if not chunk: continue
        number += 1
        blind = []
        for item in chunk:
            questions = []
            for n, q in enumerate(item["questions"], 1):
                entry = {"id": f"{item['id']}-q{n}", "choices": q["choices"]}
                if part == 6: entry["blank"] = q["blank"]
                else: entry["stem"] = q["stem"]
                questions.append(entry)
            blind.append({"id": item["id"], "part": part, "passages": [blind_passage(p) for p in item["passages"]], "questions": questions})
        dump(blind, os.path.join(DATA, "blind", f"b{number:02d}.json"))
        print(f"검증 묶음 b{number:02d}: Part {part} 세트 {len(blind)}개, 문제 {sum(len(s['questions']) for s in blind)}개")

# 지문 없이 질문과 보기만 보고도 풀리는지 보는 파일 (Part 7, 문장 위치 문제는 뺀다)
guess = [{"id": f"{s['id']}-q{n}", "stem": q["stem"], "choices": q["choices"]}
         for s in fresh if s["part"] == 7 for n, q in enumerate(s["questions"], 1) if q["skill"] != "p7.insertion"]
random.Random(11).shuffle(guess)
dump(guess, os.path.join(DATA, "blind", "nopassage.json"))
print("지문 없이 풀어 볼 문제", len(guess))

print("앱에 있거나 이미 뺀 세트", len(existing), "새 세트", len(fresh),
      "새 문제 정답 위치", sorted(collections.Counter(q["answer"] for s in fresh for q in s["questions"]).items()))
