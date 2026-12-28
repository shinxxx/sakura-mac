/*! @file
	@brief Win32 文件 API 的替代实现（非 Windows 平台，阶段 1 第 20 步）

	原版读文件（io/CFileLoad）、检查文件能否读写（io/CFile）用到的 Win32 文件函数，用 POSIX 实现。
	声明见 macos/platform/include/sakura_platform.h。

	与 Windows 不同的地方：
	- 共享模式（FILE_SHARE_*）不起作用。Windows 用它禁止其他程序同时写文件（原版的“排他控制”设置），
	  macOS 没有这种强制锁，改用文件协调（NSFileCoordinator）的做法在第 29 步“打开与保存”决定。
	- CreateFileMappingW 只支持映射文件；不支持不带文件的命名共享内存（原版多进程共享设置用，
	  Mac 版是单进程，第 21 步改成普通对象）。

	Copyright (C) 2026, Sakura Editor Organization
	SPDX-License-Identifier: Zlib
*/
#include "StdAfx.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <cerrno>
#include <csignal>
#include <functional>
#include <iterator>
#include <memory>
#include <mutex>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

#include <dirent.h>
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

namespace {

//! HANDLE 指向的对象。文件和文件映射共用 CloseHandle
struct PlatformHandle {
	enum class Kind { File, Mapping } kind;
	int fd = -1;            //!< 文件：打开的描述符；映射：复制的描述符
	bool writable = false;
	ULONGLONG size = 0;     //!< 映射：映射的大小
};

DWORD ErrnoToWin32(int e)
{
	switch (e) {
	case ENOENT:  return ERROR_FILE_NOT_FOUND;
	case ENOTDIR: return ERROR_PATH_NOT_FOUND;
	case EACCES:
	case EPERM:
	case EROFS:
	case EISDIR:  return ERROR_ACCESS_DENIED;
	case EEXIST:  return ERROR_FILE_EXISTS;
	case ENOMEM:  return ERROR_NOT_ENOUGH_MEMORY;
	case EBUSY:
	case ETXTBSY: return ERROR_SHARING_VIOLATION;
	case EINVAL:  return ERROR_INVALID_PARAMETER;
	default:      return ERROR_GEN_FAILURE;
	}
}

PlatformHandle* ToHandle(HANDLE h, PlatformHandle::Kind kind)
{
	if (!h || h == INVALID_HANDLE_VALUE) return nullptr;
	auto* p = static_cast<PlatformHandle*>(h);
	return p->kind == kind ? p : nullptr;
}

//! timespec → FILETIME
FILETIME ToFileTime(const timespec& ts)
{
	constexpr long long kEpochDiff100ns = 116444736000000000LL;
	const auto v = static_cast<unsigned long long>(ts.tv_sec * 10000000LL + ts.tv_nsec / 100 + kEpochDiff100ns);
	return FILETIME{ static_cast<DWORD>(v & 0xFFFFFFFFu), static_cast<DWORD>(v >> 32) };
}

// MapViewOfFile 返回的地址和大小（UnmapViewOfFile 时要用）。大小是 0 的是 ReadIntoHeap 读的（用 free 释放）
std::mutex g_viewMutex;
std::unordered_map<const void*, size_t>& Views()
{
	static std::unordered_map<const void*, size_t> views;
	return views;
}

// 只读的映射（第 7 次全面重测 S87）。Windows 上别的程序不能截短正在映射的文件；macOS 上可以，之后读到没有了的部分会收到
// SIGBUS，App 就闪退（网络上的文件断开时也一样）。所以：
// - 打开文件（ReadWholeFileScope 的期间）和小文件：不映射，把内容读进内存（ReadIntoMemory，小文件用 ReadIntoHeap）
// - 其他（Grep 会找到很大的文件，也常常看到开头就够了）：照样映射，SIGBUS 时把没有了的部分换成 0 并记下来（MapGuarded）。
//   读的一方用 IsMappedViewBroken 确认，当作读取失败（CFileLoad::ReadLine_core）
constexpr size_t kReadIntoMemoryLimit = size_t{ 1 } << 20;
thread_local const ReadWholeFileScope* g_readWhole = nullptr;

//! 把文件的内容读进内存。返回的内存用 munmap 释放。读不全时返回 MAP_FAILED，原因在 errno
void* ReadIntoMemory(int fd, size_t length, off_t offset)
{
	void* p = ::mmap(nullptr, length, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
	if (p == MAP_FAILED) return p;
	constexpr size_t kChunk = size_t{ 1 } << 22;
	size_t done = 0;
	while (done < length) {
		if (done > 0 && g_readWhole && !g_readWhole->Progress(done, length)) {
			::munmap(p, length);
			errno = ECANCELED;
			return MAP_FAILED;
		}
		const ssize_t n = ::pread(fd, static_cast<char*>(p) + done, std::min(kChunk, length - done), offset + static_cast<off_t>(done));
		if (n > 0) { done += static_cast<size_t>(n); continue; }
		if (n < 0 && errno == EINTR) continue;
		const int error = n < 0 ? errno : EIO;	// 0：读的途中文件变短了
		::munmap(p, length);
		errno = error;
		return MAP_FAILED;
	}
	::mprotect(p, length, PROT_READ);
	return p;
}

/*!
	把小文件（kReadIntoMemoryLimit 以内）的内容读进 malloc 的内存。返回的内存用 free 释放。读不全时返回 MAP_FAILED，原因在 errno。
	mmap、munmap 要改整个进程的内存映射，几个线程同时做会互相等：Grep 几万个小文件时，时间大半花在这里
*/
void* ReadIntoHeap(int fd, size_t length, off_t offset)
{
	char* const p = static_cast<char*>(std::malloc(length));
	if (!p) { errno = ENOMEM; return MAP_FAILED; }
	size_t done = 0;
	while (done < length) {
		const ssize_t n = ::pread(fd, p + done, length - done, offset + static_cast<off_t>(done));
		if (n > 0) { done += static_cast<size_t>(n); continue; }
		if (n < 0 && errno == EINTR) continue;
		const int error = n < 0 ? errno : EIO;	// 0：读的途中文件变短了
		std::free(p);
		errno = error;
		return MAP_FAILED;
	}
	return p;
}

//! MapGuarded 映射着的范围。信号处理函数里要读，所以用固定个数的原子变量（不用锁、不分配内存）
struct GuardedView {
	std::atomic<bool> used{ false };
	std::atomic<uintptr_t> begin{ 0 };
	std::atomic<uintptr_t> end{ 0 };
	std::atomic<bool> broken{ false };	//!< 读不了的部分换成了 0
};
std::array<GuardedView, 64> g_guarded;
std::atomic<bool> g_anyBroken{ false };	//!< 有过一次（平时 IsMappedViewBroken 只看这个）
struct sigaction g_oldBusAction {};

//! SIGBUS：在 MapGuarded 的范围里时，从那一页到最后换成 0 的内存，接着读。别处的照原来的处理（闪退报告等）
void OnBusError(int, siginfo_t* info, void*)
{
	const int savedErrno = errno;
	const auto address = reinterpret_cast<uintptr_t>(info->si_addr);
	for (auto& view : g_guarded) {
		const uintptr_t begin = view.begin.load(), end = view.end.load();
		if (address < begin || end <= address) continue;
		const uintptr_t page = address - address % static_cast<uintptr_t>(::getpagesize());
		if (::mmap(reinterpret_cast<void*>(page), end - page, PROT_READ, MAP_PRIVATE | MAP_ANON | MAP_FIXED, -1, 0) == MAP_FAILED) break;
		view.broken = true;
		g_anyBroken = true;
		errno = savedErrno;
		return;
	}
	::sigaction(SIGBUS, &g_oldBusAction, nullptr);	// 返回后同一条指令再出错，由原来的处理接手
}

//! 映射文件，之后文件变短了也不闪退（没有了的部分是 0，IsMappedViewBroken 返回 true）。没有空位时读进内存
void* MapGuarded(int fd, size_t length, off_t offset)
{
	static std::once_flag once;
	std::call_once(once, [] {
		struct sigaction action {};
		action.sa_sigaction = OnBusError;
		action.sa_flags = SA_SIGINFO;
		sigemptyset(&action.sa_mask);
		::sigaction(SIGBUS, &action, &g_oldBusAction);
	});
	for (auto& view : g_guarded) {
		if (view.used.exchange(true)) continue;
		void* p = ::mmap(nullptr, length, PROT_READ, MAP_SHARED, fd, offset);
		if (p == MAP_FAILED) {
			view.used = false;
			return p;
		}
		view.broken = false;
		view.begin = reinterpret_cast<uintptr_t>(p);
		view.end = reinterpret_cast<uintptr_t>(p) + length;
		return p;
	}
	return ReadIntoMemory(fd, length, offset);
}

void ReleaseGuarded(const void* p)
{
	for (auto& view : g_guarded) {
		if (!view.used || view.begin != reinterpret_cast<uintptr_t>(p)) continue;
		view.end = 0;
		view.begin = 0;
		view.used = false;
		return;
	}
}

} // namespace

ReadWholeFileScope::ReadWholeFileScope(std::function<bool(int)> progress)
	: m_progress(std::move(progress)), m_outer(g_readWhole)
{
	g_readWhole = this;
}

ReadWholeFileScope::~ReadWholeFileScope() { g_readWhole = m_outer; }

bool ReadWholeFileScope::Progress(size_t done, size_t total) const
{
	return !m_progress || m_progress(static_cast<int>(static_cast<double>(done) * 100 / static_cast<double>(total)));
}

bool IsMappedViewBroken(LPCVOID lpBaseAddress)
{
	if (!g_anyBroken.load(std::memory_order_relaxed)) return false;
	for (const auto& view : g_guarded) {
		if (view.used && view.begin == reinterpret_cast<uintptr_t>(lpBaseAddress)) return view.broken;
	}
	return false;
}

HANDLE CreateFileW(const WCHAR* lpFileName, DWORD dwDesiredAccess, DWORD dwShareMode, LPSECURITY_ATTRIBUTES lpSecurityAttributes,
	DWORD dwCreationDisposition, DWORD dwFlagsAndAttributes, HANDLE hTemplateFile)
{
	(void)dwShareMode; (void)lpSecurityAttributes; (void)dwFlagsAndAttributes; (void)hTemplateFile;
	if (!lpFileName) { SetLastError(ERROR_INVALID_PARAMETER); return INVALID_HANDLE_VALUE; }
	const bool read = (dwDesiredAccess & (GENERIC_READ | GENERIC_ALL)) != 0;
	const bool write = (dwDesiredAccess & (GENERIC_WRITE | GENERIC_ALL)) != 0;
	int flags = O_CLOEXEC;
	flags |= (read && write) ? O_RDWR : write ? O_WRONLY : O_RDONLY;
	switch (dwCreationDisposition) {
	case CREATE_NEW:        flags |= O_CREAT | O_EXCL; break;
	case CREATE_ALWAYS:     flags |= O_CREAT | O_TRUNC; break;
	case OPEN_EXISTING:     break;
	case OPEN_ALWAYS:       flags |= O_CREAT; break;
	case TRUNCATE_EXISTING: flags |= O_TRUNC; break;
	default: SetLastError(ERROR_INVALID_PARAMETER); return INVALID_HANDLE_VALUE;
	}
	const std::string path = sakura::u16::to_utf8(lpFileName);
	struct stat before {};
	const bool existed = ::stat(path.c_str(), &before) == 0;
	if (existed && S_ISFIFO(before.st_mode)) {
		// 第 7 次全面重测（S88）：命名管道打开时会一直等另一边，所以不打开
		SetLastError(ERROR_ACCESS_DENIED);
		return INVALID_HANDLE_VALUE;
	}
	const int fd = ::open(path.c_str(), flags, 0666);
	if (fd < 0) { SetLastError(ErrnoToWin32(errno)); return INVALID_HANDLE_VALUE; }
	struct stat st {};
	if (::fstat(fd, &st) == 0 && S_ISDIR(st.st_mode)) {
		// Windows 不加 FILE_FLAG_BACKUP_SEMANTICS 也打不开文件夹
		::close(fd);
		SetLastError(ERROR_ACCESS_DENIED);
		return INVALID_HANDLE_VALUE;
	}
	// 与 Windows 相同：用 CREATE_ALWAYS / OPEN_ALWAYS 打开已有文件时，最近错误码是 ERROR_ALREADY_EXISTS
	SetLastError((existed && (dwCreationDisposition == CREATE_ALWAYS || dwCreationDisposition == OPEN_ALWAYS)) ? ERROR_ALREADY_EXISTS : NO_ERROR);
	return new PlatformHandle{ PlatformHandle::Kind::File, fd, write, 0 };
}

BOOL CloseHandle(HANDLE hObject)
{
	if (!hObject || hObject == INVALID_HANDLE_VALUE) { SetLastError(ERROR_INVALID_HANDLE); return FALSE; }
	auto* p = static_cast<PlatformHandle*>(hObject);
	if (p->fd >= 0) ::close(p->fd);
	delete p;
	return TRUE;
}

DWORD GetFileSize(HANDLE hFile, LPDWORD lpFileSizeHigh)
{
	auto* p = ToHandle(hFile, PlatformHandle::Kind::File);
	struct stat st {};
	if (!p || ::fstat(p->fd, &st) != 0) {
		SetLastError(p ? ErrnoToWin32(errno) : ERROR_INVALID_HANDLE);
		return INVALID_FILE_SIZE;
	}
	const auto size = static_cast<ULONGLONG>(st.st_size);
	if (lpFileSizeHigh) *lpFileSizeHigh = static_cast<DWORD>(size >> 32);
	// 与 Windows 相同：低 32 位是 0xFFFFFFFF 时，调用方用 GetLastError 区分成功和失败
	SetLastError(NO_ERROR);
	return static_cast<DWORD>(size & 0xFFFFFFFFu);
}

BOOL GetFileTime(HANDLE hFile, LPFILETIME lpCreationTime, LPFILETIME lpLastAccessTime, LPFILETIME lpLastWriteTime)
{
	auto* p = ToHandle(hFile, PlatformHandle::Kind::File);
	struct stat st {};
	if (!p || ::fstat(p->fd, &st) != 0) {
		SetLastError(p ? ErrnoToWin32(errno) : ERROR_INVALID_HANDLE);
		return FALSE;
	}
#if defined(__APPLE__)
	if (lpCreationTime)   *lpCreationTime = ToFileTime(st.st_birthtimespec);
	if (lpLastAccessTime) *lpLastAccessTime = ToFileTime(st.st_atimespec);
	if (lpLastWriteTime)  *lpLastWriteTime = ToFileTime(st.st_mtimespec);
#else
	// Linux（只用于开发时检查）没有创建时间，用状态改变时间代替
	if (lpCreationTime)   *lpCreationTime = ToFileTime(st.st_ctim);
	if (lpLastAccessTime) *lpLastAccessTime = ToFileTime(st.st_atim);
	if (lpLastWriteTime)  *lpLastWriteTime = ToFileTime(st.st_mtim);
#endif
	return TRUE;
}

HANDLE CreateFileMappingW(HANDLE hFile, LPSECURITY_ATTRIBUTES lpFileMappingAttributes, DWORD flProtect,
	DWORD dwMaximumSizeHigh, DWORD dwMaximumSizeLow, const WCHAR* lpName)
{
	(void)lpFileMappingAttributes;
	auto* file = ToHandle(hFile, PlatformHandle::Kind::File);
	if (!file || lpName) {
		SetLastError(ERROR_INVALID_HANDLE);
		return nullptr;
	}
	const bool writable = flProtect == PAGE_READWRITE;
	if (!writable && flProtect != PAGE_READONLY) { SetLastError(ERROR_INVALID_PARAMETER); return nullptr; }
	if (writable && !file->writable) { SetLastError(ERROR_ACCESS_DENIED); return nullptr; }
	struct stat st {};
	if (::fstat(file->fd, &st) != 0) { SetLastError(ErrnoToWin32(errno)); return nullptr; }
	ULONGLONG size = (static_cast<ULONGLONG>(dwMaximumSizeHigh) << 32) | dwMaximumSizeLow;
	if (size == 0) size = static_cast<ULONGLONG>(st.st_size);
	if (size == 0) { SetLastError(ERROR_FILE_INVALID); return nullptr; }	// Windows 也不能映射空文件
	if (size > static_cast<ULONGLONG>(st.st_size)) {
		if (!writable) { SetLastError(ERROR_NOT_ENOUGH_MEMORY); return nullptr; }
		if (::ftruncate(file->fd, static_cast<off_t>(size)) != 0) { SetLastError(ErrnoToWin32(errno)); return nullptr; }
	}
	const int fd = ::dup(file->fd);
	if (fd < 0) { SetLastError(ErrnoToWin32(errno)); return nullptr; }
	SetLastError(NO_ERROR);
	return new PlatformHandle{ PlatformHandle::Kind::Mapping, fd, writable, size };
}

LPVOID MapViewOfFile(HANDLE hFileMappingObject, DWORD dwDesiredAccess, DWORD dwFileOffsetHigh, DWORD dwFileOffsetLow, SIZE_T dwNumberOfBytesToMap)
{
	auto* m = ToHandle(hFileMappingObject, PlatformHandle::Kind::Mapping);
	if (!m) { SetLastError(ERROR_INVALID_HANDLE); return nullptr; }
	const bool write = (dwDesiredAccess & FILE_MAP_WRITE) != 0;
	if (write && !m->writable) { SetLastError(ERROR_ACCESS_DENIED); return nullptr; }
	const ULONGLONG offset = (static_cast<ULONGLONG>(dwFileOffsetHigh) << 32) | dwFileOffsetLow;
	if (offset > m->size) { SetLastError(ERROR_ACCESS_DENIED); return nullptr; }
	size_t length = dwNumberOfBytesToMap ? dwNumberOfBytesToMap : static_cast<size_t>(m->size - offset);
	if (length == 0 || offset + length > m->size) { SetLastError(ERROR_ACCESS_DENIED); return nullptr; }
	const bool heap = !write && length <= kReadIntoMemoryLimit;
	void* p = write
		? ::mmap(nullptr, length, PROT_READ | PROT_WRITE, MAP_SHARED, m->fd, static_cast<off_t>(offset))
		: heap ? ReadIntoHeap(m->fd, length, static_cast<off_t>(offset))
		: g_readWhole ? ReadIntoMemory(m->fd, length, static_cast<off_t>(offset))
		: MapGuarded(m->fd, length, static_cast<off_t>(offset));
	if (p == MAP_FAILED) { SetLastError(ErrnoToWin32(errno)); return nullptr; }
	std::lock_guard lock(g_viewMutex);
	Views()[p] = heap ? 0 : length;	// 0：free で放す
	return p;
}

BOOL UnmapViewOfFile(LPCVOID lpBaseAddress)
{
	size_t length = 0;
	{
		std::lock_guard lock(g_viewMutex);
		auto it = Views().find(lpBaseAddress);
		if (it == Views().end()) { SetLastError(ERROR_INVALID_ADDRESS); return FALSE; }
		length = it->second;
		Views().erase(it);
	}
	if (length == 0) {
		std::free(const_cast<void*>(lpBaseAddress));
		return TRUE;
	}
	ReleaseGuarded(lpBaseAddress);
	return ::munmap(const_cast<void*>(lpBaseAddress), length) == 0 ? TRUE : FALSE;
}

// ---------------------------------------------------------------------------
// 文件的查找（第 43 步：Grep、ファイルツリー 的文件枚举）
// ---------------------------------------------------------------------------
namespace {

/*!
	查找的结果（FindFirstFileW 返回的句柄指向它）。一开始读完文件夹里的名字，按 NTFS 的顺序排好；
	属性、大小（stat）到返回那一个的时候才看（1.0.2：几万个文件的文件夹、很慢的磁盘，Grep 在找的途中也能取消。以前一开始就全部看完）
*/
struct FindHandle {
	struct Item {
		std::u16string name;
		std::string utf8;		//!< readdir 返回的名字
		bool isFolder = false;	//!< readdir 说是文件夹（链接不算）
	};
	std::string folder;			//!< 文件夹的路径（UTF-8）
	bool enumerating = false;	//!< 模式里有 '*'、'?'
	std::vector<Item> items;
	size_t next = 0;
	std::vector<std::pair<dev_t, ino_t>> chain;	//!< 有指向文件夹的链接时才算（FolderChain）

