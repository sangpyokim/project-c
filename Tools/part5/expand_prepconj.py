#!/usr/bin/env python3
"""전접부 확장판을 검사한다. --apply로 적용하거나 --output PATH로 사본을 만든다.

python3 -I Tools/part5/expand_prepconj.py [--apply | --output build/preview.json] [--stats]
표준 라이브러리만 사용한다. 원본 백업은 build/part5/backups에 보관한다.
"""
import argparse
import hashlib
import itertools
import json
import os
from pathlib import Path
import random
import runpy
import sys
import tempfile
from collections import Counter

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
BANK = ROOT / "App/Resources/Part5Questions.json"
BACKUPS = ROOT / "build/part5/backups"
# 파일명, ID 묶음, 추가 수, 적용 후 수, 보기 설명
PARTS = [
    ("preposition", "g91", 199, 250, "전치사"),
    ("conjunction", "g92", 136, 199, "접속사"),
    ("adverb", "g93", 134, 150, "접속부사"),
    ("correlative", "g94", 43, 51, "연결 표현"),
]


def require(ok, message):
    if not ok:
        raise ValueError(message)


def read_sources():
    # @고정번호 표현|뜻|풀이 단서|해당 문맥에서 쓸 수 없는 보기 후보
    # 영어 문장의 _가 빈칸이다. 번호와 그룹 안의 문장 순서가 영구 ID를 정한다.
    notes, rows = {}, []
    for name, prefix, count, _, label in PARTS:
        path = HERE / "prepconj" / (name + ".txt")
        start = len(rows)
        group = None
        for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            if not line or line.startswith("#"):
                continue
            where = f"{path.name}:{n}"
            if line.startswith("@"):
                head, meaning, hint, options = line[1:].split("|")
                group, word = head.split(" ", 1)
                require(len(group) == 2 and group.isdigit(), where)
                note = label + ", " + meaning
                notes.setdefault(word, note)
                distractors = options.split(",")
                idx = 0
                continue
            require(group, where + " 표현 정보 누락")
            idx += 1
            require(idx < 10, where)
            # 문장|해석 뒤에 문항별 해설과 검수한 오답 세 개를 덧붙일 수 있다.
            sentence, ko, *custom = line.split("|")
            require(len(custom) <= 2, where + " 필드 수")
            explanation = (custom and custom[0]) or hint
            fixed = custom[1].split(",") if len(custom) == 2 else None
            if fixed is not None:
                require(len(fixed) == 3 and len(set(fixed + [word])) == 4, where + " 지정 보기")
            require(sentence.count("_") == 1, where + " 빈칸")
            qid = f"{prefix}-{group}{idx}"
            rows.append((qid, name, word, note, explanation, distractors, sentence, ko, fixed))
        require(len(rows) - start == count, f"{name} 추가 수 {len(rows)-start}/{count}")
    # 기존 문제에 이미 충분히 출제되는 보기와 혼동하기 쉬운 다른 형태.
    for line in (HERE / "prepconj/choices.txt").read_text(encoding="utf-8").splitlines():
        if line:
            word, note = line.split("|")
            notes[word] = note
    return notes, rows


def additions():
    notes, rows = read_sources()
    # 원본의 A/B/C/D 정답 수는 29/34/38/37개. 기존 보기 위치는 바꾸지 않는다.
    positions = [i for i, count in enumerate((134, 129, 124, 125)) for _ in range(count)]
    # 같은 정답이 매번 같은 번호에 나오지 않는 고정 시드.
    random.Random(4).shuffle(positions)
    # 같은 표현의 연속 노출과 같은 보기 조합을 줄인다.
    random.Random(650).shuffle(rows)
    # 원판에서 자주 쓰인 보기는 가중치를 미리 준다. 재실행할 때도 보기가 같아야
    # 하므로 사용자가 나중에 추가한 문항이나 파일 순서에는 의존하지 않는다.
    usage = Counter({"despite": 49, "during": 46, "because": 35, "although": 31,
                     "unless": 21, "because of": 19, "however": 19, "whereas": 19,
                     "while": 15, "until": 14, "since": 12, "therefore": 10,
                     "so that": 10, "among": 9, "in spite of": 9})
    seen_sets = Counter()
    usage.update(row[2] for row in rows)
    fresh = []
    for position, (qid, name, word, note, hint, pool, sentence, ko, fixed) in zip(positions, rows):
        require(len(pool) >= 3 and len(set(pool + [word])) == len(pool)+1, qid + " 보기 후보 중복")
        require(all(w in notes for w in pool), f"{qid} 뜻 누락 {set(pool)-notes.keys()}")
        rng = random.Random(qid)
        def cost(trio):
            key = tuple(sorted((*trio, word)))
            return (seen_sets[key], max(usage[w] for w in trio),
                    sum(usage[w] for w in trio), rng.random())
        choices = list(min(itertools.combinations(pool, 3), key=cost))
        usage.update(choices)
        rng.shuffle(choices)
        # 검수한 오답으로 교체해도 다음 문항의 보기 추첨 결과는 유지한다.
        seen_sets[tuple(sorted(choices + [word]))] += 1
        if fixed is not None:
            require(all(w in notes for w in fixed), f"{qid} 지정 보기 뜻 누락 {set(fixed)-notes.keys()}")
            choices = fixed.copy()
        choices.insert(position, word)
        glosses = [note if w == word else notes[w] for w in choices]
        if sentence.startswith("_"):
            choices = [w.capitalize() for w in choices]
        fresh.append(dict(id=qid, type="prepconj", sentence=sentence.replace("_", "-------"),
                          choices=choices, answer=position, ko=ko, explanation=hint,
                          notes=glosses, skill="prepconj." + name))
    return fresh


