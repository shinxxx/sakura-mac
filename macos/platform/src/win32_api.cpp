/*! @file
	@brief Win32 API 的替代实现（非 Windows 平台）

	声明见 macos/platform/include/sakura_platform.h。

	Copyright (C) 2026, Sakura Editor Organization
	SPDX-License-Identifier: Zlib
*/
#include "StdAfx.h"

#include <algorithm>
#include <cerrno>
#include <chrono>
#include <csignal>
#include <ctime>
#include <cwctype>
#include <string>
#include <mutex>
#include <thread>
#include <unordered_map>

#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#if defined(__APPLE__)
#  include <CoreFoundation/CoreFoundation.h>
#  include <os/log.h>
#  include <xlocale.h>
#endif

namespace {

// 1601-01-01 到 1970-01-01 的 100 纳秒数
constexpr long long kEpochDiff100ns = 116444736000000000LL;

long long FileTimeToUnix100ns(const FILETIME& ft)
{
	const auto v = (static_cast<unsigned long long>(ft.dwHighDateTime) << 32) | ft.dwLowDateTime;
	return static_cast<long long>(v) - kEpochDiff100ns;
}

void TmToSystemTime(const std::tm& tm, int ms, SYSTEMTIME* st)
{
	st->wYear = static_cast<WORD>(tm.tm_year + 1900);
	st->wMonth = static_cast<WORD>(tm.tm_mon + 1);
	st->wDayOfWeek = static_cast<WORD>(tm.tm_wday);
	st->wDay = static_cast<WORD>(tm.tm_mday);
	st->wHour = static_cast<WORD>(tm.tm_hour);
	st->wMinute = static_cast<WORD>(tm.tm_min);
	st->wSecond = static_cast<WORD>(tm.tm_sec);
	st->wMilliseconds = static_cast<WORD>(ms);
}

std::tm SystemTimeToTm(const SYSTEMTIME& st)
{
	std::tm tm{};
	tm.tm_year = st.wYear - 1900;
	tm.tm_mon = st.wMonth - 1;
	tm.tm_mday = st.wDay;
	tm.tm_hour = st.wHour;
	tm.tm_min = st.wMinute;
	tm.tm_sec = st.wSecond;
	return tm;
}

bool IsValidSystemTime(const SYSTEMTIME& st)
{
	return st.wYear >= 1601 && st.wYear <= 30827 && st.wMonth >= 1 && st.wMonth <= 12
		&& st.wDay >= 1 && st.wDay <= 31 && st.wHour < 24 && st.wMinute < 60 && st.wSecond < 60
		&& st.wMilliseconds < 1000;
}

} // namespace

BOOL FileTimeToSystemTime(const FILETIME* lpFileTime, LPSYSTEMTIME lpSystemTime)
{
	if (!lpFileTime || !lpSystemTime) { errno = EINVAL; return FALSE; }
	const auto v = (static_cast<unsigned long long>(lpFileTime->dwHighDateTime) << 32) | lpFileTime->dwLowDateTime;
	if (v > 0x7FFFFFFFFFFFFFFFULL) { errno = EINVAL; return FALSE; }
	const long long t100 = FileTimeToUnix100ns(*lpFileTime);
	long long secs = t100 / 10000000;
	long long rem = t100 % 10000000;
	if (rem < 0) { rem += 10000000; --secs; }
	const std::time_t t = static_cast<std::time_t>(secs);
	std::tm tm{};
	if (!gmtime_r(&t, &tm)) return FALSE;
	TmToSystemTime(tm, static_cast<int>(rem / 10000), lpSystemTime);
	return TRUE;
}

BOOL SystemTimeToFileTime(const SYSTEMTIME* lpSystemTime, LPFILETIME lpFileTime)
{
	if (!lpSystemTime || !lpFileTime || !IsValidSystemTime(*lpSystemTime)) { errno = EINVAL; return FALSE; }
	std::tm tm = SystemTimeToTm(*lpSystemTime);
	const std::time_t t = timegm(&tm);
	const auto v = static_cast<unsigned long long>((static_cast<long long>(t) * 10000000) + lpSystemTime->wMilliseconds * 10000LL + kEpochDiff100ns);
	lpFileTime->dwLowDateTime = static_cast<DWORD>(v & 0xFFFFFFFFULL);
	lpFileTime->dwHighDateTime = static_cast<DWORD>(v >> 32);
	return TRUE;
}

