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
#import <mach-o/dyld.h>
#include <vector>

static id ECReturnNil(id, SEL)
{
	return nil;
}

//! NSResponder 和它全部子类（含 AppKit 内部的类，例如字段编辑器）：全部的类一个一个看（以前的做法）。
//! 类只当作裸指针处理，不给类发任何消息：放进 NSArray（retain）也会让类的 +initialize 运行，
//! UIKit 的类（UINSServiceViewController 等）在 Mac 的 App 里 +initialize 会断言失败（CI 2026-12-01）
static std::vector<const void *> ECResponderClassesByFullList()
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

//! 同上。性能第 6 步：objc_copyClassList 要把进程里全部的类（3 万多个）都准备好，启动时花 35 ms、多占约 12 MB 内存。
//! objc_enumerateClasses 按映像只找 NSResponder 的子类，不动别的类（约 5 ms，内存几乎不增加）。找到的类和上面一样
//! （TouchBarTests 比较两种做法的结果）。只有 SwiftUI 的泛型的实例（NSHostingView<…>，用到时才做出来的类）这里找不到：
//! 旧做法也只换到启动时碰巧已经有的一个，本 App 不用 SwiftUI 的画面
static std::vector<const void *> ECResponderClasses()
{
	if (@available(macOS 13.0, *)) {
		const void *root = (__bridge const void *)objc_getRequiredClass("NSResponder");
		std::vector<const void *> result;
		std::vector<const void *> *out = &result;
		result.push_back(root);
		void (^add)(__unsafe_unretained Class, BOOL *) = ^(__unsafe_unretained Class cls, BOOL *) {
			const void *pointer = (__bridge const void *)cls;
			if (pointer != root) {
				out->push_back(pointer);
			}
		};
		const uint32_t images = _dyld_image_count();
		for (uint32_t i = 0; i < images; ++i) {
			const struct mach_header *header = _dyld_get_image_header(i);
			if (header != NULL) {
				objc_enumerateClasses(header, NULL, NULL, (__bridge Class)root, add);
			}
		}
		objc_enumerateClasses(OBJC_DYNAMIC_CLASSES, NULL, NULL, (__bridge Class)root, add);	// 运行中做出来的类
		return result;
	}
	return ECResponderClassesByFullList();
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

+ (NSArray<NSString *> *)responderClassNamesByFullList
{
	NSMutableArray<NSString *> *names = [NSMutableArray array];
	for (const void *cls : ECResponderClassesByFullList()) {
		[names addObject:@(class_getName((__bridge Class)cls))];
	}
	return names;
}

+ (NSArray<NSString *> *)methodOwnerNamesByFullList:(BOOL)byFullList
{
	SEL selectors[] = { sel_registerName("touchBar"), sel_registerName("makeTouchBar") };
	NSMutableArray<NSString *> *names = [NSMutableArray array];
	for (const void *cls : (byFullList ? ECResponderClassesByFullList() : ECResponderClasses())) {
		unsigned int count = 0;
		Method *methods = class_copyMethodList((__bridge Class)cls, &count);
		BOOL owns = NO;
		for (unsigned int i = 0; i < count; ++i) {
			SEL name = method_getName(methods[i]);
			if (name == selectors[0] || name == selectors[1]) {
				owns = YES;
			}
		}
		free(methods);
		if (owns) {
			[names addObject:@(class_getName((__bridge Class)cls))];
		}
	}
	return names;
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
