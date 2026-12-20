#!/usr/bin/env python3
"""검증 결과 파일의 형식 검사.

사용법: python3 -I Tools/reading/check_verify.py <N>      # verify/vNN.json 을 blind/bNN.json 과 맞춰 본다
        python3 -I Tools/reading/check_verify.py guess    # verify/guess.json 을 blind/nopassage.json 과 맞춰 본다
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import *

if len(sys.argv) != 2:
    print(__doc__); sys.exit(2)
errors = []
if sys.argv[1] == "guess":
    want = [q["id"] for q in load(os.path.join(DATA, "blind", "nopassage.json"))]
    path = os.path.join(DATA, "verify", "guess.json")
    keys = {"id", "answer", "sure"}
else:
    number = int(sys.argv[1])
    want = [q["id"] for s in load(os.path.join(DATA, "blind", f"b{number:02d}.json")) for q in s["questions"]]
    path = os.path.join(DATA, "verify", f"v{number:02d}.json")
    keys = {"id", "answer", "ok", "issue", "quote"}
try:
    rows = load(path)
except Exception as e:
    print("오류", path, "를 읽지 못함:", e); sys.exit(1)
if not isinstance(rows, list):
    print("오류 파일은 배열이어야 함"); sys.exit(1)
for row in rows:
    rid = row.get("id", "?") if isinstance(row, dict) else "?"
    if not isinstance(row, dict) or set(row) != keys:
        errors.append(f"{rid}: 키는 {sorted(keys)}"); continue
    if row["answer"] not in (0, 1, 2, 3): errors.append(f"{rid}: answer는 0~3")
    if "sure" in keys and not isinstance(row["sure"], bool): errors.append(f"{rid}: sure는 true/false")
    if "ok" in keys:
        if not isinstance(row["ok"], bool): errors.append(f"{rid}: ok는 true/false")
        if not isinstance(row["issue"], str) or not isinstance(row["quote"], str): errors.append(f"{rid}: issue·quote는 문자열")
        elif row["ok"] is False and not row["issue"].strip(): errors.append(f"{rid}: ok=false면 issue에 이유를 적는다")
have = [r.get("id") for r in rows if isinstance(r, dict)]
missing = [i for i in want if i not in have]
extra = [i for i in have if i not in want]
if missing: errors.append(f"빠진 문제 {len(missing)}개: {' '.join(missing[:12])}")
if extra: errors.append(f"입력에 없는 문제: {' '.join(map(str, extra[:12]))}")
if len(have) != len(set(have)): errors.append("id가 겹침")
for e in errors: print("오류", e)
flagged = sum(1 for r in rows if isinstance(r, dict) and (r.get("ok") is False or r.get("sure") is True))
print(f"문제 {len(rows)}개 (입력 {len(want)}개), 오류 {len(errors)}개, " + ("sure=true" if "sure" in keys else "ok=false") + f" {flagged}개")
sys.exit(1 if errors else 0)
