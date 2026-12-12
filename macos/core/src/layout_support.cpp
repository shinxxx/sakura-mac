/*! @file
	@brief 排版（doc/layout）在 Mac 版用到的、属于窗口的部分的替代（计划第 27 步）

	- DpiScaleX / DpiScaleY（util/window.cpp）：把设置里的像素数（文字间隔等）按屏幕的 DPI 放大。
	  Mac 版的坐标单位是“点”，高分辨率屏幕由系统放大，所以照原样返回（相当于 Windows 的 96 DPI）。
	- BlockingHook（util/window.cpp）：大文件排版时处理窗口消息，让进度条和取消按钮能动。
	  性能第 5 步起：打开大文件、改折り返し时登记了进度的回调（SetBlockingHookMac）的期间，
	  在这里调用它（返回 false 是取消）；没有登记时什么也不做、总是“继续”。

	第 27 步到第 32 步这里还有一个没有色分け的 CColorStrategyPool，
	第 33 步移植了原版的色分け（view/colors），已经删除（见 color_support.cpp）。
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "StdAfx.h"
#include "util/window.h"

#include <functional>

LONG DpiScaleX(LONG x)
{
	return x;
}

LONG DpiScaleY(LONG y)
{
	return y;
}

namespace {
// 只在调用排版的线程（主线程）上用：排版的工作线程不调用 BlockingHook
std::function<bool()> g_blockingHookMac;
}

namespace sakura::core {
void SetBlockingHookMac(std::function<bool()> hook)
{
	g_blockingHookMac = std::move(hook);
}
} // namespace sakura::core

BOOL BlockingHook(HWND /* hwndDlgCancel */)
{
	if (g_blockingHookMac) return g_blockingHookMac() ? TRUE : FALSE;
	return TRUE;
}
