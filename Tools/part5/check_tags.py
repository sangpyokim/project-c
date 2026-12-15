#!/usr/bin/env python3
"""세부 유형 결과 검사: python3 -I Tools/part5/check_tags.py NN
build/part5/tag/in-tNN.json과 out-tNN-p*.json을 비교한다 (id가 다 있는지, skill이 그 유형의 세부 유형인지)."""
import json, glob, os, sys
TOOLS = os.path.dirname(os.path.abspath(__file__))
TAG = os.path.join(TOOLS, "..", "..", "build", "part5", "tag")
skills = json.load(open(os.path.join(TOOLS, "skills.json"), encoding="utf-8"))
n = sys.argv[1]
items = {q["id"]: q for q in json.load(open(os.path.join(TAG, f"in-t{n}.json"), encoding="utf-8"))}
got, errors = {}, []
for path in sorted(glob.glob(os.path.join(TAG, f"out-t{n}-p*.json"))):
    for t in json.load(open(path, encoding="utf-8")):
        qid = t.get("id")
        if set(t.keys()) != {"id", "skill"}: errors.append(f"{qid}: 키는 id, skill")
        if qid not in items: errors.append(f"{qid}: 입력에 없는 id"); continue
        if qid in got: errors.append(f"{qid}: 중복")
        allowed = skills[items[qid]["type"]]
        if t.get("skill") not in allowed: errors.append(f"{qid}: {t.get('skill')}는 {items[qid]['type']}의 세부 유형이 아님 ({', '.join(allowed)})")
        got[qid] = t.get("skill")
missing = [i for i in items if i not in got]
for e in errors: print("오류", e)
print(f"분류 {len(got)}/{len(items)}개, 빠짐 {len(missing)} {missing[:5]}, 오류 {len(errors)}")
sys.exit(1 if errors or missing else 0)
