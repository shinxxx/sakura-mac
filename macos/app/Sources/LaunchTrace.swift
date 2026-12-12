// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import Foundation

/// 性能第 6 步：量启动（`-SakuraUITesting YES -SakuraPerfBench startup`）时，记下启动走到各个阶段的时刻
/// （进程开始后的毫秒）。PerfBench 把它们写进结果（startup.phase.名字）。平时什么也不做
enum LaunchTrace {
    nonisolated(unsafe) static var marks: [(name: String, at: Double)] = []
    static let isEnabled = UserDefaults.standard.bool(forKey: "SakuraUITesting")
        && UserDefaults.standard.string(forKey: "SakuraPerfBench") == "startup"

    /// 同一个名字只记第一次
    static func mark(_ name: String) {
        guard isEnabled, !marks.contains(where: { $0.name == name }) else { return }
        marks.append((name, msSinceProcessStart()))
    }

    /// 进程开始的时刻到现在，毫秒
    static func msSinceProcessStart() -> Double {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return -1 }
        let start = info.kp_proc.p_un.__p_starttime
        var now = timeval()
        gettimeofday(&now, nil)
        return Double(now.tv_sec - start.tv_sec) * 1000 + Double(now.tv_usec - start.tv_usec) / 1000
    }
}
