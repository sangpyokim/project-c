#!/usr/bin/env python3
"""검증 결과 파일 형식 검사: python3 -I Tools/part5/check_verify.py NN  (blind/bNN.json과 verify/vNN-p*.json 비교)"""
import json, glob, os, sys
# 데이터(명세·생성 결과·검증 결과)는 git에 넣지 않는 build/part5/에 둔다.
HERE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build", "part5")
n = sys.argv[1]
blind = json.load(open(os.path.join(HERE, "blind", f"b{n}.json"), encoding="utf-8"))
want = [q["id"] for q in blind]
got, errors = [], []
for path in sorted(glob.glob(os.path.join(HERE, "verify", f"v{n}-p*.json"))):
    for v in json.load(open(path, encoding="utf-8")):
        got.append(v.get("id"))
        if set(v.keys()) != {"id", "answer", "ok", "issue"}: errors.append(f"{v.get('id')}: 키는 id, answer, ok, issue")
        if not (isinstance(v.get("answer"), int) and 0 <= v["answer"] <= 3): errors.append(f"{v.get('id')}: answer는 0~3")
        if not isinstance(v.get("ok"), bool): errors.append(f"{v.get('id')}: ok는 true/false")
        if not isinstance(v.get("issue"), str): errors.append(f"{v.get('id')}: issue는 문자열")
        if v.get("ok") is False and not v.get("issue"): errors.append(f"{v.get('id')}: ok=false면 issue에 이유")
missing = [i for i in want if i not in set(got)]
extra = [i for i in got if i not in set(want)]
dup = len(got) - len(set(got))
for e in errors: print("오류", e)
print(f"검증 {len(set(got))}/{len(want)}개, 빠짐 {len(missing)} {missing[:5]}, 남음 {len(extra)}, 중복 {dup}, 형식 오류 {len(errors)}")
sys.exit(1 if errors or missing or extra or dup else 0)
