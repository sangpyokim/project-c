"""python3 -I Tools/part5/test_expand_prepconj.py"""
from collections import Counter
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

TOOLS = Path(__file__).resolve().parent
APP = Path("App/Resources/Part5Questions.json")


class ExpansionTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.bank = self.root / APP
        self.bank.parent.mkdir(parents=True)
        dest = self.root / "Tools/part5"
        shutil.copytree(TOOLS / "prepconj", dest / "prepconj")
        for name in ("expand_prepconj.py", "validate.py", "skills.json"):
            shutil.copy(TOOLS / name, dest / name)
        data = json.loads((TOOLS.parents[1] / APP).read_bytes())
        self.published = {q["id"]: q for q in data if q["id"].startswith(("g91-", "g92-", "g93-", "g94-"))}
        self.old = [q for q in data if not q["id"].startswith(("g91-", "g92-", "g93-", "g94-"))]
        self.original = json.dumps(self.old, ensure_ascii=False).encode()
        self.bank.write_bytes(self.original)

    def invoke(self, *args, success=True):
        proc = subprocess.run([sys.executable, "-I", "Tools/part5/expand_prepconj.py", *args],
                              cwd=self.root, capture_output=True, text=True)
        self.assertEqual(proc.returncode == 0, success, proc.stderr + proc.stdout)

    def test_preview_and_apply(self):
        self.invoke("--stats")
        self.assertEqual(self.bank.read_bytes(), self.original)
        self.invoke("--output", "preview.json")
        self.invoke("--output", "preview.json", success=False)
        self.assertEqual(self.bank.read_bytes(), self.original)
        self.invoke("--apply")
        output = self.bank.read_bytes()
        self.assertEqual(output, (self.root / "preview.json").read_bytes())
        self.invoke("--apply")
        self.assertEqual(self.bank.read_bytes(), output)
        backup, = (self.root / "build/part5/backups").glob("*.json")
        self.assertEqual(backup.read_bytes(), self.original)
        bank = json.loads(output)
        ids = {q["id"] for q in self.old}
        self.assertEqual(self.old, [q for q in bank if q["id"] in ids])
        new = [q for q in bank if q["id"] not in ids]
        self.assertEqual(len(new), 512)
        for q in new:
            self.assertEqual(q, self.published[q["id"]], q["id"])
        self.assertEqual(len({tuple(sorted(w.lower() for w in q["choices"])) for q in new}), 512)
        subset = [q for q in bank if q["type"] == "prepconj"]
        self.assertEqual(len(subset), 650)
        self.assertEqual(Counter(q["skill"] for q in subset), {
            "prepconj.preposition": 250, "prepconj.conjunction": 199,
            "prepconj.adverb": 150, "prepconj.correlative": 51,
        })
        answers = Counter(q["choices"][q["answer"]].lower() for q in subset)
        self.assertEqual(len(answers), 136)
        self.assertGreaterEqual(min(answers.values()), 3)
        self.assertEqual(sorted(Counter(q["answer"] for q in subset).values()), [162,162,163,163])
        self.assertLessEqual(sum(bool({"despite","during"}.intersection(w.lower() for w in q["choices"]))
                                 for q in subset), 80)

    def test_reviewed_distractors_are_validated(self):
        source = self.root / "Tools/part5/prepconj/preposition.txt"
        lines = source.read_text(encoding="utf-8").splitlines()
        index = next(i for i, line in enumerate(lines) if not line.startswith("@") and line.count("|") == 3)
        head = lines[index].rsplit("|", 1)[0]
        for invalid in ("and,but", "and,and,but", "and,but,unknown-choice"):
            lines[index] = head + "|" + invalid
            source.write_text("\n".join(lines), encoding="utf-8")
            self.invoke("--apply", success=False)
            self.assertEqual(self.bank.read_bytes(), self.original)

    def test_conflicts_leave_original_intact(self):
        self.invoke("--output", "out.json")
        sample = next(q for q in json.loads((self.root / "out.json").read_bytes())
                      if q["id"].startswith("g91-"))
        for extra in (sample, dict(sample, ko="사용자 수정"), self.old[0],
                      dict(sample, id="g95-001", type="pos")):
            data = json.dumps(self.old + [extra]).encode()
            self.bank.write_bytes(data)
            self.invoke("--apply", success=False)
            self.assertEqual(self.bank.read_bytes(), data)
        self.assertFalse((self.root / "build/part5/backups").exists())


if __name__ == "__main__":
    unittest.main()