BOOL SystemTimeToTzSpecificLocalTime(const void* lpTimeZone, const SYSTEMTIME* lpUniversalTime, LPSYSTEMTIME lpLocalTime)
{
	if (lpTimeZone || !lpUniversalTime || !lpLocalTime || !IsValidSystemTime(*lpUniversalTime)) { errno = EINVAL; return FALSE; }
	std::tm tm = SystemTimeToTm(*lpUniversalTime);
	const std::time_t t = timegm(&tm);
	std::tm local{};
	if (!localtime_r(&t, &local)) return FALSE;
	TmToSystemTime(local, lpUniversalTime->wMilliseconds, lpLocalTime);
	return TRUE;
}

void GetLocalTime(LPSYSTEMTIME lpSystemTime)
{
	const auto now = std::chrono::system_clock::now();
	const std::time_t t = std::chrono::system_clock::to_time_t(now);
	const auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(now.time_since_epoch()).count() % 1000;
	std::tm tm{};
	localtime_r(&t, &tm);
	TmToSystemTime(tm, static_cast<int>(ms), lpSystemTime);
}

void GetSystemTime(LPSYSTEMTIME lpSystemTime)
{
	const auto now = std::chrono::system_clock::now();
	const std::time_t t = std::chrono::system_clock::to_time_t(now);
	const auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(now.time_since_epoch()).count() % 1000;
	std::tm tm{};
	gmtime_r(&t, &tm);
	TmToSystemTime(tm, static_cast<int>(ms), lpSystemTime);
}

ULONGLONG GetTickCount64()
{
	return static_cast<ULONGLONG>(std::chrono::duration_cast<std::chrono::milliseconds>(
		std::chrono::steady_clock::now().time_since_epoch()).count());
}

DWORD GetTickCount()
{
	return static_cast<DWORD>(GetTickCount64());
}

void Sleep(DWORD dwMilliseconds)
{
	std::this_thread::sleep_for(std::chrono::milliseconds(dwMilliseconds));
}

int MulDiv(int nNumber, int nNumerator, int nDenominator)
{
	if (nDenominator == 0) return -1;
	const long long num = static_cast<long long>(nNumber) * nNumerator;
	long long q = num / nDenominator;
	const long long r = num % nDenominator;
	// Windows と同じく、余りの 2 倍が除数以上なら絶対値方向に丸める
	if (2 * (r < 0 ? -r : r) >= (nDenominator < 0 ? -static_cast<long long>(nDenominator) : nDenominator)) {
		q += ((num < 0) != (nDenominator < 0)) ? -1 : 1;
	}
	if (q > INT32_MAX || q < INT32_MIN) return -1;
	return static_cast<int>(q);
}

void OutputDebugStringA(const char* lpOutputString)
{
	if (!lpOutputString) return;
#if defined(__APPLE__)
	os_log_debug(OS_LOG_DEFAULT, "%{public}s", lpOutputString);
#endif
	std::fputs(lpOutputString, stderr);
}

void OutputDebugStringW(const WCHAR* lpOutputString)
{
	if (!lpOutputString) return;
	OutputDebugStringA(sakura::u16::to_utf8(lpOutputString).c_str());
}

void DebugBreak()
{
#if defined(__has_builtin)
#  if __has_builtin(__builtin_debugtrap)
	__builtin_debugtrap();
	return;
#  endif
#endif
	std::raise(SIGTRAP);
}

static thread_local DWORD t_lastError = 0;

DWORD GetLastError()
{
	return t_lastError;
}

void SetLastError(DWORD dwErrCode)
{
	t_lastError = dwErrCode;
}

// ---------------------------------------------------------------------------
// 文件
// ---------------------------------------------------------------------------

