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

    def test_series_and_traces(self):
        """每一次的数值（series.json）、慢的一次的调用栈（traces.json），slow_frames.py 能读"""
        with tempfile.TemporaryDirectory() as d:
            self.write(d, "typing.jsonl", [
                {"name": "typing.top.tab.first", "n": 3, "p50": 6, "p95": 19, "max": 19, "unit": "ms"},
                {"series": "typing.top.tab.first", "values": [6, 19, 5], "at": [100, 150, 200], "draws": [1, 1, 1],
                 "rows": [3, 3, 3], "cycles": [[1.5, 4.5], [1.8, 5.0], [5.0]]},
                {"trace": "typing.top.tab.first", "index": 1, "first": 19, "stacks": 20,
                 "inclusive": [[18, "main [Sakura Editor for Mac]"], [2, "draw [Sakura Editor for Mac]"]],
                 "leaf": [[16, "mach_msg2_trap [libsystem_kernel.dylib]"]]},
            ])
            out = subprocess.run([sys.executable, os.path.join(HERE, "summarize.py"), d], capture_output=True, text=True)
            self.assertEqual(out.returncode, 0, out.stderr)
            series = json.load(open(os.path.join(d, "series.json"), encoding="utf-8"))
            self.assertEqual(series["typing.top.tab.first"]["values"], [6, 19, 5])
            traces = json.load(open(os.path.join(d, "traces.json"), encoding="utf-8"))
            self.assertEqual(traces[0]["index"], 1)
            self.assertNotIn("series", json.load(open(os.path.join(d, "results.json"), encoding="utf-8"))["results"])
            shown = subprocess.run([sys.executable, os.path.join(HERE, "slow_frames.py"), d], capture_output=True, text=True)
            self.assertEqual(shown.returncode, 0, shown.stderr)
            self.assertIn("typing.top.tab.first（3 次，超过 16 ms 的 1 次）", shown.stdout)
            self.assertIn("6 19* 5", shown.stdout)
            self.assertIn("第 2 次：19 ms，开始后 150 ms，画 1 次 3 行，主线程忙的各段：1.8 + 5", shown.stdout)
            self.assertIn("mach_msg2_trap", shown.stdout)
            # 没有慢的一次的项目：不写名字就不打
            quiet = subprocess.run([sys.executable, os.path.join(HERE, "slow_frames.py"), d, "--limit", "30"], capture_output=True, text=True)
            self.assertEqual(quiet.stdout.strip(), "")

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

    def test_guard(self):
        import make_guard
        results = {
            "typing.top.char.first": {"unit": "ms", "p50": 5, "p95": 12, "max": 20, "n": 60},
            "typing.top.char.busy": {"unit": "ms", "p50": 5, "p95": 50, "max": 60, "n": 60},
            "typing.burst_lost_chars": {"unit": "chars", "value": 0},
            "long.middle.undo.first": {"unit": "ms", "p50": 8.5, "p95": 59.6, "max": 59.6, "n": 3},
            "startup.window_ready": {"unit": "ms", "value": 330},
            "startup.settled_at": {"unit": "ms", "value": 1600},
            "startup.phase.main": {"unit": "ms", "value": 43},
            "startup.memory": {"unit": "MB", "value": 62},
            "windows.memory_leftover": {"unit": "MB", "value": -3},
            "windows.open_max_stall": {"unit": "ms", "value": 40},
            "idle.front.cpu": {"unit": "%", "value": 0.8},
            "idle.front.wakeups_per_sec": {"unit": "/s", "value": 5.4},
            "large1m.lines": {"unit": "lines", "value": 1000000},
        }
        goals = {g["match"]: g["limits"] for g in make_guard.make(results)}
        self.assertEqual(goals, {
            "typing.top.char.first": {"p50": 10, "p95": 33},
            "typing.burst_lost_chars": {"value": 0},
            "long.middle.undo.first": {"max": 96},
            "startup.window_ready": {"value": 528},
            "startup.memory": {"value": 93},
            "windows.memory_leftover": {"value": 30},
            "windows.open_max_stall": {"value": 90},
            "idle.front.cpu": {"value": 2.0},
            "idle.front.wakeups_per_sec": {"value": 14},
        })
        # 现状自己一定通过
        self.assertTrue(all(r[4] for r in summarize.check(results, make_guard.make(results))))

    def test_guard_from_several_runs(self):
        """性能第 11 步：几次的结果取最大的再加余量（在两档之间跳的项目不会碰巧定紧）"""
        import make_guard
        runs = [
            {"typing.redo_big.first": {"unit": "ms", "p50": 4.9, "p95": 14.4, "max": 15, "n": 8},
             "startup.memory": {"unit": "MB", "value": 62},
             "only.first": {"unit": "ms", "value": 100}},
            {"typing.redo_big.first": {"unit": "ms", "p50": 11.6, "p95": 12.8, "max": 13, "n": 9},
             "startup.memory": {"unit": "MB", "value": 60},
             "only.second": {"unit": "ms", "value": 10}},
            {"typing.redo_big.first": {"unit": "ms", "p50": 11.0, "p95": 15.6, "max": 16, "n": 8},
             "startup.memory": {"unit": "MB", "value": 64}},
        ]
        merged = make_guard.merge(runs)
        self.assertEqual(merged["typing.redo_big.first"], {"unit": "ms", "p50": 11.6, "p95": 15.6, "max": 16, "n": 8})
        goals = {g["match"]: g["limits"] for g in make_guard.make(merged)}
        self.assertEqual(goals, {
            "typing.redo_big.first": {"p50": 19, "p95": 33},
            "startup.memory": {"value": 95},
            "only.first": {"value": 160},
            "only.second": {"value": 40},
        })
        # 每一次自己都通过
        for results in runs:
            self.assertTrue(all(r[4] for r in summarize.check(results, make_guard.make(merged))))
        # 命令：第 3 个以后的参数是再量的结果
        with tempfile.TemporaryDirectory() as d:
            paths = []
            for i, results in enumerate(runs):
                paths.append(os.path.join(d, f"r{i}.json"))
                json.dump({"commit": "abc", "results": results}, open(paths[-1], "w"))
            out = os.path.join(d, "guard.json")
            tool = os.path.join(os.path.dirname(os.path.abspath(__file__)), "make_guard.py")
            subprocess.run([sys.executable, tool, paths[0], out] + paths[1:], check=True, capture_output=True)
            data = json.load(open(out, encoding="utf-8"))
            self.assertIn("3 次测量", data["comment"])
            self.assertEqual({g["match"]: g["limits"] for g in data["goals"]}, goals)

    def test_guard_command_and_retry(self):
        import make_guard
        with tempfile.TemporaryDirectory() as d:
            guard = os.path.join(d, "guard.json")
            json.dump({"goals": [{"match": "typing.top.char.first", "limits": {"p50": 10, "p95": 33}},
                                 {"match": "scroll.wheel.first", "limits": {"p50": 20, "p95": 40}},
                                 {"match": "startup.window_ready", "limits": {"value": 528}}]}, open(guard, "w"))
            run1 = os.path.join(d, "run1")
            os.mkdir(run1)
            self.write(run1, "typing.jsonl", [{"name": "typing.top.char.first", "unit": "ms", "n": 3, "p50": 12, "p95": 20, "max": 40}])
            self.write(run1, "scroll.jsonl", [{"name": "scroll.wheel.first", "unit": "ms", "n": 3, "p50": 12, "p95": 20, "max": 40}])
            self.write(run1, "startup.jsonl", [{"name": "startup.window_ready", "unit": "ms", "value": v} for v in (300, 900, 320)])
            base = [sys.executable, os.path.join(HERE, "summarize.py")]
            first = subprocess.run(base + [run1, "--guard", guard], capture_output=True, text=True)
            self.assertEqual(first.returncode, 1)
            self.assertIn("变慢了：typing.top.char.first p50 = 12（上限 ≤ 10）", first.stdout)
            failed = os.path.join(run1, "guard-failed.txt")
            self.assertEqual(open(failed, encoding="utf-8").read(), "typing typing.top.char.first p50\n")
            self.assertIn("## 回归关卡：4 / 5 项没有变慢", open(os.path.join(run1, "summary.md"), encoding="utf-8").read())
            # 没有 --guard 时不管
            self.assertEqual(subprocess.run(base + [run1], capture_output=True).returncode, 0)
            # 再量一次：只查第一次超过的项目。这次没超过 → 通过（别的项目这次慢了也不算）
            run2 = os.path.join(d, "run2")
            os.mkdir(run2)
            self.write(run2, "typing.jsonl", [{"name": "typing.top.char.first", "unit": "ms", "n": 3, "p50": 6, "p95": 50, "max": 60}])
            again = subprocess.run(base + [run2, "--guard", guard, "--guard-only", failed], capture_output=True, text=True)
            self.assertEqual(again.returncode, 0, again.stdout)
            self.assertIn("回归关卡：1 / 1 项没有变慢", again.stdout)
            # 又超过 → 变慢了
            self.write(run2, "typing.jsonl", [{"name": "typing.top.char.first", "unit": "ms", "n": 3, "p50": 16, "p95": 20, "max": 60}])
            self.assertEqual(subprocess.run(base + [run2, "--guard", guard, "--guard-only", failed], capture_output=True).returncode, 1)
            # 场面出错（没做完）也不通过
            self.write(run2, "typing.jsonl", [{"name": "typing.top.char.first", "unit": "ms", "n": 3, "p50": 6, "p95": 20, "max": 60},
                                              {"error": "timeout"}])
            self.assertEqual(subprocess.run(base + [run2, "--guard", guard, "--guard-only", failed], capture_output=True).returncode, 1)

    def test_guard_file(self):
        """仓库里的 guard.json：每一项都有上限，名字在现状（current.json）里都有"""
        path = os.path.join(HERE, "guard.json")
        if not os.path.exists(path):
            self.skipTest("guard.json 还没有")
        guard = json.load(open(path, encoding="utf-8"))["goals"]
        current = json.load(open(os.path.join(HERE, "current.json"), encoding="utf-8"))["results"]
        self.assertGreater(len(guard), 100)
        for g in guard:
            self.assertIn(g["match"], current)
            self.assertTrue(g["limits"])
        self.assertTrue(all(r[4] for r in summarize.check(current, guard)), "现状自己通过")


if __name__ == "__main__":
    unittest.main()
