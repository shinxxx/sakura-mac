#!/usr/bin/env python3
"""性能测量的摘要（run-perf.sh 调用）。

把结果目录里每个场面的 .jsonl（App 的 PerfBench.swift 打出来的 [PERF] 行）整理成 results.json 和 summary.md，
和 goals.json 的目标比，可以再和以前的结果（--baseline 目录或 results.json）比。

    summarize.py 结果目录 [--goals goals.json] [--baseline 以前的目录] [--check] [--commit 提交]
                 [--guard guard.json [--guard-only 文件]]

同一个名字量了好几次时（启动）取中间的值。--check：有没达到的目标时返回 1。
--guard：回归关卡（性能第 6 步）。guard.json 是「现在的数字 + 余量」的上限（make_guard.py 生成），超过时返回 1，
并把超过的项目写进结果目录的 guard-failed.txt（每行「场面 名字 字段」）。--guard-only 文件：只查这个文件里列的项目
（run-perf.sh --guard 超过时把那些场面再量一次，两次里有一次没超过就算通过：一次偶然的慢不算变慢）。
"""
import argparse
import fnmatch
import json
import os
import statistics
import sys


#: 名字 → 量出它的场面（.jsonl 的文件名）。load 填
SOURCES = {}
#: 名字 → 每一次的数值和线索（values、at、draws、rows、cycles）。load 填，写进 series.json
SERIES = {}
#: 慢的那几次的主线程调用栈的合计（run-perf.sh --trace-item）。load 填，写进 traces.json
TRACES = []


def load(directory):
    """名字 → {unit, value} 或 {unit, n, p50, p95, max, over16, over33}。还有 errors"""
    raw, errors = {}, []
    SOURCES.clear()
    SERIES.clear()
    TRACES.clear()
    for name in sorted(os.listdir(directory)):
        if not name.endswith(".jsonl"):
            continue
        for line in open(os.path.join(directory, name), encoding="utf-8"):
            try:
                d = json.loads(line)
            except ValueError:
                continue
            if "error" in d:
                errors.append(f"{name[:-6]}: {d['error']}")
            if "series" in d:
                SERIES[d["series"]] = {k: d[k] for k in ("values", "at", "draws", "rows", "cycles") if k in d}
            if "trace" in d:
                TRACES.append({k: d[k] for k in ("trace", "index", "first", "stacks", "inclusive", "leaf") if k in d})
            if "name" in d and ("value" in d or "p95" in d):
                raw.setdefault(d["name"], []).append(d)
                SOURCES[d["name"]] = name[:-6]
    out = {}
    for name, items in raw.items():
        first = items[0]
        if "value" in first:
            values = [i["value"] for i in items if "value" in i]
            out[name] = {"unit": first.get("unit", ""), "value": round(statistics.median(values), 2)}
            if len(values) > 1:
                out[name]["runs"] = values
        else:
            out[name] = {k: first[k] for k in ("unit", "n", "p50", "p95", "max", "over16", "over33") if k in first}
    # 算出来的项目
    def v(key):
        return out.get(key, {}).get("value")
    if v("windows.memory_after_close") is not None and v("windows.memory_1") is not None:
        out["windows.memory_leftover"] = {"unit": "MB", "value": round(v("windows.memory_after_close") - v("windows.memory_1"), 2)}
    for big in ("large1m", "large5m"):
        if v(f"{big}.memory_after_close") is not None and v(f"{big}.memory_before") is not None:
            out[f"{big}.memory_leftover"] = {"unit": "MB", "value": round(v(f"{big}.memory_after_close") - v(f"{big}.memory_before"), 2)}
    return out, errors


def check(results, goals):
    """每个目标：[(名字, 字段, 值, 上限, 达到了吗, 说明)]"""
    rows = []
    for goal in goals:
        names = [n for n in results if fnmatch.fnmatchcase(n, goal["match"])
                 and not any(fnmatch.fnmatchcase(n, e) for e in goal.get("except", []))]
        for name in sorted(names):
            r = results[name]
            for field, limit in goal["limits"].items():
                if field in r:
                    rows.append((name, field, r[field], limit, r[field] <= limit, goal.get("note", "")))
    return rows


