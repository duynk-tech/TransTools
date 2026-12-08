import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("trace_analysis", Path(__file__).resolve().parents[1] / "scripts/analyze-recognition-trace.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class TraceAnalysisTests(unittest.TestCase):
    def analyze(self, rows):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "trace.jsonl"
            path.write_text("\n".join(json.dumps(row) for row in rows))
            return module.analyze(path)

    def row(self, sequence, phase, count=1, committed="", final=False):
        return {"sequence": sequence, "event": {"phase": phase, "captionCount": count,
                "committed": committed, "final": final, "generation": "test-generation",
                "raw": "SYNTHETIC PRIVATE TEXT", "elapsed": 1}}

    def test_reset_report_does_not_include_spoken_text(self):
        result = self.analyze([self.row(1, "before", committed="Already saved"), self.row(2, "after", count=3)])
        self.assertEqual(result["pairedUpdates"], 1)
        self.assertEqual(result["suspects"][0]["captionDelta"], 2)
        self.assertTrue(result["suspects"][0]["committedCleared"])
        self.assertNotIn("SYNTHETIC PRIVATE TEXT", json.dumps(result))

    def test_missing_event_is_not_a_valid_pair(self):
        result = self.analyze([self.row(1, "before"), self.row(3, "after", count=10)])
        self.assertEqual(result["missingEvents"], 1)
        self.assertEqual(result["pairedUpdates"], 0)
        self.assertEqual(result["suspects"], [])

    def test_multiple_runs_require_separate_files(self):
        with self.assertRaises(ValueError):
            self.analyze([self.row(1, "before"), self.row(1, "after")])


if __name__ == "__main__":
    unittest.main()
