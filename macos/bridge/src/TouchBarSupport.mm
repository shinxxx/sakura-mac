/*! @file
	@brief 不使用 Touch Bar（2026-12-01）。见 EditorBridge.h 的 ECTouchBar
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#import "EditorBridge.h"
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <vector>

static id ECReturnNil(id, SEL)
{
	return nil;
}

//! NSResponder 和它全部子类（含 AppKit 内部的类，例如字段编辑器）。
//! 类只当作裸指针处理，不给类发任何消息：放进 NSArray（retain）也会让类的 +initialize 运行，
//! UIKit 的类（UINSServiceViewController 等）在 Mac 的 App 里 +initialize 会断言失败（CI 2026-12-01）
static std::vector<const void *> ECResponderClasses()
{
	const void *root = (__bridge const void *)objc_getRequiredClass("NSResponder");
	std::vector<const void *> result;
	unsigned int count = 0;
	Class __unsafe_unretained *list = objc_copyClassList(&count);
	if (list == NULL) {
		result.push_back(root);
		return result;
	}
	for (unsigned int i = 0; i < count; ++i) {
		const void *cls = (__bridge const void *)list[i];
		for (const void *c = cls; c != nullptr; c = (__bridge const void *)class_getSuperclass((__bridge Class)c)) {
			if (c == root) {
				result.push_back(cls);
				break;
			}
		}
	}
	free(list);
	return result;
}

@implementation ECTouchBar

+ (NSInteger)disableAll
{
	static BOOL done = NO;
	if (done) {
		return 0;
	}
	done = YES;
	SEL selectors[] = { sel_registerName("touchBar"), sel_registerName("makeTouchBar") };
	NSInteger replaced = 0;
	for (const void *cls : ECResponderClasses()) {
		// 类自己（不是从父类继承来）的方法才换。没覆盖的子类用父类的，父类已经换过
		unsigned int count = 0;
		Method *methods = class_copyMethodList((__bridge Class)cls, &count);
		for (unsigned int i = 0; i < count; ++i) {
			SEL name = method_getName(methods[i]);
			for (SEL sel : selectors) {
				if (name == sel) {
					method_setImplementation(methods[i], (IMP)ECReturnNil);
					++replaced;
				}
			}
		}
		free(methods);
	}
	return replaced;
}

+ (NSArray<NSString *> *)responderClassNames
{
	NSMutableArray<NSString *> *names = [NSMutableArray array];
	for (const void *cls : ECResponderClasses()) {
		[names addObject:@(class_getName((__bridge Class)cls))];
	}
	return names;
}

@end
