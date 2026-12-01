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

static id ECReturnNil(id, SEL)
{
	return nil;
}

//! NSResponder 和它全部子类（含 AppKit 内部的类，例如字段编辑器）。只比较指针，不给类发消息
static NSArray<Class> *ECResponderClasses()
{
	Class root = objc_getRequiredClass("NSResponder");
	NSMutableArray<Class> *result = [NSMutableArray array];
	unsigned int count = 0;
	Class *list = objc_copyClassList(&count);
	if (list == NULL) {
		return @[root];
	}
	for (unsigned int i = 0; i < count; ++i) {
		for (Class c = list[i]; c != Nil; c = class_getSuperclass(c)) {
			if (c == root) {
				[result addObject:list[i]];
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
	for (Class cls in ECResponderClasses()) {
		// 类自己（不是从父类继承来）的方法才换。没覆盖的子类用父类的，父类已经换过
		unsigned int count = 0;
		Method *methods = class_copyMethodList(cls, &count);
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
	for (Class cls in ECResponderClasses()) {
		[names addObject:@(class_getName(cls))];
	}
	return names;
}

@end