	bool Next(WIN32_FIND_DATAW& data);
};

//! NTFS 的目录的顺序：大写以后按 UTF-16 的值比较
bool NtfsLess(const WCHAR* a, const WCHAR* b) noexcept
{
	for (;; ++a, ++b) {
		const WCHAR ua = FileNameUpper(*a);
		const WCHAR ub = FileNameUpper(*b);
		if (ua != ub) return ua < ub;
		if (*a == 0) return false;
	}
}

//! FindFirstFile 的模式（'*'、'?'，不区分大小写）。与 Windows 相同，"*.*" 是全部，"xxx.*" 也匹配没有扩展名的 "xxx"
//! （PathMatchSpec 不匹配，所以 Grep 找不到。第 8 次全面测试 C28）
bool FindPatternMatch(std::u16string_view name, std::u16string_view spec) noexcept
{
	if (FileNameMatch(name, spec)) return true;
	return spec.size() >= 2 && spec.substr(spec.size() - 2) == u".*"
		&& name.find(u'.') == std::u16string_view::npos && FileNameMatch(name, spec.substr(0, spec.size() - 2));
}

//! stat 的结果 → WIN32_FIND_DATAW
WIN32_FIND_DATAW MakeFindData(const std::u16string& name, const struct stat& st)
{
	WIN32_FIND_DATAW fd {};
	DWORD attr = 0;
	if (S_ISDIR(st.st_mode)) attr |= FILE_ATTRIBUTE_DIRECTORY;
	if ((st.st_mode & (S_IWUSR | S_IWGRP | S_IWOTH)) == 0) attr |= FILE_ATTRIBUTE_READONLY;
	bool hidden = name.size() > 1 && name[0] == u'.' && name != u"..";
#if defined(__APPLE__)
	hidden = hidden || (st.st_flags & UF_HIDDEN) != 0;
	fd.ftCreationTime = ToFileTime(st.st_birthtimespec);
	fd.ftLastAccessTime = ToFileTime(st.st_atimespec);
	fd.ftLastWriteTime = ToFileTime(st.st_mtimespec);
#else
	fd.ftCreationTime = ToFileTime(st.st_ctim);
	fd.ftLastAccessTime = ToFileTime(st.st_atim);
	fd.ftLastWriteTime = ToFileTime(st.st_mtim);
#endif
	if (hidden) attr |= FILE_ATTRIBUTE_HIDDEN;
	if (!S_ISDIR(st.st_mode)) attr |= FILE_ATTRIBUTE_ARCHIVE;	// Windows 的普通文件一般有存档属性
	fd.dwFileAttributes = attr;
	if (!S_ISDIR(st.st_mode)) {
		const auto size = static_cast<ULONGLONG>(st.st_size);
		fd.nFileSizeHigh = static_cast<DWORD>(size >> 32);
		fd.nFileSizeLow = static_cast<DWORD>(size & 0xFFFFFFFFu);
	}
	const size_t n = std::min(name.size(), size_t(MAX_PATH - 1));
	std::copy_n(name.data(), n, fd.cFileName);
	fd.cFileName[n] = 0;
	return fd;
}

//! 文件夹自己和它上面的每一层（按写出来的路径，不展开链接。经过链接进来时，链接到的文件夹也在里面）
std::vector<std::pair<dev_t, ino_t>> FolderChain(const std::string& folder)
{
	std::vector<std::pair<dev_t, ino_t>> chain;
	for (size_t end = folder.size(); end != std::string::npos; end = end == 0 ? std::string::npos : folder.find_last_of('/', end - 1)) {
		struct stat st {};
		const std::string path = end == 0 ? std::string("/") : folder.substr(0, end);
		if (::stat(path.c_str(), &st) == 0) chain.emplace_back(st.st_dev, st.st_ino);
	}
	return chain;
}

//! 下一个（没有时返回 false）
bool FindHandle::Next(WIN32_FIND_DATAW& data)
{
	while (next < items.size()) {
		const Item& item = items[next++];
		std::string path = folder;
		if (path.back() != '/') path += '/';
		path += item.utf8;
		struct stat st {};
		if (::stat(path.c_str(), &st) != 0 && ::lstat(path.c_str(), &st) != 0) continue;	// 链接到的东西不在时用链接本身
		if (enumerating) {
			if (S_ISFIFO(st.st_mode) || S_ISSOCK(st.st_mode) || S_ISCHR(st.st_mode) || S_ISBLK(st.st_mode)) continue;
			struct stat link {};
			if (S_ISDIR(st.st_mode) && !item.isFolder && ::lstat(path.c_str(), &link) == 0 && S_ISLNK(link.st_mode)) {
				if (chain.empty()) chain = FolderChain(folder);
				if (std::find(chain.begin(), chain.end(), std::pair(st.st_dev, st.st_ino)) != chain.end()) continue;
			}
		}
		data = MakeFindData(item.name, st);
		return true;
	}
	return false;
}

} // namespace

HANDLE FindFirstFileW(const WCHAR* lpFileName, LPWIN32_FIND_DATAW lpFindFileData)
{
	if (!lpFileName || !lpFindFileData) { SetLastError(ERROR_INVALID_PARAMETER); return INVALID_HANDLE_VALUE; }
	const std::u16string_view full(lpFileName);
	const auto slash = full.find_last_of(u'/');
	const std::u16string_view spec = slash == std::u16string_view::npos ? full : full.substr(slash + 1);
	std::u16string folder = slash == std::u16string_view::npos ? std::u16string(u".")
		: slash == 0 ? std::u16string(u"/") : std::u16string(full.substr(0, slash));
	if (spec.empty()) { SetLastError(ERROR_FILE_NOT_FOUND); return INVALID_HANDLE_VALUE; }
	const std::string folderUtf8 = sakura::u16::to_utf8(folder.c_str());
	DIR* dir = ::opendir(folderUtf8.c_str());
	if (!dir) { SetLastError(errno == ENOENT || errno == ENOTDIR ? ERROR_PATH_NOT_FOUND : ErrnoToWin32(errno)); return INVALID_HANDLE_VALUE; }
	auto handle = std::make_unique<FindHandle>();
	std::vector<FindHandle::Item> dots;
	const std::u16string composedSpec = ComposeFileName(spec);
	handle->folder = folderUtf8;
	handle->enumerating = spec.find_first_of(u"*?") != std::u16string_view::npos;
	while (const dirent* e = ::readdir(dir)) {
		std::u16string name = sakura::u16::from_utf8(e->d_name);
		if (!FindPatternMatch(ComposeFileName(name), composedSpec)) continue;
		auto& list = (name == u"." || name == u"..") ? dots : handle->items;
		list.push_back({ std::move(name), e->d_name, e->d_type == DT_DIR });
	}
	::closedir(dir);
	std::sort(handle->items.begin(), handle->items.end(), [](const FindHandle::Item& a, const FindHandle::Item& b) {
		if (NtfsLess(a.name.c_str(), b.name.c_str())) return true;
		if (NtfsLess(b.name.c_str(), a.name.c_str())) return false;
		return a.name < b.name;	// 区分大小写的文件系统上大写相同的名字
	});
	std::sort(dots.begin(), dots.end(), [](const FindHandle::Item& a, const FindHandle::Item& b) { return a.name.size() < b.name.size(); });
	handle->items.insert(handle->items.begin(), std::make_move_iterator(dots.begin()), std::make_move_iterator(dots.end()));
	if (!handle->Next(*lpFindFileData)) { SetLastError(ERROR_FILE_NOT_FOUND); return INVALID_HANDLE_VALUE; }
	SetLastError(NO_ERROR);
	return handle.release();
}

BOOL FindNextFileW(HANDLE hFindFile, LPWIN32_FIND_DATAW lpFindFileData)
{
	if (!hFindFile || hFindFile == INVALID_HANDLE_VALUE || !lpFindFileData) { SetLastError(ERROR_INVALID_HANDLE); return FALSE; }
	if (!static_cast<FindHandle*>(hFindFile)->Next(*lpFindFileData)) { SetLastError(ERROR_NO_MORE_FILES); return FALSE; }
	return TRUE;
}

BOOL FindClose(HANDLE hFindFile)
{
	if (!hFindFile || hFindFile == INVALID_HANDLE_VALUE) { SetLastError(ERROR_INVALID_HANDLE); return FALSE; }
	delete static_cast<FindHandle*>(hFindFile);
	return TRUE;
}

// ---------------------------------------------------------------------------
// 删除文件、改名（第 43 步：Grep置換）
// ---------------------------------------------------------------------------
BOOL DeleteFileW(const WCHAR* lpFileName)
{
	if (!lpFileName) { SetLastError(ERROR_INVALID_PARAMETER); return FALSE; }
	const std::string path = sakura::u16::to_utf8(lpFileName);
	struct stat st {};
	if (::lstat(path.c_str(), &st) != 0) { SetLastError(ErrnoToWin32(errno)); return FALSE; }
	if (S_ISDIR(st.st_mode)) { SetLastError(ERROR_ACCESS_DENIED); return FALSE; }
	// Windows 不能删除只读文件
	if (!S_ISLNK(st.st_mode) && (st.st_mode & (S_IWUSR | S_IWGRP | S_IWOTH)) == 0) { SetLastError(ERROR_ACCESS_DENIED); return FALSE; }
	if (::unlink(path.c_str()) != 0) { SetLastError(ErrnoToWin32(errno)); return FALSE; }
	return TRUE;
}

BOOL MoveFileW(const WCHAR* lpExistingFileName, const WCHAR* lpNewFileName)
{
	if (!lpExistingFileName || !lpNewFileName) { SetLastError(ERROR_INVALID_PARAMETER); return FALSE; }
	const std::string from = sakura::u16::to_utf8(lpExistingFileName);
	const std::string to = sakura::u16::to_utf8(lpNewFileName);
	struct stat st {};
	if (::lstat(to.c_str(), &st) == 0) { SetLastError(ERROR_ALREADY_EXISTS); return FALSE; }
	if (::rename(from.c_str(), to.c_str()) != 0) { SetLastError(ErrnoToWin32(errno)); return FALSE; }
	return TRUE;
}