DWORD GetFileAttributesW(const WCHAR* lpFileName)
{
	if (!lpFileName) { SetLastError(ERROR_INVALID_PARAMETER); return INVALID_FILE_ATTRIBUTES; }
	const std::string path = sakura::u16::to_utf8(lpFileName);
	struct stat st {};
	if (::stat(path.c_str(), &st) != 0) { SetLastError(ERROR_FILE_NOT_FOUND); return INVALID_FILE_ATTRIBUTES; }
	DWORD attr = 0;
	if (S_ISDIR(st.st_mode)) attr |= FILE_ATTRIBUTE_DIRECTORY;
	if ((st.st_mode & (S_IWUSR | S_IWGRP | S_IWOTH)) == 0) attr |= FILE_ATTRIBUTE_READONLY;
	const auto slash = path.find_last_of('/');
	const auto name = slash == std::string::npos ? path : path.substr(slash + 1);
	if (name.size() > 1 && name[0] == '.' && name != "..") attr |= FILE_ATTRIBUTE_HIDDEN;
#if defined(__APPLE__)
	if (st.st_flags & UF_HIDDEN) attr |= FILE_ATTRIBUTE_HIDDEN;	// 第 43 步：Finder 的隐藏标志
#endif
	return attr ? attr : FILE_ATTRIBUTE_NORMAL;
}

BOOL SetFileAttributesW(const WCHAR* lpFileName, DWORD dwFileAttributes)
{
	if (!lpFileName) { SetLastError(ERROR_INVALID_PARAMETER); return FALSE; }
	const std::string path = sakura::u16::to_utf8(lpFileName);
	struct stat st {};
	if (::stat(path.c_str(), &st) != 0) { SetLastError(ERROR_FILE_NOT_FOUND); return FALSE; }
	mode_t mode = st.st_mode & 07777;
	if (dwFileAttributes & FILE_ATTRIBUTE_READONLY) {
		mode &= ~(S_IWUSR | S_IWGRP | S_IWOTH);
	} else if ((mode & (S_IWUSR | S_IWGRP | S_IWOTH)) == 0) {
		mode |= S_IWUSR;
	}
	if (mode != (st.st_mode & 07777) && ::chmod(path.c_str(), mode) != 0) { SetLastError(ERROR_ACCESS_DENIED); return FALSE; }
#if defined(__APPLE__)
	// 第 43 步：隐藏属性是 Finder 的隐藏标志（名字以 . 开头的文件总是隐藏的）
	const unsigned int flags = (dwFileAttributes & FILE_ATTRIBUTE_HIDDEN) ? (st.st_flags | UF_HIDDEN) : (st.st_flags & ~UF_HIDDEN);
	if (flags != st.st_flags && ::chflags(path.c_str(), flags) != 0) { SetLastError(ERROR_ACCESS_DENIED); return FALSE; }
#endif
	return TRUE;
}

int _waccess(const WCHAR* path, int mode)
{
	if (!path || (mode & ~6) != 0) { errno = EINVAL; return -1; }
	int amode = F_OK;
	if (mode & 2) amode |= W_OK;
	if (mode & 4) amode |= R_OK;
	return ::access(sakura::u16::to_utf8(path).c_str(), amode);
}

FILE* _wfopen(const WCHAR* filename, const WCHAR* mode)
{
	if (!filename || !mode) { errno = EINVAL; return nullptr; }
	// 去掉 Windows 专有的模式（ccs=… 和文本模式 t），macOS 的 fopen 不需要
	std::string m;
	for (const WCHAR* p = mode; *p && *p != u','; ++p) {
		if (*p != u't' && *p != u' ') m.push_back(static_cast<char>(*p));
	}
	FILE* const fp = std::fopen(sakura::u16::to_utf8(filename).c_str(), m.c_str());
	// 1.0.2（卡死测试）：macOS 用读的模式能「打开」文件夹，读的时候才失败，读到文件末尾为止的循环就停不下来
	// （アウトライン解析的ルールファイル留空、填了文件夹时）。与 Windows 相同，文件夹打不开（EACCES）
	struct stat st {};
	if (fp && ::fstat(::fileno(fp), &st) == 0 && S_ISDIR(st.st_mode)) {
		std::fclose(fp);
		errno = EACCES;
		return nullptr;
	}
	return fp;
}

