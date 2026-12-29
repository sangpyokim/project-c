import json
import sqlite3
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from merge import (
    apply_database, apply_database_file, headword, media_entry, media_names,
    normalize_word, validate_plan, NEW_DECK_ID, NEW_DECK_NAME, PLAN,
)


def database():
    connection = sqlite3.connect(":memory:")
    connection.create_collation("unicase", lambda a, b: (a.casefold() > b.casefold()) - (a.casefold() < b.casefold()))
    connection.executescript("""
        CREATE TABLE col (mod INTEGER);
        INSERT INTO col VALUES (1);
        CREATE TABLE notes (id INTEGER PRIMARY KEY, guid TEXT, mid INTEGER, mod INTEGER, usn INTEGER,
                            tags TEXT, flds TEXT, sfld TEXT, csum INTEGER, flags INTEGER, data TEXT);
        CREATE TABLE cards (id INTEGER PRIMARY KEY, nid INTEGER, did INTEGER, ord INTEGER, mod INTEGER,
                            usn INTEGER, type INTEGER, queue INTEGER, due INTEGER, ivl INTEGER,
                            factor INTEGER, reps INTEGER, lapses INTEGER, left INTEGER, odue INTEGER,
                            odid INTEGER, flags INTEGER, data TEXT);
        CREATE TABLE decks (id INTEGER PRIMARY KEY, name TEXT COLLATE unicase, mtime_secs INTEGER,
                            usn INTEGER, common BLOB, kind BLOB);
        INSERT INTO decks VALUES (1, 'ETS(DAY)', 1, -1, X'', X'0A020801');
        INSERT INTO notes VALUES (10, 'old-guid', 3, 1, -1, ' tag ', 'hold [sound:hold.mp3]' || char(31) || 'v. 들다', 'hold', 88, 0, '');
        INSERT INTO cards VALUES (10,10,1,0,100,-1,2,2,20,10,2500,5,1,0,0,0,0,'{}');
        INSERT INTO notes VALUES (11, 'old-guid2', 3, 1, -1, '', 'hold' || char(31) || 'v. 잡다', 'hold', 88, 0, '');
        INSERT INTO cards VALUES (11,11,1,0,1,-1,0,0,5,0,0,0,0,0,0,0,0,'{}');
        """
    )
    return connection


def plan():
    return {
        "sourceRows": [
            {"day": 1, "section": "LC", "row": 1, "word": "hold", "meaning": "개최하다", "noteId": 10},
            {"day": 1, "section": "LC", "row": 2, "word": "up-to-date", "meaning": "최신의", "noteId": 20},
            {"day": 1, "section": "RC", "row": 1, "word": "up to date", "meaning": "최신의", "noteId": 20},
        ],
        "cards": [
            {"id": 10, "word": "hold", "originalMeaning": "v. 들다", "meaning": "v. 들다, 개최하다"},
            {"id": 20, "word": "up-to-date", "originalMeaning": None, "meaning": "a. 최신의"},
        ],
    }


