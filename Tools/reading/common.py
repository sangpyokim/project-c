"""Part 6·7 지문 도구가 같이 쓰는 것: 경로, 유형 목록, 지문을 화면 단위(문장·항목·줄)로 풀기, 근거 인용 찾기.

다른 스크립트는 `python3 -I`로 돌리므로(스크립트 폴더가 sys.path에 없다) 맨 위에서 이 폴더를 sys.path에 넣고 import한다.
"""
import json, os, re

TOOLS = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(TOOLS, "..", ".."))
# 명세·생성 결과·검증 결과는 git에 넣지 않는 build/reading/에 둔다.
DATA = os.path.join(ROOT, "build", "reading")
APP_JSON = os.path.join(ROOT, "App", "Resources", "ReadingSets.json")

SKILLS = {
    6: ["p6.form", "p6.tense", "p6.vocab", "p6.connector", "p6.sentence"],
    7: ["p7.purpose", "p7.detail", "p7.notTrue", "p7.inference", "p7.synonym", "p7.intent", "p7.insertion", "p7.crossRef"],
}
KINDS = ["email", "letter", "memo", "notice", "article", "advertisement", "chat", "form", "webpage", "review", "information"]
BLOCK_TYPES = ["p", "heading", "list", "table", "fields", "chat"]
BLANK = re.compile(r"\[\[(\d)\]\]")
HANGUL = re.compile(r"[가-힣]")


def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def dump(value, path, compact=False):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        if compact:
            json.dump(value, f, ensure_ascii=False, separators=(",", ":"))
        else:
            json.dump(value, f, ensure_ascii=False, indent=1)


def units(block):
    """블록을 화면 단위 목록으로 푼다. 단위마다 {"text"} 또는 {"cells"}, 있으면 "ko"·"speaker"·"time"."""
    kind = block.get("type")
    if kind == "p":
        ko = block.get("ko") or []
        return [dict(text=s, **({"ko": ko[i]} if i < len(ko) else {})) for i, s in enumerate(block.get("sentences", []))]
    if kind == "list":
        ko = block.get("ko") or []
        return [dict(text=s, **({"ko": ko[i]} if i < len(ko) else {})) for i, s in enumerate(block.get("items", []))]
    if kind == "heading":
        return [dict(text=block.get("text", ""), **({"ko": block["ko"]} if block.get("ko") else {}))]
    if kind in ("table", "fields"):
        return [{"cells": list(row)} for row in block.get("rows", [])]
    if kind == "chat":
        out = []
        for m in block.get("messages", []):
            unit = {"text": m.get("text", ""), "speaker": m.get("speaker", "")}
            if m.get("time"): unit["time"] = m["time"]
            if m.get("ko"): unit["ko"] = m["ko"]
            out.append(unit)
        return out
    return []


def unit_text(unit):
    return unit["text"] if "text" in unit else " | ".join(unit["cells"])


def norm(text):
    """인용을 찾을 때: 따옴표·대시 모양과 공백 차이는 무시한다."""
    text = text.replace("’", "'").replace("‘", "'").replace("“", '"').replace("”", '"').replace("–", "-").replace("—", "-")
    return re.sub(r"\s+", " ", text).strip()


def resolve(item, passage_no, quote):
    """근거 인용이 들어 있는 단위를 찾는다. passage_no는 1부터. 못 찾으면 None, 찾으면 (지문, 블록, 단위) 0부터."""
    passages = item.get("passages", [])
    if not (1 <= passage_no <= len(passages)):
        return None
    wanted = norm(quote)
    if not wanted:
        return None
    for b, block in enumerate(passages[passage_no - 1].get("blocks", [])):
        for u, unit in enumerate(units(block)):
            if wanted in norm(unit_text(unit)):
                return (passage_no - 1, b, u)
    return None


def passage_text(passage):
    return " ".join(unit_text(u) for block in passage.get("blocks", []) for u in units(block))


def word_count(text):
    return len(re.findall(r"[A-Za-z0-9$%'’.-]+", BLANK.sub("", text)))
