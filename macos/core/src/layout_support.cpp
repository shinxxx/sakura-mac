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
std::function<bool()> SetBlockingHookMac(std::function<bool()> hook)
{
	// 回调里处理界面的事件时，别的文档可能开始另一个带进度的排版：这里只换不销毁，
	// 前一个钩子交还给调用方（它可能正在执行），由调用方在自己的排版结束后放回去
	std::swap(g_blockingHookMac, hook);
	return hook;
}
} // namespace sakura::core

BOOL BlockingHook(HWND /* hwndDlgCancel */)
{
	if (!g_blockingHookMac) return TRUE;
	// 拷到局部变量再调用：调用的途中全局的钩子可能被换掉（嵌套的排版）
	const std::function<bool()> hook = g_blockingHookMac;
	return hook() ? TRUE : FALSE;
}
