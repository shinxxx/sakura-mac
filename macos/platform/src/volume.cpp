/*! @file
	@brief 路径所在的卷是不是本机的（第 52 步：IsLocalDrive 的 Mac 版）

	原来用 statfs 的 MNT_LOCAL。statfs 是 Apple 的「需要说明理由的 API」（磁盘空间类），
	用途（判断是不是网络卷）不在可以申报的理由里，所以改用 CoreFoundation 的 kCFURLVolumeIsLocalKey。
	这个文件不包含 Windows 的类型（StdAfx.h、sakura_platform.h），以免与 CoreFoundation 的类型冲突。
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include <string>

#if defined(__APPLE__)
#include <CoreFoundation/CoreFoundation.h>
#endif

bool SakuraIsLocalVolume(const std::string& utf8Path)
{
#if defined(__APPLE__)
	CFURLRef url = CFURLCreateFromFileSystemRepresentation(kCFAllocatorDefault,
		reinterpret_cast<const UInt8*>(utf8Path.data()), static_cast<CFIndex>(utf8Path.size()), false);
	if (!url) return true;
	CFBooleanRef local = nullptr;
	const Boolean ok = CFURLCopyResourcePropertyForKey(url, kCFURLVolumeIsLocalKey, &local, nullptr);
	CFRelease(url);
	if (!ok || !local) return true;		// 取不到时（文件不存在等）：本机（与原来的 statfs 失败时相同）
	const bool result = CFBooleanGetValue(local);
	CFRelease(local);
	return result;
#else
	(void)utf8Path;
	return true;
#endif
}