def fmt(x):
    if isinstance(x, float):
        return f"{x:.1f}" if abs(x) >= 10 else f"{x:.2f}"
    return str(x)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("directory")
    parser.add_argument("--goals")
    parser.add_argument("--baseline")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--commit", default="")
    parser.add_argument("--guard")
    parser.add_argument("--guard-only")
    args = parser.parse_args()

    results, errors = load(args.directory)
    json.dump({"commit": args.commit, "results": results, "errors": errors},
              open(os.path.join(args.directory, "results.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1, sort_keys=True)
    if SERIES:
        json.dump(SERIES, open(os.path.join(args.directory, "series.json"), "w", encoding="utf-8"), ensure_ascii=False, sort_keys=True)
    if TRACES:
        json.dump(TRACES, open(os.path.join(args.directory, "traces.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)

    baseline = {}
    if args.baseline:
        path = args.baseline if args.baseline.endswith(".json") else os.path.join(args.baseline, "results.json")
        baseline = json.load(open(path, encoding="utf-8")).get("results", {})

    goals = json.load(open(args.goals, encoding="utf-8"))["goals"] if args.goals else []
    rows = check(results, goals)
    failed = [r for r in rows if not r[4]]

    # 回归关卡
    guard_rows, guard_failed = [], []
    if args.guard:
        guard_rows = check(results, json.load(open(args.guard, encoding="utf-8"))["goals"])
        if args.guard_only:
            only = {tuple(line.split()[1:3]) for line in open(args.guard_only, encoding="utf-8") if line.strip()}
            guard_rows = [r for r in guard_rows if (r[0], r[1]) in only]
        guard_failed = [r for r in guard_rows if not r[4]]
        with open(os.path.join(args.directory, "guard-failed.txt"), "w", encoding="utf-8") as f:
            for n, field, _v, _l, _ok, _note in guard_failed:
                f.write(f"{SOURCES.get(n, n.split('.')[0])} {n} {field}\n")

    lines = [f"# 性能测量的结果（提交 {args.commit}）", ""]
    machine = os.path.join(args.directory, "machine.txt")
    if os.path.exists(machine):
        lines += [open(machine, encoding="utf-8").read().strip(), ""]
    if errors:
        lines += ["## 出错", ""] + [f"- {e}" for e in errors] + [""]
    lines += [f"## 目标：{len(rows) - len(failed)} / {len(rows)} 项达到", ""]
    if failed:
        lines += ["没达到的：", "", "| 项目 | 字段 | 结果 | 目标 | 说明 |", "|---|---|---:|---:|---|"]
        lines += [f"| {n} | {f} | {fmt(v)} | ≤ {fmt(l)} | {note} |" for n, f, v, l, _, note in failed]
        lines.append("")
    if args.guard:
        lines += [f"## 回归关卡：{len(guard_rows) - len(guard_failed)} / {len(guard_rows)} 项没有变慢", ""]
        if guard_failed:
            lines += ["超过上限的：", "", "| 项目 | 字段 | 结果 | 上限 |", "|---|---|---:|---:|"]
            lines += [f"| {n} | {f} | {fmt(v)} | ≤ {fmt(l)} |" for n, f, v, l, _, _note in guard_failed]
            lines.append("")
    lines += ["## 全部结果", "", "时间是毫秒。first：输入后这一帧画完的时间；busy：输入后 40 ms 里主线程忙的合计。", "",
              "| 项目 | 值 / P50 | P95 | 最差 | 超过 16.7 ms | 以前（值 / P95） |", "|---|---:|---:|---:|---:|---:|"]
    for name in sorted(results):
        r = results[name]
        old = baseline.get(name, {})
        before = fmt(old["value"]) if "value" in old else fmt(old["p95"]) if "p95" in old else ""
        if "value" in r:
            lines.append(f"| {name} | {fmt(r['value'])} {r.get('unit', '')} | | | | {before} |")
        else:
            lines.append(f"| {name} | {fmt(r['p50'])} | {fmt(r['p95'])} | {fmt(r['max'])} | {r.get('over16', 0)} / {r.get('n', 0)} | {before} |")
    open(os.path.join(args.directory, "summary.md"), "w", encoding="utf-8").write("\n".join(lines) + "\n")

    print(f"目标：{len(rows) - len(failed)} / {len(rows)} 项达到")
    for n, f, v, l, _, _note in failed[:60]:
        print(f"  没达到：{n} {f} = {fmt(v)}（目标 ≤ {fmt(l)}）")
    if len(failed) > 60:
        print(f"  …还有 {len(failed) - 60} 项，见 summary.md")
    for e in errors:
        print(f"  出错：{e}")
    if args.guard:
        print(f"回归关卡：{len(guard_rows) - len(guard_failed)} / {len(guard_rows)} 项没有变慢")
        for n, f, v, l, _, _note in guard_failed[:60]:
            print(f"  变慢了：{n} {f} = {fmt(v)}（上限 ≤ {fmt(l)}）")
        if guard_failed or errors:
            return 1
    return 1 if args.check and (failed or errors) else 0


if __name__ == "__main__":
    sys.exit(main())
