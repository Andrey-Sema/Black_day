"""Use independent fixture catalogs and exercise the actual author CLI."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[2]
TOOL = REPO / "tools/qa/story_briefings.py"
sys.path.insert(0, str(TOOL.parent))
import story_briefings as brief


def po(key, value, flags=""):
    return f"{flags}msgid {brief.quoted(key)}\nmsgstr {brief.quoted(value)}\n\n"


class StoryBriefingsTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.work = Path(self.temp.name)
        self.root = self.work / "game"
        self.source = {
            "start": "test_keep",
            "finale": "test_keep",
            "act_opponents": ["local_lord"],
            "entries": [{
                "id": "test_keep", "act": 1, "name": "Fixture Keep", "next": [],
                "budget": 940, "seed": 992,
                "scene": [{"speaker": "captain", "line": "Here is the keep."}],
            }],
        }
        self.prologue = {
            "entries": [{
                "id": "test_drill", "act": 1, "name": "Fixture Exercise",
                "scene": [{"speaker": "bruno", "line": "Begin the drill."}],
            }],
        }
        self.translations = "".join((
            'msgid ""\nmsgstr ""\n"Language: ru\\n"\n\n',
            po("mission.test_keep", "Крепость из теста"),
            po("mission.test_drill", "Учение из теста"),
            po("Here is the keep.", "Вот крепость."),
            po("Begin the drill.", "Начинаем учение."),
        ))
        self.write()

    def write(self, extra=None):
        values = {
            brief.CATALOGS[0]: brief.dump(self.source),
            brief.CATALOGS[1]: brief.dump(self.prologue),
            brief.RUSSIAN: self.translations,
        }
        values.update(extra or {})
        for name, raw in values.items():
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(raw, encoding="utf-8")

    def cli(self, *args, returncode=0, root=None):
        completed = subprocess.run(
            [sys.executable, str(TOOL), "--root", str(root or self.root), *map(str, args)],
            text=True, capture_output=True, check=False,
        )
        self.assertEqual(completed.returncode, returncode, completed.stderr)
        return json.loads(completed.stdout) if returncode == 0 else completed.stderr

    def worksheet(self, change=None):
        sheet = self.cli("export", "--scene", "test_keep")
        if change is not None:
            sheet["briefings"][0]["lines"] = change
        path = self.work / "worksheet.json"
        path.write_text(brief.dump(sheet), encoding="utf-8")
        return path

    def test_current_game_catalogs_checked_by_the_same_cli(self):
        report = self.cli("check", root=REPO)
        self.assertGreaterEqual(report["missions"], 16)
        self.assertGreater(report["lines"], report["missions"])
        self.assertGreater(report["translation_keys"], report["missions"])

    def test_noop_staging_is_byte_exact_for_all_runtime_files(self):
        self.write({brief.RUSSIAN: self.translations.replace("\n", "\r\n")})
        exported = self.worksheet()
        staged = self.work / "staged"
        self.assertEqual(self.cli("stage", exported, "--out", staged)["revised"], [])
        self.assertEqual(self.cli("check", root=staged), self.cli("check"))
        for name in (*brief.CATALOGS, brief.RUSSIAN):
            self.assertEqual((staged / name).read_bytes(), (self.root / name).read_bytes())

    def test_bilingual_edit_round_trip_preserves_non_dialogue_fields(self):
        content = [
            {"speaker": "captain", "en": 'A "new" line.\nSecond phrase.', "ru": "Новая реплика.\nВторая."},
            {"speaker": "local_lord", "en": "North opens first.", "ru": "Сначала открывается север."},
        ]
        worksheet = self.worksheet(content)
        stage_a, stage_b = self.work / "a", self.work / "b"
        for output in (stage_a, stage_b):
            self.assertEqual(self.cli("stage", worksheet, "--out", output)["revised"], ["test_keep"])
        for name in (*brief.CATALOGS, brief.RUSSIAN):
            self.assertEqual((stage_a / name).read_bytes(), (stage_b / name).read_bytes())
        changed = brief.parse_json((stage_a / brief.CATALOGS[0]).read_text(encoding="utf-8"), "staged")
        expected = [{"speaker": line["speaker"], "line": line["en"]} for line in content]
        self.assertEqual(changed["entries"][0].pop("scene"), expected)
        self.source["entries"][0].pop("scene")
        self.assertEqual(changed, self.source)
        self.assertIn("Here is the keep.", (self.root / brief.CATALOGS[0]).read_text(encoding="utf-8"))
        self.assertEqual(self.cli("check", root=stage_a)["lines"], 3)
        self.assertEqual(self.cli("export", "--scene", "test_keep", root=stage_a)["briefings"][0]["lines"], content)

    def test_title_and_revision_are_read_only_and_never_overwrite(self):
        worksheet = self.worksheet()
        output = self.work / "used"
        output.mkdir()
        (output / "keep.txt").write_text("untouched", encoding="utf-8")
        self.cli("stage", worksheet, "--out", output, returncode=1)
        self.assertEqual((output / "keep.txt").read_text(), "untouched")
        raw = json.loads(worksheet.read_text())
        raw["briefings"][0]["title"]["ru"] = "Новый заголовок"
        worksheet.write_text(brief.dump(raw))
        missing = self.work / "not_written"
        self.assertIn("title is a read-only reference", self.cli("stage", worksheet, "--out", missing, returncode=1))
        self.assertFalse(missing.exists())

    def test_stale_worksheet_after_translation_change(self):
        worksheet = self.worksheet()
        self.translations = self.translations.replace("Вот крепость.", "Здесь крепость.")
        self.write()
        out = self.work / "bad"
        self.assertIn("stale worksheet", self.cli("stage", worksheet, "--out", out, returncode=1))
        self.assertFalse(out.exists())

    def test_russian_key_used_by_other_content_cannot_be_redefined(self):
        self.write({brief.EQUIPMENT: po("A shared label.", "Другой текст.")})
        worksheet = self.worksheet([{"speaker": "bruno", "en": "A shared label.", "ru": "Новый текст."}])
        self.assertIn("existing global msgid", self.cli("stage", worksheet, "--out", self.work / "bad", returncode=1))

    def test_conflicting_translations_for_a_single_new_key_rejected(self):
        worksheet = self.worksheet([
            {"speaker": "captain", "en": "A new line.", "ru": "Первая."},
            {"speaker": "bruno", "en": "A new line.", "ru": "Вторая."},
        ])
        self.assertIn("multiple Russian translations",
                      self.cli("stage", worksheet, "--out", self.work / "bad", returncode=1))

    def test_unrelated_duplicates_are_reported_not_blocked(self):
        self.translations += po("Elsewhere", "Где-то") + po("Elsewhere", "В другом месте")
        self.write()
        self.assertIn("Elsewhere", self.cli("check")["unrelated_duplicate_msgids"])
        self.translations += po("Here is the keep.", "Дубликат")
        self.write()
        self.assertIn("ambiguous Russian msgid", self.cli("check", returncode=1))

    def test_invalid_types_speakers_and_duplicate_ids_report_exact_locations(self):
        self.source["entries"][0]["scene"][0]["line"] = True
        self.prologue["entries"][0]["id"] = "test_keep"
        self.write()
        errors = self.cli("check", returncode=1)
        self.assertIn("data/story.json:test_keep.scene[1]: expected non-empty text", errors)
        self.assertIn("data/prologue.json:test_keep: duplicate ID", errors)
        self.source["entries"][0]["scene"][0] = {"speaker": "field_marshal", "line": "Here is the keep."}
        self.write()
        self.assertIn("not a briefing speaker or this act's opponent", self.cli("check", returncode=1))

    def test_runtime_mission_key_is_required_not_literal_title(self):
        self.translations = self.translations.replace(
            po("mission.test_drill", "Учение из теста"), po("Fixture Exercise", "Учение из теста")
        )
        self.write()
        self.assertIn("missing Russian msgid 'mission.test_drill'", self.cli("check", returncode=1))

    def test_multiline_po_and_context_fuzzy_plural(self):
        old = po("Here is the keep.", "Вот крепость.")
        for replacement, reason in [
            ('msgid "Here is "\n"the keep."\nmsgstr "Вот "\n"крепость."\n\n', None),
            ('msgctxt "not the story"\n' + old, "missing Russian msgid"),
            ("#, fuzzy\n" + old, "fuzzy Russian msgid"),
            ('msgid "Here is the keep."\nmsgid_plural "Keeps"\nmsgstr[0] "Крепость"\n\n', "expected singular"),
            (po("Here is the keep.", ""), "expected non-empty text"),
            ("#~ " + old.replace("\nmsgstr", "\n#~ msgstr"), "missing Russian msgid"),
        ]:
            with self.subTest(reason=reason):
                self.write({brief.RUSSIAN: self.translations.replace(old, replacement)})
                report = self.cli("check", returncode=int(reason is not None))
                if reason is not None:
                    self.assertIn(reason, report)

    def test_duplicate_json_fields_and_nonfinite_numbers_are_never_silently_accepted(self):
        for raw, reason in [
            ('{"entries":[],"entries":[]}', "duplicate field 'entries'"),
            ('{"entries":[{"act":NaN}]}', "non-JSON number 'NaN'"),
        ]:
            with self.subTest(reason=reason):
                self.write({brief.CATALOGS[0]: raw})
                self.assertIn(reason, self.cli("check", returncode=1))


if __name__ == "__main__":
    unittest.main()
