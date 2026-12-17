import json, re, sys, tempfile, unittest
from pathlib import Path

KIT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(KIT))
import kit


class KitTests(unittest.TestCase):
    def test_phrases_cover_every_language(self):
        self.assertEqual(set(json.loads((KIT / "phrases.json").read_text("utf-8"))), set(kit.LANGS))

    def test_lines_join_into_sentences(self):
        lines = [dict(t="Se alquila piso", s=1, b=[100, 100, 700, 170]), dict(t="amueblado", s=1, b=[100, 185, 720, 255]), dict(t="700 €", s=1, b=[900, 600, 1100, 700])]
        self.assertEqual(kit.group(lines), ["Se alquila piso amueblado", "700 €"])

    def test_numbers(self):
        self.assertEqual(kit.numbers_kept(["700 €"], ["seven hundred"]), ["700"])
        self.assertEqual(kit.numbers_kept(["१५"], ["15"]), [])

    def test_scores(self):
        self.assertAlmostEqual(kit.chrf("Mind the gap", "Mind the gap"), 100)
        self.assertEqual(kit.char_accuracy("cave canem", "cave canem"), 1)
        self.assertLess(kit.char_accuracy("xxxx", "cave"), .01)

    def test_side_files(self):
        with tempfile.TemporaryDirectory() as d:
            p = Path(d) / "latin"; p.mkdir(); (p / "tomb.jpg").touch()
            (p / "tomb.txt").write_text("Cave canem\n---\nBeware of the dog", "utf-8")
            it = kit.items(Path(d), phrases=False)[0]
            self.assertEqual((it["truth"], it["ref"]), ("Cave canem", "Beware of the dog"))

    def test_engine_agrees(self):
        """The C++ engine and the kit keep the same rune table and language list."""
        src = KIT.parent / "engine" / "src"
        if not src.exists():
            self.skipTest("kit used on its own")
        rows = re.findall(r"\{U'(.)', \{([^}]*)\}\}", (src / "Runes.cpp").read_text("utf-8"))
        self.assertEqual({k: "/".join(re.findall(r'"([^"]*)"', v)) for k, v in rows}, kit.RUNES)
        self.assertEqual(set(re.findall(r'^\s+\{"([a-z-]+)", "', (src / "Languages.cpp").read_text("utf-8"), re.M)), set(kit.LANGS))


if __name__ == "__main__":
    unittest.main()
