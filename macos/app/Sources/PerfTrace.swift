// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import Darwin
import Foundation

/// 性能测量（性能第 7 步）：慢的那一次主线程在做什么。
///
/// `-SakuraPerfBench 场面 -SakuraPerfTrace "项目名的通配符[,…]"` 时才做（平时不建线程、什么也不做）。
/// 另一个线程每约 1 毫秒把主线程停一下，记下调用栈（帧指针的链）再放开；一次操作量完以后，
/// 慢的那几次的调用栈按函数名合计，写进结果（run-perf.sh --trace-item、slow_frames.py）。
/// 开着的时候每一次操作会慢一点，所以带 -SakuraPerfTrace 量的数字不当结果用。
final class PerfStackTracer: @unchecked Sendable {
    static let depth = 96
    /// 一次操作最多记这么多个调用栈（约 4 秒），再多不记
    static let capacity = 4000

    private let thread: thread_t
    private let low: UInt
    private let high: UInt
    private let frames: UnsafeMutablePointer<UInt>
    private let lengths: UnsafeMutablePointer<Int32>
    private let lock: UnsafeMutablePointer<os_unfair_lock>
    private var count = 0
    private var active = false

    /// 在主线程上建
    init() {
        thread = mach_thread_self()
        let me = pthread_self()
        high = UInt(bitPattern: pthread_get_stackaddr_np(me))
        low = high - UInt(pthread_get_stacksize_np(me))
        frames = .allocate(capacity: Self.depth * Self.capacity)
        lengths = .allocate(capacity: Self.capacity)
        lock = .allocate(capacity: 1)
        lock.initialize(to: os_unfair_lock())
        let sampler = Thread { [unowned self] in
            while true {
                usleep(900)
                self.capture()
            }
        }
        sampler.name = "PerfStackTracer"
        sampler.qualityOfService = .userInteractive
        sampler.start()
    }

    /// 主线程停着的这一段里不能分配内存、不能拿别的锁（主线程可能正拿着 malloc 的锁）：只读线程的状态和栈上的内存
    private func capture() {
        os_unfair_lock_lock(lock)
        defer { os_unfair_lock_unlock(lock) }
        guard active, count < Self.capacity else { return }
        guard thread_suspend(thread) == KERN_SUCCESS else { return }
        var state = arm_thread_state64_t()
        var size = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &state) {
            $0.withMemoryRebound(to: natural_t.self, capacity: Int(size)) { thread_get_state(thread, ARM_THREAD_STATE64, $0, &size) }
        }
        var n = 0
        if result == KERN_SUCCESS {
            // 系统的库的返回地址带签名（高位）：只留地址的部分
            let mask: UInt = 0x0000_7FFF_FFFF_FFFF
            let out = frames + count * Self.depth
            out[0] = UInt(state.__pc) & mask
            n = 1
            var fp = UInt(state.__fp)
            while n < Self.depth, fp >= low, fp &+ 16 <= high, fp & 7 == 0 {
                guard let p = UnsafePointer<UInt>(bitPattern: fp) else { break }
                let address = p[1] & mask
                if address == 0 { break }
                out[n] = address
                n += 1
                let next = p[0]
                if next <= fp { break }
                fp = next
            }
        }
        thread_resume(thread)
        if n > 0 {
            lengths[count] = Int32(n)
            count += 1
        }
    }

    func begin() {
        os_unfair_lock_lock(lock)
        count = 0
        active = true
        os_unfair_lock_unlock(lock)
    }

    /// 停下，返回记下的调用栈（每个从最里面的函数到最外面）
    func end(keep: Bool) -> [[UInt]] {
        os_unfair_lock_lock(lock)
        active = false
        let n = count
        os_unfair_lock_unlock(lock)
        guard keep else { return [] }
        return (0..<n).map { i in Array(UnsafeBufferPointer(start: frames + i * Self.depth, count: Int(lengths[i]))) }
    }

    private static var names: [UInt: String] = [:]

    /// 地址 → 「函数名 [库]」（函数名是没有还原的符号名，slow_frames.py 还原）
    static func symbol(_ address: UInt) -> String {
        if let name = names[address] { return name }
        var info = Dl_info()
        var name = String(format: "0x%lx", address)
        if dladdr(UnsafeRawPointer(bitPattern: address), &info) != 0 {
            let image = info.dli_fname.map { (String(cString: $0) as NSString).lastPathComponent } ?? "?"
            if let s = info.dli_sname { name = "\(String(cString: s)) [\(image)]" } else { name = "? [\(image)]" }
        }
        names[address] = name
        return name
    }

    /// 调用栈的合计：每个函数出现在几个调用栈里（inclusive）、几次是最里面（self）。多的在前
    static func summarize(_ stacks: [[UInt]], top: Int = 60) -> (inclusive: [[Any]], leaf: [[Any]]) {
        var inclusive: [String: Int] = [:], leaf: [String: Int] = [:]
        for stack in stacks {
            var seen = Set<String>()
            for (i, address) in stack.enumerated() {
                let name = symbol(address)
                if i == 0 { leaf[name, default: 0] += 1 }
                if seen.insert(name).inserted { inclusive[name, default: 0] += 1 }
            }
        }
        func list(_ d: [String: Int], _ n: Int) -> [[Any]] {
            d.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(n).map { [$0.value, $0.key] }
        }
        return (list(inclusive, top), list(leaf, 15))
    }
}
