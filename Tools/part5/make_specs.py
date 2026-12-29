#!/usr/bin/env python3
"""새 문제 묶음의 명세(build/part5/in/spec-gNN.json)를 만든다.

사용법: python3 -I Tools/part5/make_specs.py <묶음 수> [--seed N]
  묶음 번호는 이미 있는 묶음(build/part5/in, 앱 문제 id) 다음부터 매긴다.
  묶음마다 160문제(어휘 64 · 품사 40 · 동사 14 · 준동사 10 · 대명사 8 · 전치사·접속사 14 · 관계사 5 · 비교 5).
  어휘 정답 단어는 단어장 노트 중 아직 문제에 안 쓴 단어에서 고른다.
  (뜻은 build/enrich/words.json이 있으면 거기서, 없으면 단어만 넣는다.)
"""
import json, glob, os, re, random, sys

TOOLS = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(TOOLS, "..", ".."))
DATA = os.path.join(ROOT, "build", "part5")
APP_JSON = os.path.join(ROOT, "App", "Resources", "Part5Questions.json")
EXTRAS = os.path.join(ROOT, "App", "Resources", "NoteExtras.json")
WORDS = os.path.join(ROOT, "build", "enrich", "words.json")

MIX = {"vocab": 64, "pos": 40, "verb": 14, "verbal": 10, "pronoun": 8, "prepconj": 14, "relative": 5, "comparison": 5}
THEMES = [
    "인사·채용·교육 (hiring, onboarding, training, promotions, performance reviews)",
    "마케팅·영업·광고 (campaigns, sales targets, market research, advertising)",
    "물류·배송·구매 (shipping, inventory, suppliers, purchase orders, warehouses)",
    "재무·회계·투자 (budgets, invoices, quarterly earnings, audits, loans)",
    "호텔·여행·항공 (reservations, flights, itineraries, conferences abroad, tourism)",
    "제조·공장·품질 (production lines, safety inspections, quality control, equipment)",
    "IT·사무기기·소프트웨어 (software updates, technical support, data security, devices)",
    "부동산·시설·건설 (renovations, leases, construction projects, building maintenance)",
    "행사·회의·지역 사회 (conferences, workshops, award ceremonies, community events, libraries, museums)",
    "고객 서비스·소매·식당 (customer complaints, refunds, retail stores, restaurants, catering)",
]

args = sys.argv[1:]
if not args:
    print(__doc__); sys.exit(2)
count = int(args[0])
seed = int(args[args.index("--seed") + 1]) if "--seed" in args else random.randrange(1 << 30)

chunks = set()
for path in glob.glob(os.path.join(DATA, "in", "spec-g*.json")):
    chunks.add(int(re.search(r"spec-g(\d+)", path).group(1)))
used = set()
if os.path.exists(APP_JSON):
    for q in json.load(open(APP_JSON, encoding="utf-8")):
        chunks.add(int(q["id"][1:3]))
        if q.get("noteId"): used.add(q["noteId"])
for path in glob.glob(os.path.join(DATA, "in", "spec-g*.json")):
    used |= {w["noteId"] for w in json.load(open(path, encoding="utf-8"))["vocabWords"]}
# 전접부 확장판의 고정 ID(g91~g94)는 일반 생성 묶음과 별도로 관리한다.
reserved = set(range(91, 95))
start = max(chunks - reserved, default=0) + 1
numbers = [n for n in range(start, 100) if n not in reserved]
if count > len(numbers):
    sys.exit("묶음 번호는 g99까지만 쓸 수 있습니다.")

if os.path.exists(WORDS):
    words = [{"noteId": w["id"], "word": w["word"], "meaning": w["meaning"]} for w in json.load(open(WORDS, encoding="utf-8"))]
else:
    words = [{"noteId": w["id"], "word": w["word"], "meaning": ""} for w in json.load(open(EXTRAS, encoding="utf-8"))]
pool = [w for w in words
        if w["noteId"] not in used and re.fullmatch(r"[a-z]+", w["word"]) and len(w["word"]) >= 4
        and not w["meaning"].startswith(("phr", "prep", "conj"))]
r = random.Random(seed)
r.shuffle(pool)
need = MIX["vocab"] * count
if len(pool) < need:
    sys.exit(f"안 쓴 단어가 {len(pool)}개라 {count}묶음({need}개)에 모자랍니다.")

os.makedirs(os.path.join(DATA, "in"), exist_ok=True)
for k in range(count):
    number = numbers[k]
    chunk = f"g{number:02d}"
    spec = {"chunk": chunk, "theme": THEMES[(number - 1) % len(THEMES)], "counts": MIX,
            "vocabWords": pool[k * MIX["vocab"]:(k + 1) * MIX["vocab"]]}
    json.dump(spec, open(os.path.join(DATA, "in", f"spec-{chunk}.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print("명세", chunk, spec["theme"].split(" (")[0])
print(f"seed {seed}, 남은 단어 {len(pool) - need}개")
