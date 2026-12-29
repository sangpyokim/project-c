#!/usr/bin/env python3
"""검수된 750 VOCA 병합 계획을 ETS(DAY).apkg에 적용한다.

사용: python3 Tools/voca750/merge.py 원본.apkg 결과.apkg
신규 카드 발음은 macOS say(Samantha)와 ffmpeg로 만든다. zstd가 필요하다.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
from contextlib import closing
import hashlib
import html
import json
from pathlib import Path
import re
import sqlite3
import subprocess
import tempfile
import unicodedata
import zipfile

NEW_DECK_ID = 1798340100000
NEW_DECK_NAME = "ETS(DAY)\x1f04.750 VOCA"
MOD_TIME = 1798340000
PLAN = Path(__file__).with_name("plan.json")


def normalize_word(word):
    normalized = unicodedata.normalize("NFKD", word.casefold())
    plain = "".join(char for char in normalized if not unicodedata.combining(char))
    return re.sub(r"[\s\-‐‑‒–—]+", " ", plain).strip()


def headword(front):
    return html.unescape(re.sub(r"<[^>]+>|\[sound:[^\]]+\]", "", front)).strip()


def audio_name(note_id):
    return f"voca750-{note_id}.mp3"


def validate_plan(plan):
    cards = {}
    new_words = set()
    for card in plan["cards"]:
        note_id = card["id"]
        if note_id in cards or not card["word"].strip() or not card["meaning"].strip():
            raise ValueError(f"잘못된 병합 카드: {card}")
        cards[note_id] = card
        if card["originalMeaning"] is None:
            key = normalize_word(card["word"])
            if key in new_words:
                raise ValueError(f"신규 카드 중복: {key}")
            new_words.add(key)

    locations = set()
    word_targets = {}
    for row in plan["sourceRows"]:
        location = (row["day"], row["section"], row["row"])
        if location in locations or not row["word"].strip() or not row["meaning"].strip():
            raise ValueError(f"잘못된 원문 행: {row}")
        locations.add(location)
        note_id = row["noteId"]
        if note_id not in cards:
            raise ValueError(f"병합 대상 누락: {row}")
        key = normalize_word(row["word"])
        if word_targets.setdefault(key, note_id) != note_id:
            raise ValueError(f"동일 원문 표제어가 여러 카드에 연결됨: {key}")
    if set(word_targets.values()) != set(cards):
        raise ValueError("원문에 없는 병합 카드가 있습니다")


def apply_database(connection, plan):
    """카드 및 노트 ID를 보존해 원문 반영. 같은 계획으로 재실행할 수 있다."""
    validate_plan(plan)
    notes = {
        note_id: (mid, fields.split("\x1f"))
        for note_id, mid, fields in connection.execute("SELECT id,mid,flds FROM notes")
    }
    words = {}
    for note_id, (_, fields) in notes.items():
        words.setdefault(normalize_word(headword(fields[0])), set()).add(note_id)
    existing_cards = dict(connection.execute("SELECT id,nid FROM cards"))
    new_cards = [card for card in plan["cards"] if card["originalMeaning"] is None]

    # 변경을 시작하기 전에 ID, 기존 뜻 및 신규 표제어 충돌을 모두 검증한다.
    for card in plan["cards"]:
        note_id = card["id"]
        current = notes.get(note_id)
        if current is None:
            if card["originalMeaning"] is not None or note_id in existing_cards:
                raise ValueError(f"기존 카드 ID가 다릅니다: {note_id}")
        else:
            _, fields = current
            if len(fields) != 2 or headword(fields[0]) != card["word"]:
                raise ValueError(f"기존 표제어가 다릅니다: {note_id} {fields}")
            if fields[1] not in (card["originalMeaning"], card["meaning"]):
                raise ValueError(f"기존 뜻이 다릅니다: {note_id} {fields[1]}")
            if existing_cards.get(note_id) != note_id:
                raise ValueError(f"기존 카드 연결이 다릅니다: {note_id}")
        if card["originalMeaning"] is None:
            conflicts = words.get(normalize_word(card["word"]), set()) - {note_id}
            if conflicts:
                raise ValueError(f"기존 표제어와 중복: {card['word']} {conflicts}")

    missing_new = [card for card in new_cards if card["id"] not in notes]
    with connection:
        if missing_new:
            parent = connection.execute("SELECT common,kind FROM decks WHERE name='ETS(DAY)'").fetchone()
            if parent is None:
                raise ValueError("ETS(DAY) 덱이 없습니다")
            deck = connection.execute("SELECT name FROM decks WHERE id=?", (NEW_DECK_ID,)).fetchone()
            if deck is None:
                if connection.execute("SELECT id FROM decks WHERE name=?", (NEW_DECK_NAME,)).fetchone():
                    raise ValueError("750 VOCA 덱 이름이 이미 사용 중입니다")
                connection.execute(
                    "INSERT INTO decks VALUES (?,?,?,?,?,?)",
                    (NEW_DECK_ID, NEW_DECK_NAME, MOD_TIME, -1, *parent),
                )
            elif deck[0] != NEW_DECK_NAME:
                raise ValueError("신규 덱 ID가 이미 사용 중입니다")
            notetypes = {mid for mid, _ in notes.values()}
            if len(notetypes) != 1:
                raise ValueError("ETS 노트 타입을 하나로 식별할 수 없습니다")
            mid = notetypes.pop()
            due = connection.execute("SELECT coalesce(max(due), 0) FROM cards").fetchone()[0]
            for card in missing_new:
                note_id = card["id"]
                word = card["word"]
                front = f"{html.escape(word, quote=False)} [sound:{audio_name(note_id)}]"
                checksum = int(hashlib.sha1(front.encode()).hexdigest()[:8], 16)
                guid = hashlib.sha256(f"voca750:{note_id}".encode()).hexdigest()[:10]
                if connection.execute("SELECT 1 FROM notes WHERE guid=?", (guid,)).fetchone():
                    raise ValueError(f"신규 GUID 중복: {guid}")
                connection.execute(
                    "INSERT INTO notes VALUES (?,?,?,?,?,?,?,?,?,?,?)",
                    (note_id, guid, mid, MOD_TIME, -1, "", front + "\x1f" + card["meaning"],
                     front, checksum, 0, ""),
                )
                due += 1
                connection.execute(
                    "INSERT INTO cards VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
                    (note_id, note_id, NEW_DECK_ID, 0, MOD_TIME, -1, 0, 0, due, 0, 0, 0, 0, 0, 0, 0, 0, "{}"),
                )

        updated = 0
        for card in plan["cards"]:
            current = notes.get(card["id"])
            if current is None:
                continue
            _, fields = current
            if fields[1] != card["meaning"]:
                connection.execute(
                    "UPDATE notes SET flds=?, mod=? WHERE id=?",
                    (fields[0] + "\x1f" + card["meaning"], MOD_TIME, card["id"]),
                )
                updated += 1

    return len(missing_new), updated


def apply_database_file(database, plan):
    # Anki의 DB는 WAL 모드일 수 있다. 최종 APKG에는 DB 파일 하나만 들어가므로
    # 변경사항을 sidecar에 남기지 않고 DB 자체에 저장한다.
    with closing(sqlite3.connect(database)) as connection:
        connection.create_collation("unicase", lambda a, b: (a.casefold() > b.casefold()) - (a.casefold() < b.casefold()))
        if connection.execute("PRAGMA journal_mode=DELETE").fetchone()[0] != "delete":
            raise ValueError("단일 SQLite 파일로 저장할 수 없습니다")
        inserted, updated = apply_database(connection, plan)
        if inserted or updated:
            with connection:
                connection.execute("UPDATE col SET mod=?", (MOD_TIME * 1000,))
        integrity = connection.execute("PRAGMA integrity_check").fetchone()[0]
        if integrity != "ok":
            raise ValueError(f"SQLite 무결성 검사 실패: {integrity}")
    return inserted, updated


def zstd(data, decompress=False):
    options = ["-q", "-c", "-d"] if decompress else ["-q", "-c"]
    return subprocess.run(["zstd", *options], input=data, check=True, capture_output=True).stdout


def varint(number):
    output = bytearray()
    while number >= 128:
        output.append((number & 127) | 128)
        number >>= 7
    output.append(number)
    return bytes(output)


def bytes_field(field, value):
    return varint(field * 8 + 2) + varint(len(value)) + value


def read_varint(data, offset):
    result = 0
    shift = 0
    while offset < len(data):
        byte = data[offset]
        offset += 1
        result |= (byte & 127) << shift
        if not byte & 128:
            return result, offset
        shift += 7
        if shift >= 64:
            break
    raise ValueError("잘못된 미디어 protobuf")


def read_bytes(data, offset):
    length, offset = read_varint(data, offset)
    end = offset + length
    if end > len(data):
        raise ValueError("잘린 미디어 protobuf")
    return data[offset:end], end


def media_names(data):
    """Anki 최신 미디어 목록에서 ZIP 번호 순으로 파일명을 읽는다."""
    names = []
    offset = 0
    while offset < len(data):
        tag, offset = read_varint(data, offset)
        if tag != 10:
            raise ValueError("예상하지 못한 미디어 목록 형식")
        entry, offset = read_bytes(data, offset)
        name_tag, inner_offset = read_varint(entry, 0)
        if name_tag != 10:
            raise ValueError("미디어 파일 이름 누락")
        name, _ = read_bytes(entry, inner_offset)
        names.append(name.decode("utf-8"))
    if len(set(names)) != len(names):
        raise ValueError("미디어 파일 이름 중복")
    return names


def media_entry(name, data):
    entry = bytes_field(1, name.encode()) + varint(16) + varint(len(data))
    entry += bytes_field(3, hashlib.sha1(data).digest())
    return bytes_field(1, entry)


def generate_audio(card, directory):
    path = directory / audio_name(card["id"])
    aiff_path = path.with_suffix(".aiff")
    word = card["word"].replace(" A ", " something ")
    subprocess.run(["say", "-v", "Samantha", "-r", "150", "-o", str(aiff_path), word], check=True)
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", str(aiff_path),
                    "-codec:a", "libmp3lame", "-q:a", "5", str(path)], check=True)
    result = path.read_bytes()
    if not result or not (result.startswith(b"ID3") or result.startswith(b"\xff")):
        raise ValueError(f"신규 발음 파일 오류: {word}")
    return path.name, result


def merge_package(source, destination, plan):
    if source.resolve() == destination.resolve():
        raise ValueError("원본과 결과 파일 경로를 구분하세요")
    with tempfile.TemporaryDirectory(dir=destination.parent) as temporary, zipfile.ZipFile(source) as original:
        work = Path(temporary)
        database = work / "collection.sqlite"
        database.write_bytes(zstd(original.read("collection.anki21b"), decompress=True))
        inserted, updated = apply_database_file(database, plan)
        media = zstd(original.read("media"), decompress=True)
        original_names = media_names(media)
        zip_numbers = {name for name in original.namelist() if name.isdecimal()}
        if zip_numbers != {str(index) for index in range(len(original_names))}:
            raise ValueError("미디어 목록과 ZIP 번호가 일치하지 않습니다")
        new_cards = [card for card in plan["cards"] if card["originalMeaning"] is None]
        audio_cards = [card for card in new_cards if audio_name(card["id"]) not in original_names]
        print(f"신규 {inserted}개 / 뜻 수정 {updated}개 / 발음 생성 {len(audio_cards)}개", flush=True)
        with ThreadPoolExecutor(max_workers=4) as executor:
            audio = list(executor.map(lambda card: generate_audio(card, work), audio_cards))
        temporary_package = work / "merged.apkg"
        with zipfile.ZipFile(temporary_package, "w", compression=zipfile.ZIP_STORED) as merged:
            for item in original.infolist():
                if item.filename == "collection.anki21b":
                    merged.writestr(item, zstd(database.read_bytes()))
                elif item.filename == "media":
                    updated_media = media + b"".join(media_entry(name, data) for name, data in audio)
                    merged.writestr(item, zstd(updated_media))
                else:
                    merged.writestr(item, original.read(item.filename))
            for index, (_, data) in enumerate(audio, len(original_names)):
                merged.writestr(str(index), zstd(data))
        with zipfile.ZipFile(temporary_package) as result:
            if result.testzip() is not None:
                raise ValueError("결과 APKG의 ZIP 무결성 검사 실패")
        temporary_package.replace(destination)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    arguments = parser.parse_args()
    merge_package(arguments.source, arguments.destination, json.loads(PLAN.read_text()))
