#!/usr/bin/env python3
"""Part 6·7 지문 묶음의 명세(build/reading/in/spec-<묶음>.json)를 만든다.

사용법: python3 -I Tools/reading/make_specs.py [--part6 N] [--single N] [--multi N]
  --part6 N  : Part 6 묶음 N개 (a01…, 묶음마다 지문 10개 = 40문제)
  --single N : Part 7 단일 지문 묶음 N개 (s01…, 묶음마다 5세트. 홀수 묶음 12문제 + 짝수 묶음 17문제 = 시험 1회분 29문제)
  --multi N  : Part 7 복수 지문 묶음 N개 (m01…, 묶음마다 이중 2세트 + 삼중 3세트 = 시험 1회분 25문제)
  묶음 번호는 이미 있는 명세와 앱에 들어간 세트 다음부터 매긴다.
"""
import glob, os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import *

THEMES = [
    "인사·채용·교육 (hiring, onboarding, training, promotions)",
    "마케팅·영업·광고 (campaigns, product launches, market research)",
    "물류·배송·구매 (shipping, inventory, suppliers, purchase orders)",
    "재무·회계 (budgets, invoices, expense reports, audits)",
    "호텔·여행·항공 (reservations, itineraries, conferences, tourism)",
    "제조·공장·품질 (production lines, safety inspections, equipment)",
    "IT·사무기기·소프트웨어 (software updates, technical support, devices)",
    "부동산·시설·건설 (renovations, leases, building maintenance)",
    "행사·지역 사회 (workshops, award ceremonies, libraries, museums, festivals)",
    "고객 서비스·소매·식당 (complaints, refunds, stores, restaurants, catering)",
]

PART6_KINDS = ["email", "notice", "email", "article", "advertisement", "memo", "email", "letter", "notice", "information"]
PART6_SKILLS = [
    ["p6.form", "p6.vocab", "p6.vocab"], ["p6.form", "p6.tense", "p6.vocab"], ["p6.form", "p6.connector", "p6.vocab"],
    ["p6.form", "p6.vocab", "p6.vocab"], ["p6.form", "p6.tense", "p6.vocab"], ["p6.form", "p6.connector", "p6.vocab"],
    ["p6.form", "p6.vocab", "p6.tense"], ["p6.form", "p6.vocab", "p6.connector"], ["p6.form", "p6.vocab", "p6.vocab"],
    ["p6.form", "p6.tense", "p6.connector"],
]

def single_sets(number):
    rotate = (number - 1) // 2
    if number % 2 == 1:
        return [
            (["chat"], 2, ["p7.intent"], "문자 메시지: 두 사람, 메시지 5~8개"),
            (["form"], 2, ["p7.detail"], "양식: 영수증·주문서·쿠폰·일정표·초대장 중 하나 (table이나 fields 블록)"),
            (["notice"], 2, ["p7.purpose"], ""),
            (["advertisement"], 2, ["p7.notTrue"], ""),
            (["email"], 3, ["p7.purpose", "p7.inference"], ""),
        ]
    return [
        (["webpage"], 3, ["p7.notTrue", "p7.detail"], ""),
        ([["memo", "letter", "information"][rotate % 3]], 3, ["p7.synonym"], ""),
        (["article"], 4, ["p7.insertion", "p7.inference"], "기사: 문장 위치 문제 하나 ([1]~[4] 표시)"),
        (["chat"], 4, ["p7.intent", "p7.purpose"], "온라인 채팅: 세 사람 이상, 메시지 8~12개"),
        ([["letter", "email", "review"][rotate % 3]], 4, ["p7.notTrue", "p7.synonym"], ""),
    ]

DOUBLES = [["advertisement", "email"], ["article", "letter"], ["notice", "email"], ["webpage", "review"], ["email", "email"], ["form", "email"]]
TRIPLES = [["advertisement", "form", "email"], ["webpage", "email", "review"], ["notice", "form", "email"],
           ["article", "email", "information"], ["email", "form", "email"], ["webpage", "form", "review"]]

def multi_sets(number):
    k = number - 1
    sets = []
    for j in range(2):
        must = ["p7.crossRef"] + (["p7.synonym"] if j == 0 else ["p7.inference"])
        sets.append((DOUBLES[(2 * k + j) % len(DOUBLES)], 5, must, "이중 지문: 연계 문제 1~2개"))
    for j in range(3):
        must = ["p7.crossRef", "p7.crossRef"] + (["p7.synonym"] if j == 1 else [])
        sets.append((TRIPLES[(3 * k + j) % len(TRIPLES)], 5, must, "삼중 지문: 연계 문제 2개 (서로 다른 지문 짝)"))
    return sets

def existing(prefix):
    numbers = set()
    for path in glob.glob(os.path.join(DATA, "in", f"spec-{prefix}*.json")):
        numbers.add(int(re.search(r"spec-[asm](\d+)", path).group(1)))
    if os.path.exists(APP_JSON):
        for item in load(APP_JSON):
            if item["id"].startswith(prefix): numbers.add(int(item["id"][1:3]))
    return max(numbers, default=0)

def option(name):
    return int(sys.argv[sys.argv.index(name) + 1]) if name in sys.argv else 0

counts = {"a": option("--part6"), "s": option("--single"), "m": option("--multi")}
if not any(counts.values()):
    print(__doc__); sys.exit(2)
for prefix, count in counts.items():
    start = existing(prefix) + 1
    for number in range(start, start + count):
        chunk = f"{prefix}{number:02d}"
        if prefix == "a":
            sets = [{"id": f"{chunk}-{i + 1:02d}", "kinds": [PART6_KINDS[i]], "questions": 4, "skills": PART6_SKILLS[i] + ["p6.sentence"]}
                    for i in range(10)]
            spec = {"chunk": chunk, "part": 6, "theme": THEMES[(number * 3) % len(THEMES)], "sets": sets}
        else:
            rows = single_sets(number) if prefix == "s" else multi_sets(number)
            sets = []
            for i, (kinds, questions, must, note) in enumerate(rows):
                entry = {"id": f"{chunk}-{i + 1:02d}", "kinds": kinds, "questions": questions, "must": must}
                if note: entry["note"] = note
                sets.append(entry)
            offset = number * 2 + (5 if prefix == "m" else 0)
            spec = {"chunk": chunk, "part": 7, "themes": [THEMES[(offset + i * 3) % len(THEMES)] for i in range(len(sets))], "sets": sets}
        dump(spec, os.path.join(DATA, "in", f"spec-{chunk}.json"))
        print("명세", chunk, len(spec["sets"]), "세트", sum(s["questions"] for s in spec["sets"]), "문제")
