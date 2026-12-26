// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import ObjectiveC

/// 测试用：把 Objective-C 的方法临时换成别的，数它被叫了几次、带着什么参数。
/// 「没有白做」（同样的东西没有再量一次、没有取出不用的文字）不能用时间判断，用这个数次数；App 的代码里不用加计数器。
final class CallSpy {
    private let method: Method
    private let original: IMP
    private var active = true

    /// replacement：给它原来的实现，返回代替它的块（用 CallSpy.block 包一下；第一个参数是 self，没有 _cmd）。
    /// 类方法传 object_getClass(类)
    init(_ type: AnyClass?, _ selector: Selector, _ replacement: (IMP) -> AnyObject) {
        guard let type, let method = class_getInstanceMethod(type, selector) else { fatalError("没有这个方法：\(selector)") }
        self.method = method
        original = method_getImplementation(method)
        method_setImplementation(method, imp_implementationWithBlock(replacement(original)))
    }

    /// 换回来
    func stop() {
        guard active else { return }
        active = false
        method_setImplementation(method, original)
    }

    deinit { stop() }

    /// @convention(block) 的闭包 → imp_implementationWithBlock 能用的对象
    static func block<T>(_ block: T) -> AnyObject { unsafeBitCast(block, to: AnyObject.self) }
}

/// 数 NSString 的 size(withAttributes:)・draw(in:withAttributes:)（按文字分开数）
final class StringDrawingSpy {
    private(set) var measured: [String: Int] = [:]
    private(set) var drawn: [String: Int] = [:]
    private var spies: [CallSpy] = []

    init() {
        let measure = #selector(NSString.size(withAttributes:)), draw = #selector(NSString.draw(in:withAttributes:))
        typealias Measure = @convention(c) (NSString, Selector, NSDictionary?) -> NSSize
        typealias Draw = @convention(c) (NSString, Selector, NSRect, NSDictionary?) -> Void
        spies.append(CallSpy(NSString.self, measure) { original in
            let block: @convention(block) (NSString, NSDictionary?) -> NSSize = { [unowned self] string, attributes in
                self.measured[string as String, default: 0] += 1
                return unsafeBitCast(original, to: Measure.self)(string, measure, attributes)
            }
            return CallSpy.block(block)
        })
        spies.append(CallSpy(NSString.self, draw) { original in
            let block: @convention(block) (NSString, NSRect, NSDictionary?) -> Void = { [unowned self] string, rect, attributes in
                self.drawn[string as String, default: 0] += 1
                unsafeBitCast(original, to: Draw.self)(string, draw, rect, attributes)
            }
            return CallSpy.block(block)
        })
    }

    func stop() { spies.forEach { $0.stop() } }
    deinit { stop() }
}