// ---------------------------------------------------------------------------
// 虚拟内存：用 mmap 实现。MEM_RELEASE 时 Windows 不需要大小，这里记住每块的大小
// ---------------------------------------------------------------------------
namespace {
std::mutex g_virtualMutex;
std::unordered_map<void*, size_t>& VirtualBlocks()
{
	static std::unordered_map<void*, size_t> blocks;
	return blocks;
}
} // namespace

LPVOID VirtualAlloc(LPVOID lpAddress, SIZE_T dwSize, DWORD flAllocationType, DWORD flProtect)
{
	if (lpAddress || dwSize == 0 || (flAllocationType & (MEM_COMMIT | MEM_RESERVE)) != (MEM_COMMIT | MEM_RESERVE) || flProtect != PAGE_READWRITE) {
		SetLastError(ERROR_INVALID_PARAMETER);
		return nullptr;
	}
	void* p = ::mmap(nullptr, dwSize, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
	if (p == MAP_FAILED) {
		SetLastError(ERROR_NOT_ENOUGH_MEMORY);
		return nullptr;
	}
	std::lock_guard lock(g_virtualMutex);
	VirtualBlocks()[p] = dwSize;
	return p;
}

BOOL VirtualFree(LPVOID lpAddress, SIZE_T dwSize, DWORD dwFreeType)
{
	if (dwFreeType != MEM_RELEASE || dwSize != 0) { SetLastError(ERROR_INVALID_PARAMETER); return FALSE; }
	size_t size = 0;
	{
		std::lock_guard lock(g_virtualMutex);
		auto it = VirtualBlocks().find(lpAddress);
		if (it == VirtualBlocks().end()) { SetLastError(ERROR_INVALID_ADDRESS); return FALSE; }
		size = it->second;
		VirtualBlocks().erase(it);
	}
	return ::munmap(lpAddress, size) == 0 ? TRUE : FALSE;
}

// ---------------------------------------------------------------------------
// 全局内存（第 21 步）。句柄指向下面的管理信息，数据紧跟在后面
// ---------------------------------------------------------------------------
namespace {
struct GlobalBlock {
	SIZE_T size;
	alignas(std::max_align_t) unsigned char data[1];
};
} // namespace

HGLOBAL GlobalAlloc(UINT uFlags, SIZE_T dwBytes)
{
	const auto total = offsetof(GlobalBlock, data) + (dwBytes ? dwBytes : 1);
	void* p = (uFlags & GMEM_ZEROINIT) ? std::calloc(1, total) : std::malloc(total);
	if (!p) {
		SetLastError(ERROR_NOT_ENOUGH_MEMORY);
		return nullptr;
	}
	static_cast<GlobalBlock*>(p)->size = dwBytes;
	return static_cast<HGLOBAL>(p);
}

HGLOBAL GlobalFree(HGLOBAL hMem)
{
	std::free(hMem);
	return nullptr;	// 成功
}

LPVOID GlobalLock(HGLOBAL hMem)
{
	if (!hMem) {
		SetLastError(ERROR_INVALID_HANDLE);
		return nullptr;
	}
	return static_cast<GlobalBlock*>(hMem)->data;
}

BOOL GlobalUnlock(HGLOBAL hMem)
{
	// Windows：锁计数变成 0 时返回 FALSE（GetLastError() は NO_ERROR）
	(void)hMem;
	SetLastError(NO_ERROR);
	return FALSE;
}

SIZE_T GlobalSize(HGLOBAL hMem)
{
	return hMem ? static_cast<GlobalBlock*>(hMem)->size : 0;
}

// ---------------------------------------------------------------------------
// Shlwapi：PathMatchSpecW（第 21 步）
// ---------------------------------------------------------------------------
WCHAR FileNameUpper(WCHAR c) noexcept
{
	if (c < 0x80) return u'a' <= c && c <= u'z' ? WCHAR(c - u'a' + u'A') : c;
	// 制御コード、サロゲート。µ・ı・ſ は Windows では大文字にならない
	if (c < 0xA0 || c == 0xB5 || c == 0x131 || c == 0x17F || (0xD800 <= c && c <= 0xDFFF)) return c;
	// towupper() は C ロケールでは ASCII だけなので、Unicode のロケールで変換する（skr_towupper と同じ）
	static const locale_t locale = [] {
		locale_t l = ::newlocale(LC_CTYPE_MASK, "en_US.UTF-8", nullptr);
		return l ? l : ::newlocale(LC_CTYPE_MASK, "C.UTF-8", nullptr);
	}();
	return locale ? WCHAR(::towupper_l(wint_t(c), locale)) : c;
}

// 第 8 次全面测试（C28）：以前「?」一定要有一个字，"xxx.*" 也匹配 "xxx"，大小写只看半角字母，和 Windows 不同
bool FileNameMatch(std::u16string_view f, std::u16string_view p) noexcept
{
	constexpr auto npos = std::u16string_view::npos;
	size_t i = 0, j = 0;
	size_t starP = npos, starF = 0;	// 最后一个「*」后面的模式的开头，和它现在从名字的哪里开始比
	for (;;) {
		if (i == f.size()) {
			const auto rest = p.substr(j);
			if (rest.empty() || rest == u"*" || rest == u"*.*" || rest == u"?" || rest == u"?.*") return true;
		} else if (j < p.size() && p[j] == u'*') {
			const auto rest = p.substr(j + 1);
			if (rest.empty() || rest == u".*") return true;
			starP = ++j;
			starF = i;
			continue;
		} else if (j < p.size() && (p[j] == u'?' || FileNameUpper(p[j]) == FileNameUpper(f[i]))) {
			++i;
			++j;
			continue;
		}
		// 不一致：最后一个「*」多包括一个字，再比（「*」后面还有模式时，至少要剩一个字）
		if (starP == npos || ++starF >= f.size()) return false;
		i = starF;
		j = starP;
	}
}

std::u16string ComposeFileName(std::u16string_view name)
{
	std::u16string result(name);
#if defined(__APPLE__)
	const auto combining = [](char16_t c) {
		return (0x0300 <= c && c <= 0x036F) || c == 0x3099 || c == 0x309A || (0x1100 <= c && c <= 0x11FF);
	};
	if (std::none_of(name.begin(), name.end(), combining)) return result;
	// 只合成「基本字符＋组合字符」的部分：NFC 还会把 CJK 兼容汉字（U+FA19 等）换成别的字，不能整个名字一起做
	result.clear();
	for (size_t i = 0; i < name.size();) {
		if (!combining(name[i])) {
			result += name[i++];
			continue;
		}
		size_t end = i;
		while (end < name.size() && combining(name[end])) ++end;
		std::u16string part;
		if (!result.empty()) {	// 前面的基本字符（可能是代理对）
			const size_t n = result.size() >= 2 && (result.back() & 0xFC00) == 0xDC00 ? 2 : 1;
			part = result.substr(result.size() - n);
			result.resize(result.size() - n);
		}
		part += name.substr(i, end - i);
		if (CFMutableStringRef s = CFStringCreateMutable(nullptr, 0)) {
			CFStringAppendCharacters(s, reinterpret_cast<const UniChar*>(part.data()), CFIndex(part.size()));
			CFStringNormalize(s, kCFStringNormalizationFormC);
			part.resize(size_t(CFStringGetLength(s)));
			CFStringGetCharacters(s, CFRangeMake(0, CFIndex(part.size())), reinterpret_cast<UniChar*>(part.data()));
			CFRelease(s);
		}
		result += part;
		i = end;
	}
#endif
	return result;
}

BOOL PathMatchSpecW(const WCHAR* pszFile, const WCHAR* pszSpec)
{
	if (!pszFile || !pszSpec) return FALSE;
	if (!*pszSpec) return TRUE;	// Windows 相同
	const std::u16string file = ComposeFileName(pszFile), specs = ComposeFileName(pszSpec);
	for (size_t begin = 0;;) {
		const size_t end = std::min(specs.find(u';', begin), specs.size());
		while (begin < end && specs[begin] == u' ') ++begin;	// 模式前面的空格不算（后面的算）
		if (FileNameMatch(file, std::u16string_view(specs).substr(begin, end - begin))) return TRUE;
		if (end == specs.size()) return FALSE;
		begin = end + 1;
	}
}
