#!/usr/bin/env python3
"""回归关卡的上限（guard.json）的生成（性能第 6 步）。

    make_guard.py 现状的results.json [输出的guard.json]

把一次测量的结果（run-perf.sh 的 results.json，例如 current.json）加上余量，写成 guard.json。
`run-perf.sh --guard` 量完后和它比，超过上限就是变慢了（返回 1）。
余量留得宽：同一台 Mac 两次量的数字本来就有波动，这里要抓的是「明显变慢」，不是几个百分点的差。
性能改好了以后重新量一次、重新生成，上限就跟着收紧。上限是按 Apple M1 上的数字定的，换了机器要重新生成。
"""
import json
import math
import sys


def limits_for(name, r):
    """这个项目要查的字段和上限。不查的返回 None"""
    unit = r.get("unit", "")
    if name.startswith(("wrap1m.middle.", "wrap1m.tail.", "wrap1m.scroll.scroller_jump.")):
        # 折り返し开着的大文件的中部・末尾（性能第 7 步量出来的问题，还没修）：每次要从头数排版行，
        # 两次量出来能差几倍（63 ms 和 416 ms）。修好以后把这一条去掉，让关卡管起来
        return None
    if "p50" in r:
        if name.endswith(".busy"):
            return None  # busy 是 first 的补充，波动大
        if r.get("n", 0) < 8:
            # 只量了几次的项目（一行 200 万字的撤销、输入法的确定等）：几次里有快有慢，中间值两次量出来能差好几倍，
            # 只查最差的一次（1.6 倍或 +10 ms，至少 33 ms）
            return {"max": math.ceil(max(r["max"] * 1.6, r["max"] + 10, 33))}
        # 中间值：1.6 倍或 +5 ms；P95：2 倍或 +10 ms（至少 33 ms＝两帧）
        return {"p50": math.ceil(max(r["p50"] * 1.6, r["p50"] + 5)),
                "p95": math.ceil(max(r["p95"] * 2, r["p95"] + 10, 33))}
    if "value" not in r:
        return None
    v = r["value"]
    if name == "typing.burst_lost_chars" or name.endswith((".blank_rows", ".documents_leaked")):
        return {"value": 0}  # 不丢字、滚动中没有空白的行、关闭后文档被释放：一个也不行
    if name == "soak.memory_growth_per_round":
        return {"value": 0.5}  # 长时间使用内存不一直涨：和目标相同（现在的数字接近 0，乘余量没有意义）
    if unit == "ms":
        if name in ("prepare",) or name.endswith((".settled_at", ".typed_at", ".first_key")) or ".phase." in name:
            return None  # 准备文件的时间、量法上波动大的、启动各阶段的时刻（合计由 window_ready 查）
        if name.endswith((".open_max_stall", ".max_stall")):
            return {"value": math.ceil(max(v * 2, v + 50))}
        return {"value": math.ceil(max(v * 1.6, v + 30))}
    if unit == "MB":
        if name.endswith("memory_leftover"):
            return {"value": math.ceil(max(v, 0) + 30)}
        return {"value": math.ceil(v * 1.25 + 15)}
    if unit == "%":
        return {"value": round(max(v * 2.5, v + 1), 1)}
    if unit == "/s":
        return {"value": math.ceil(max(v * 2.5, v + 3))}
    return None  # 行数、个数、滚动的距离：不是快慢


def make(results):
    goals = []
    for name in sorted(results):
        limits = limits_for(name, results[name])
        if limits:
            goals.append({"match": name, "limits": limits})
    return goals


def main():
    source = json.load(open(sys.argv[1], encoding="utf-8"))
    out = sys.argv[2] if len(sys.argv) > 2 else "guard.json"
    data = {
        "comment": "回归关卡的上限（make_guard.py 从现状的结果生成，不要手改）。run-perf.sh --guard 用。"
                   f"生成时的提交：{source.get('commit', '')}",
        "goals": make(source["results"]),
    }
    with open(out, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=1)
        f.write("\n")
    print(f"{out}：{len(data['goals'])} 项")


if __name__ == "__main__":
    main()
