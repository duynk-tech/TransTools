import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location("metrics", Path(__file__).parents[1] / "scripts/evaluate-meeting-stream.py")
metrics = importlib.util.module_from_spec(spec)
spec.loader.exec_module(metrics)


class MeetingStreamMetricsTests(unittest.TestCase):
    def test_timing_anomalies_do_not_drop_recognized_words(self):
        rows = [{"id": str(i), "original": "hello", "start": start, "end": end}
                for i, (start, end) in enumerate([(0, 1), (0, 1), (-1, -2)])]
        result = metrics.evaluate({"captions": rows}, "hello hello hello")
        self.assertEqual(result["error_rate"], 0)
        self.assertEqual(result["adjacent_equal_starts"], 1)
        self.assertEqual(result["backwards_starts"], 1)
        self.assertEqual(result["invalid_timestamps"], 1)

    def test_missing_or_nonfinite_timing_is_reported(self):
        rows = [{"id": "a", "original": "hello"},
                {"id": "b", "original": "again", "start": float("nan"), "end": 1}]
        result = metrics.evaluate({"captions": rows}, "hello again")
        self.assertEqual(result["missing_timestamps"], 1)
        self.assertEqual(result["invalid_timestamps"], 1)

    def test_missing_word_is_deletion(self):
        result = metrics.errors(["we", "meet", "tomorrow"], ["we", "meet"])
        self.assertEqual(result["deletions"], 1)
        self.assertAlmostEqual(result["error_rate"], 1 / 3)

    def test_repeated_word_is_insertion(self):
        result = metrics.errors(["we", "meet"], ["we", "we", "meet"])
        self.assertEqual(result["insertions"], 1)

    def test_case_and_punctuation_are_not_recognition_errors(self):
        self.assertEqual(metrics.tokens("Xin chào!"), metrics.tokens("xin chào."))
        self.assertEqual(metrics.tokens("你好。", "character"), ["你", "好"])

    def test_partial_translation_is_not_counted_as_complete(self):
        result = metrics.evaluate({"captions": [{"id": "a", "original": "Hello again",
            "vietnamese": "Xin chào", "translationSource": "Hello"}]}, "Hello again")
        self.assertEqual(result["error_rate"], 0)
        self.assertEqual(result["translated_captions"], 1)
        self.assertEqual(result["verified_current_translations"], 0)
        self.assertNotIn("original", result)

    def test_missing_recognition_is_not_reported_as_success(self):
        result = metrics.errors(["hello"], [])
        self.assertEqual(result["error_rate"], 1)
        with self.assertRaises(ValueError):
            metrics.evaluate({"captions": []}, "hello")

    def test_latency_percentiles_per_stream(self):
        def row(i, role, end, shown, first=None):
            latency = {"speechStartAt": end - 2, "speechEndAt": end, "translationShownAt": shown}
            if first is not None:
                latency["firstPartialShownAt"] = first
            return {"id": f"{role}-{i}", "original": "hello", "start": end - 2, "end": end,
                    "streamRole": role, "latency": latency}
        rows = [row(i, "partner", 10 * i + 2, 10 * i + 2 + d, 10 * i + 0.5)
                for i, d in enumerate([0.5, 1.0, 1.5, 2.0, 4.0])]
        rows += [row(i, "me", 100 + 10 * i, 100 + 10 * i + 3) for i in range(3)]
        rows.append({"id": "legacy", "original": "hello", "start": 0, "end": 1})
        result = metrics.latency_report(rows)
        self.assertEqual(result["partner"]["translation_delay"]["count"], 5)
        self.assertAlmostEqual(result["partner"]["translation_delay"]["p50"], 1.5)
        self.assertAlmostEqual(result["partner"]["translation_delay"]["p95"], 4.0)
        self.assertAlmostEqual(result["partner"]["first_partial_delay"]["p95"], 0.5)
        self.assertEqual(result["me"]["translation_delay"]["count"], 3)
        self.assertNotIn("legacy", json_dump(result))

    def test_latency_report_is_empty_without_latency(self):
        self.assertEqual(metrics.latency_report([{"id": "a", "original": "x", "start": 0, "end": 1}]), {})

    def test_stream_attribution(self):
        rows = [{"id": "a", "original": "can we meet on friday", "streamRole": "partner"},
                {"id": "b", "original": "được thứ sáu nhé", "streamRole": "me"},
                {"id": "c", "original": "can we meet", "streamRole": "me"}]
        result = metrics.stream_attribution(rows, "can we meet on friday", "được thứ sáu nhé")
        self.assertEqual(result["captions_checked"], 3)
        self.assertEqual(result["correctly_attributed"], 2)
        self.assertAlmostEqual(result["accuracy"], 2 / 3)


def json_dump(value):
    import json
    return json.dumps(value)


if __name__ == "__main__":
    unittest.main()
