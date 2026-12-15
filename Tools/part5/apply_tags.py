#!/usr/bin/env python3
"""세부 유형 분류 결과(build/part5/tag/out-t*-p*.json)를 App/Resources/Part5Questions.json의 "skill"에 넣는다.
나머지 내용과 순서는 그대로 둔다.  사용법: python3 -I Tools/part5/apply_tags.py"""
import json, glob, os, collections
TOOLS = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(TOOLS, "..", ".."))
APP_JSON = os.path.join(ROOT, "App", "Resources", "Part5Questions.json")
skills = json.load(open(os.path.join(TOOLS, "skills.json"), encoding="utf-8"))
tags = {}
for path in sorted(glob.glob(os.path.join(ROOT, "build", "part5", "tag", "out-t*-p*.json"))):
    for t in json.load(open(path, encoding="utf-8")):
        tags[t["id"]] = t["skill"]
questions = json.load(open(APP_JSON, encoding="utf-8"))
missing = 0
for q in questions:
    skill = tags.get(q["id"], q.get("skill"))
    if skill is None:
        missing += 1
        continue
    assert skill in skills[q["type"]], (q["id"], skill)
    q["skill"] = skill
with open(APP_JSON, "w", encoding="utf-8") as f:
    json.dump(questions, f, ensure_ascii=False, separators=(",", ":"))
print("세부 유형", len(questions) - missing, "/", len(questions), dict(sorted(collections.Counter(q.get("skill") for q in questions if q.get("skill")).items())))