def merge(bank, fresh):
    require(isinstance(bank, list) and bank, "기존 문제 배열이 비어 있거나 잘못됐습니다")
    require(len({q["id"] for q in bank}) == len(bank), "기존 파일에 중복된 문항 ID")
    validator = runpy.run_path(str(HERE / "validate.py"))
    by_id = {q["id"]: q for q in fresh}
    require(len(by_id) == len(fresh) == 512, "추가 문항 ID 또는 개수 오류")
    for q in fresh:
        validator["check"](q, None)
    issues = validator["errors"] + validator["warnings"]
    require(not issues, "\n".join(issues))
    old = []
    present = 0
    for q in bank:
        if q["id"] in by_id:
            require(q == by_id[q["id"]], q["id"] + " 기존 문항과 충돌합니다")
            present += 1
        else:
            old.append(q)
    require(present in (0, len(fresh)), "확장판이 일부만 있습니다. 기존 파일을 확인하세요.")
    result = []
    for i, q in enumerate(old, 1):
        result.append(q)
        result.extend(fresh[(i-1)*len(fresh)//len(old):i*len(fresh)//len(old)])
    require(len(result) == len({q["id"] for q in result}), "중복된 문항 ID")
    require(len(result) == len({validator["norm"](q["sentence"]) for q in result}), "중복된 문장")
    subset = [q for q in result if q["type"] == "prepconj"]
    counts = Counter(q["skill"] for q in subset)
    require(counts == {"prepconj."+k: total for k, _, _, total, _ in PARTS},
            f"기준 문제 수가 다릅니다. 확장 후 {counts}")
    answers = Counter(q["choices"][q["answer"]].lower() for q in subset)
    slots = {}
    for q in fresh:
        slots.setdefault(q["choices"][q["answer"]].lower(), set()).add(q["answer"])
    require(all(len(used) > 1 for used in slots.values()),
            "신규 문항에서 정답 위치가 한 곳에 고정된 표현이 있습니다")
    require(min(answers.values()) >= 3, "정답 횟수가 3회 미만인 표현이 있습니다")
    require(max(Counter(x.lower() for q in subset for x in q["choices"]).values()) <= 65,
            "특정 보기가 전접부 문제의 10%를 초과합니다")
    return bank if present else result


def report(bank, stats):
    subset = [q for q in bank if q["type"] == "prepconj"]
    answers = Counter(q["choices"][q["answer"]].lower() for q in subset)
    choices = Counter(w.lower() for q in subset for w in q["choices"])
    print(f"Part 5 {len(bank)}문제 · 전접부 {len(subset)}문제 · 정답 표현 {len(answers)}개 · 보기 표현 {len(choices)}개")
    print("정답 위치", *(sum(q["answer"] == i for q in subset) for i in range(4)))
    print("보기 최다 등장", choices.most_common(5))
    if stats:
        print("표현\t정답\t보기 전체")
        for word in sorted(choices):
            print(f"{word}\t{answers[word]}\t{choices[word]}")


def write_bank(path, original, result, backups):
    data = (json.dumps(result, ensure_ascii=False, separators=(",", ":"))+"\n").encode()
    require(json.loads(data) == result, "JSON 재검사 실패")
    if original is not None:
        backups.mkdir(exist_ok=True, parents=True)
        backup = backups / ("Part5Questions-" + hashlib.sha256(original).hexdigest()[:16] + ".json")
        if not backup.exists():
            with backup.open("xb") as out:
                out.write(original)
        require(backup.read_bytes() == original, "백업 내용이 다릅니다")
        print("백업", backup)
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
        temp = Path(tmp.name)
    try:
        temp.write_bytes(data)
        if original is None:
            os.link(temp, path)  # 사본 경로에 기존 파일이 있으면 덮어쓰지 않는다.
        else:
            temp.chmod(path.stat().st_mode & 0o777)
            require(original == path.read_bytes(), "작업 중 원본이 바뀌었습니다")
            os.replace(temp, path)
    finally:
        temp.unlink(missing_ok=True)
    print("저장", path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--apply", action="store_true", help="백업 후 앱 문제집 갱신")
    mode.add_argument("--output", type=Path, help="새 경로에 결과 사본 저장")
    parser.add_argument("--stats", action="store_true", help="표현별 횟수 출력")
    args = parser.parse_args()
    original = BANK.read_bytes()
    bank = json.loads(original)
    fresh = additions()
    result = merge(bank, fresh)
    report(result, args.stats)
    if args.output:
        write_bank(args.output, None, result, BACKUPS)
    elif result == bank:
        print("이미 적용됨 · 파일 변경 없음")
    elif args.apply:
        write_bank(BANK, original, result, BACKUPS)
    else:
        print("미리보기 · 변경 없음 · 적용하려면 --apply")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError) as e:
        sys.exit(f"중단 · {e}")
