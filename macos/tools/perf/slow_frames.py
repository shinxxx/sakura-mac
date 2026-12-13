#!/usr/bin/env python3
# Copyright (C) 2026, Sakura Editor Organization
#
# SPDX-License-Identifier: Zlib
"""
看慢的是哪几次、那时在做什么（性能第 7 步）。

    slow_frames.py 结果目录 [项目名的通配符…] [--limit 毫秒] [--top 行数] [--all]

读结果目录的 series.json（每一次的数值和线索）和 traces.json（run-perf.sh --trace-item 量的时候才有：
慢的那几次主线程的调用栈的合计）。每个项目打一行每一次的数值（超过 --limit 的加 *），
再打慢的每一次：第几次、毫秒、开始的时刻、画了几次・几行、主线程忙的每一段，和调用栈里出现得多的函数。
不写项目名时只打有慢的一次的项目。--all 连系统的函数也打（默认只打 App 自己的函数和最里面的函数）。
"""
import argparse
import fnmatch
import json
import os
import re
import subprocess

APP_IMAGES = ("Sakura Editor for Mac", "EditorBridge")


def demangle(names):
    """Swift 的符号名还原成看得懂的名字"""
    mangled = sorted({n for n in names if n.startswith(("$s", "_$s", "$S", "_$S"))})
    if not mangled:
        return {}
    try:
        out = subprocess.run(["xcrun", "swift-demangle", "--simplified"], input="\n".join(mangled),
                             capture_output=True, text=True, check=True).stdout.split("\n")
    except (OSError, subprocess.CalledProcessError):
        return {}
    return dict(zip(mangled, out))


def split(entry):
    """「符号名 [库]」→（符号名，库）"""
    m = re.match(r"^(.*) \[(.*)\]$", entry)
    return (m.group(1), m.group(2)) if m else (entry, "?")


def describe(trace, top, everything):
    lines = []
    names = [split(e[1])[0] for e in trace.get("inclusive", []) + trace.get("leaf", [])]
    readable = demangle(names)
    total = max(1, trace.get("stacks", 1))

    def row(count, entry):
        name, image = split(entry)
        return f"      {count:4d} {count * 100 // total:3d}%  {readable.get(name, name)[:110]}  [{image}]"

    shown = 0
    lines.append("    调用栈里出现的函数（出现在几个调用栈里）：")
    for count, entry in trace.get("inclusive", []):
        if not everything and split(entry)[1] not in APP_IMAGES:
            continue
        lines.append(row(count, entry))
        shown += 1
        if shown >= top:
            break
    lines.append("    最里面的函数（时间真正花在这里）：")
    for count, entry in trace.get("leaf", [])[:8]:
        lines.append(row(count, entry))
    return lines


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("directory")
    parser.add_argument("patterns", nargs="*")
    parser.add_argument("--limit", type=float, default=16.0)
    parser.add_argument("--top", type=int, default=18)
    parser.add_argument("--all", action="store_true")
    args = parser.parse_args()

    def load(name, default):
        path = os.path.join(args.directory, name)
        return json.load(open(path, encoding="utf-8")) if os.path.exists(path) else default

    series = load("series.json", {})
    traces = {}
    for t in load("traces.json", []):
        traces[(t["trace"], t["index"])] = t
    for name in sorted(series):
        s = series[name]
        values = s.get("values", [])
        slow = [i for i, v in enumerate(values) if v > args.limit]
        if args.patterns:
            if not any(fnmatch.fnmatchcase(name, p) for p in args.patterns):
                continue
        elif not slow:
            continue
        print(f"{name}（{len(values)} 次，超过 {args.limit:g} ms 的 {len(slow)} 次）")
        print("  " + " ".join(f"{v:.0f}{'*' if v > args.limit else ''}" for v in values))
        for i in slow:
            def at(key, default=""):
                column = s.get(key, [])
                return column[i] if i < len(column) else default
            cycles = " + ".join(f"{c:g}" for c in at("cycles", []))
            print(f"  第 {i + 1} 次：{values[i]:g} ms，开始后 {at('at')} ms，画 {at('draws')} 次 {at('rows')} 行，主线程忙的各段：{cycles}")
            if (name, i) in traces:
                print("\n".join(describe(traces[(name, i)], args.top, args.all)))
        print()


if __name__ == "__main__":
    main()
