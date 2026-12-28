"""Raw JSON syntax preflight; Godot remains the story semantic validator."""

import importlib.util
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
TOOL = ROOT / "tools/qa/story_event_rules/check_json.py"
SPEC = importlib.util.spec_from_file_location("check_story_json", TOOL)
CHECK = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(CHECK)


class StoryEventJSONTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.draft = Path(self.temp.name) / "draft.json"

    def check_bytes(self, raw):
        self.draft.write_bytes(raw)
        CHECK.validate_file(self.draft)
        self.assertEqual(self.draft.read_bytes(), raw)

    def refused(self, raw, diagnostic):
        self.draft.write_bytes(raw)
        with self.assertRaisesRegex(ValueError, diagnostic):
            CHECK.validate_file(self.draft)
        self.assertEqual(self.draft.read_bytes(), raw)

    def test_real_story_fixtures(self):
        fixtures = ROOT / "tests/fixtures/story_event_rules"
        for name in ("scout_route.json", "memory_events.json", "presentation.json"):
            with self.subTest(name=name):
                path = fixtures / name
                raw = path.read_bytes()
                CHECK.validate_file(path)
                self.assertEqual(path.read_bytes(), raw)

    def test_reuse_across_objects_is_not_duplicate(self):
        self.check_bytes(
            b'{"events":[{"id":"a","label":"same"},{"id":"b","label":"same"}],'
            b'"nested":{"id":"a"}}'
        )

    def test_nested_duplicate_preserves_full_escaped_pointer(self):
        self.refused(
            b'{"events":[{},{"presentation":{"title/key~":0,"title/key~":1}}]}',
            'duplicate object member at pointer "/events/1/presentation/title~1key~0"',
        )

    def test_decoded_equivalent_member_is_duplicate_even_when_values_match(self):
        self.refused(
            br'{"id": "one", "\u0069d":"one"}',
            'duplicate object member at pointer "/id"',
        )

    def test_same_nested_paths_across_choices_are_distinguished(self):
        self.refused(
            b'{"events":[{"choices":[{"id":"one"},{"id":"two","id":"three"}]}]}',
            'duplicate object member at pointer "/events/0/choices/1/id"',
        )

    def test_non_json_constants_rejected_but_string_values_allowed(self):
        for token in (b"NaN", b"Infinity", b"-Infinity"):
            with self.subTest(token=token):
                self.refused(
                    b'{"events":[' + token + b']}',
                    f'non-JSON constant {token.decode()} at pointer "/events/0"',
                )
                self.check_bytes(b'{"events":["' + token + b'"]}')

    def test_malformed_syntax_rejected(self):
        for raw in (b'{"id":}', b'[0,]', b'{"id":0,}', b'{} {}', b'{"id":"\x01"}'):
            with self.subTest(raw=raw):
                self.refused(raw, "line [0-9]+ column [0-9]+")

    def test_invalid_utf8_and_deep_nesting_rejected(self):
        self.refused(b'{"id":"\xff"}', "invalid UTF-8")
        self.refused(b"[" * 10000 + b"]" * 10000, "JSON nesting exceeds parser limit")

    def test_byte_bound(self):
        self.check_bytes(b"0" + b" " * (CHECK.MAX_BYTES - 1))
        self.refused(b"0" + b" " * CHECK.MAX_BYTES, "input exceeds .* bytes")

    def test_cli_batch_reports_failure_and_success_without_rewrite(self):
        positive = ROOT / "tests/fixtures/story_event_rules/presentation.json"
        raw = b'{"events":[{"id":"invalid","id":"valid"}]}'
        self.draft.write_bytes(raw)
        result = subprocess.run(
            [sys.executable, str(TOOL), str(self.draft), str(positive)],
            check=False,
            capture_output=True,
            text=True,
        )
        self.assertEqual(result.returncode, 1)
        self.assertIn(str(positive) + ": STORY_EVENT_JSON_VALID", result.stdout)
        self.assertIn(str(self.draft) + ': duplicate object member at pointer "/events/0/id"',
                      result.stderr)
        self.assertEqual(self.draft.read_bytes(), raw)


if __name__ == "__main__":
    unittest.main()