class MergeTests(unittest.TestCase):
    def database(self):
        connection = database()
        self.addCleanup(connection.close)
        return connection

    def test_대소문자와_하이픈_공백_악센트_차이를_같은_표제어로_비교한다(self):
        self.assertEqual(normalize_word(" UP–to  date "), normalize_word("up-to-date"))
        self.assertEqual(normalize_word("résumé"), normalize_word("resume"))
        self.assertNotEqual(normalize_word("repair"), normalize_word("pair"))
        self.assertNotEqual(normalize_word("operate"), normalize_word("operation"))

    def test_발음_태그를_제외하고_표제어를_비교한다(self):
        self.assertEqual(headword("hold [sound:hold.mp3]"), "hold")
        self.assertEqual(headword("R&amp;D"), "R&D")

    def test_기존_카드_학습상태와_노트_ID를_보존하고_뜻을_갱신한다(self):
        connection = self.database()
        before = connection.execute("SELECT * FROM cards WHERE id=10").fetchone()
        apply_database(connection, plan())
        self.assertEqual(connection.execute("SELECT * FROM cards WHERE id=10").fetchone(), before)
        self.assertEqual(connection.execute("SELECT guid, flds FROM notes WHERE id=10").fetchone(),
                         ("old-guid", "hold [sound:hold.mp3]\x1fv. 들다, 개최하다"))

    def test_새로운_표제어는_하나의_새_카드와_발음으로_추가한다(self):
        connection = self.database()
        apply_database(connection, plan())
        self.assertEqual(connection.execute("SELECT flds FROM notes WHERE id=20").fetchone(),
                         ("up-to-date [sound:voca750-20.mp3]\x1fa. 최신의",))
        self.assertEqual(connection.execute("SELECT nid,did,type,queue,reps FROM cards WHERE id=20").fetchone(),
                         (20, NEW_DECK_ID, 0, 0, 0))
        self.assertEqual(connection.execute("SELECT name FROM decks WHERE id=?", (NEW_DECK_ID,)).fetchone(),
                         (NEW_DECK_NAME,))

    def test_재실행해도_카드가_중복되지_않고_기존_중복은_유지한다(self):
        connection = self.database()
        apply_database(connection, plan())
        first = connection.execute("SELECT * FROM notes ORDER BY id").fetchall()
        apply_database(connection, plan())
        self.assertEqual(connection.execute("SELECT * FROM notes ORDER BY id").fetchall(), first)
        self.assertEqual(connection.execute("SELECT count(*) FROM cards").fetchone(), (3,))

    def test_기존_표제어에_새로운_ID를_사용하면_실패한다(self):
        data = plan()
        data["cards"][1]["word"] = "HOLD"
        with self.assertRaises(ValueError):
            apply_database(self.database(), data)

    def test_같은_원문_표제어에_서로_다른_카드를_지정하면_실패한다(self):
        data = plan()
        data["sourceRows"][2]["noteId"] = 10
        with self.assertRaises(ValueError):
            validate_plan(data)

    def test_원문_항목이_병합_카드를_가리키지_않으면_실패한다(self):
        data = plan()
        data["sourceRows"][0]["noteId"] = 999
        with self.assertRaises(ValueError):
            validate_plan(data)

    def test_기존_뜻이_예상과_다르면_모든_변경을_취소한다(self):
        connection = self.database()
        data = plan()
        data["cards"][0]["originalMeaning"] = "다른 뜻"
        with self.assertRaises(ValueError):
            apply_database(connection, data)
        self.assertEqual(connection.execute("SELECT count(*) FROM notes").fetchone(), (2,))
        self.assertEqual(connection.execute("SELECT count(*) FROM decks").fetchone(), (1,))

    def test_WAL_원본_DB의_병합_결과가_단일_DB_파일에_저장된다(self):
        with TemporaryDirectory() as temporary:
            path = Path(temporary) / "collection.sqlite"
            fixture = self.database()
            with sqlite3.connect(path) as stored:
                fixture.backup(stored)
                stored.execute("PRAGMA journal_mode=WAL")
            stored.close()
            apply_database_file(path, plan())
            copied = path.with_name("copy.sqlite")
            copied.write_bytes(path.read_bytes())
            with sqlite3.connect(copied) as reopened:
                self.assertEqual(reopened.execute("SELECT count(*) FROM notes").fetchone(), (3,))
                self.assertEqual(reopened.execute("SELECT flds FROM notes WHERE id=10").fetchone(),
                                 ("hold [sound:hold.mp3]\x1fv. 들다, 개최하다",))
            reopened.close()


    def test_원문의_LC_RC_20일_840개_행이_누락없이_카드로_연결된다(self):
        data = json.loads(PLAN.read_text())
        validate_plan(data)
        positions = {(r["day"], r["section"], r["row"]) for r in data["sourceRows"]}
        self.assertEqual(len(data["sourceRows"]), 840)
        self.assertEqual(positions, {
            (day, section, row)
            for day in range(1, 21) for section in ("LC", "RC") for row in range(1, 22)
        })
        self.assertEqual(len([c for c in data["cards"] if c["originalMeaning"] is None]), 200)

    def test_철자_변형과_기존_표제어_변형은_같은_카드에_연결된다(self):
        data = json.loads(PLAN.read_text())
        targets = {r["word"]: r["noteId"] for r in data["sourceRows"]}
        cards = {c["id"]: c for c in data["cards"]}
        self.assertEqual(targets["resume"], targets["résumé"])
        self.assertIn("이력서", cards[targets["resume"]]["meaning"])
        self.assertEqual(targets["up-to-date"], targets["up to date"])
        self.assertEqual(targets["respond"], targets["respond to"])
        self.assertEqual(cards[targets["fill out"]]["word"], "fill out[in]")
        self.assertEqual(cards[targets["appropriate"]]["id"], 1767185730038)
        self.assertEqual(cards[targets["credit card"]]["meaning"], "n. 신용카드")

    def test_OCR_불일치_원문_대조로_교정한_뜻을_보존한다(self):
        data = json.loads(PLAN.read_text())
        source = {r["word"]: r["meaning"] for r in data["sourceRows"]}
        self.assertEqual(source["cover"], "다루다, 덮다")
        self.assertEqual(source["equipment"], "장비")
        self.assertEqual(source["venue"], "행사장")

    def test_신규_미디어_이름을_순서대로_보존하고_중복을_검출한다(self):
        first = media_entry("first.mp3", b"ID3-first")
        second = media_entry("second.mp3", b"ID3-second")
        self.assertEqual(media_names(first + second), ["first.mp3", "second.mp3"])
        with self.assertRaises(ValueError):
            media_names(first + first)
        with self.assertRaises(ValueError):
            media_names(first[:-1])



if __name__ == "__main__":
    unittest.main()
