#!/usr/bin/env python3
"""summarize.py 的测试（不需要 Mac）：python3 macos/tools/perf/test_summarize.py"""
import json
import os
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import summarize  # noqa: E402


class SummarizeTest(unittest.TestCase):
    def write(self, directory, name, records):
        with open(os.path.join(directory, name), "w", encoding="utf-8") as f:
            for r in records:
                f.write(json.dumps(r) + "\n")

    def test_load_median_and_derived(self):
        with tempfile.TemporaryDirectory() as d:
            self.write(d, "startup.jsonl", [{"name": "startup.window_ready", "value": v, "unit": "ms"} for v in (900, 300, 290)])
            self.write(d, "windows50.jsonl", [
                {"name": "windows.memory_1", "value": 100, "unit": "MB"},
                {"name": "windows.memory_after_close", "value": 130.5, "unit": "MB"},
                {"step": "x"}, {"error": "boom"}, {"done": True},
            ])
            results, errors = summarize.load(d)
            self.assertEqual(results["startup.window_ready"]["value"], 300)
            self.assertEqual(results["startup.window_ready"]["runs"], [900, 300, 290])
            self.assertEqual(results["windows.memory_leftover"]["value"], 30.5)
            self.assertEqual(errors, ["windows50: boom"])

    def test_check_goals(self):
        results = {
            "typing.top.char.first": {"p50": 5, "p95": 18.2, "max": 20, "n": 60},
            "typing.top.char.busy": {"p50": 5, "p95": 50, "max": 60, "n": 60},
            "typing.burst_lost_chars": {"value": 0},
        }
        goals = [
            {"match": "typing.*.first", "limits": {"p95": 16, "max": 33}},
            {"match": "typing.burst_lost_chars", "limits": {"value": 0}},
        ]
        rows = summarize.check(results, goals)
        self.assertEqual([(r[0], r[1], r[4]) for r in rows], [
            ("typing.top.char.first", "p95", False), ("typing.top.char.first", "max", True),
            ("typing.burst_lost_chars", "value", True)])

    def test_goals_file_and_command(self):
        goals = json.load(open(os.path.join(HERE, "goals.json"), encoding="utf-8"))["goals"]
        for g in goals:
            self.assertTrue(g["match"] and g["limits"] and g["note"], g)
        with tempfile.TemporaryDirectory() as d:
            self.write(d, "typing.jsonl", [{"name": "typing.top.char.first", "unit": "ms", "n": 3, "p50": 5, "p95": 18.2, "max": 40,
                                            "over16": 1, "over33": 1}])
            args = [sys.executable, os.path.join(HERE, "summarize.py"), d, "--goals", os.path.join(HERE, "goals.json"), "--commit", "abc"]
            self.assertEqual(subprocess.run(args, capture_output=True).returncode, 0)
            self.assertEqual(subprocess.run(args + ["--check"], capture_output=True).returncode, 1)
            summary = open(os.path.join(d, "summary.md"), encoding="utf-8").read()
            self.assertIn("| typing.top.char.first | p95 | 18.2 | ≤ 16 |", summary)
            # 和以前的结果比
            again = subprocess.run(args + ["--baseline", d], capture_output=True)
            self.assertEqual(again.returncode, 0)
            self.assertIn("| 18.2 |", open(os.path.join(d, "summary.md"), encoding="utf-8").read().split("## 全部结果")[1])


if __name__ == "__main__":
    unittest.main()
