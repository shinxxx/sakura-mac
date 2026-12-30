// faultfs：ファイルを扱うシステムコールを数えて、k 番目（またはそこから後ろ全部）を失敗させる（faultfs.swift と一緒に host.sh build faultfs で作る）。
// 数えるのは、パスか fd のパスに fault_root() で決めた文字が入っているものだけ
#include <copyfile.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/attr.h>
#include <sys/clonefile.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <sys/uio.h>
#include <sys/xattr.h>
#include <unistd.h>
#define EXPORT __attribute__((visibility("default")))
#define INTERPOSE(mine, theirs) __attribute__((used)) static struct { const void* a; const void* b; } interpose_##mine \
	__attribute__((section("__DATA,__interpose"))) = { (const void*)(unsigned long)&mine, (const void*)(unsigned long)&theirs };

static char root[256];
static _Atomic int on, count, failAt, failErr, sticky, failed;	// sticky：1 そこから後ろ全部・2 そこから後ろの「書く」もの全部
static _Atomic int shortAt, ioCount;	// 読み書きを半分だけにする（成功として返す）
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static char names[20000][40];

EXPORT void fault_root(const char* text) { strlcpy(root, text, sizeof root); }
/// k 番目（1 から）を error で失敗させる。k が 0 なら数えるだけ
EXPORT void fault_arm(int k, int error, int keep) { count = 0; ioCount = 0; failed = 0; failAt = k; failErr = error; sticky = keep; shortAt = 0; on = 1; }
/// k 番目の read・write を半分だけにする
EXPORT void fault_short(int k) { count = 0; ioCount = 0; failed = 0; failAt = 0; failErr = 0; sticky = 0; shortAt = k; on = 1; }
EXPORT int fault_disarm(void) { on = 0; return count; }
EXPORT int fault_io(void) { return ioCount; }
EXPORT int fault_failed(void) { return failed; }
EXPORT const char* fault_name(int k) { return k >= 1 && k <= 20000 ? names[k - 1] : ""; }

static int mine(const char* p) { return on && p && root[0] && strstr(p, root) != NULL; }
/// 失敗させるなら 1（errno も入れる）。writes：書き込み・変更のもの
static int hit(const char* name, const char* path, int writes)
{
	if (!mine(path)) return 0;
	const int saved = errno, k = ++count; const char* leaf = strrchr(path, '/');
	pthread_mutex_lock(&lock); if (k <= 20000) snprintf(names[k - 1], sizeof names[0], "%s %s", name, leaf ? leaf + 1 : path); pthread_mutex_unlock(&lock);
	if (failAt && (k == failAt || (k > failAt && (sticky == 1 || (sticky == 2 && writes))))) { failed++; errno = failErr; return 1; }
	errno = saved; return 0;
}
static int hitFd(const char* name, int fd, int writes) { if (!on) return 0; char path[1024]; const int saved = errno; if (fcntl(fd, F_GETPATH, path) != 0) { errno = saved; return 0; } errno = saved; return hit(name, path, writes); }
static size_t part(int fd, size_t n) { if (!on || !shortAt || n < 2) return n; char path[1024]; if (fcntl(fd, F_GETPATH, path) != 0 || !mine(path)) return n; if (++ioCount != shortAt) return n; failed++; return n / 2; }

extern int open_nc(const char*, int, ...) __asm("_open$NOCANCEL"); extern int openat_nc(int, const char*, int, ...) __asm("_openat$NOCANCEL");
extern ssize_t read_nc(int, void*, size_t) __asm("_read$NOCANCEL"); extern ssize_t write_nc(int, const void*, size_t) __asm("_write$NOCANCEL");
extern ssize_t pread_nc(int, void*, size_t, off_t) __asm("_pread$NOCANCEL"); extern ssize_t pwrite_nc(int, const void*, size_t, off_t) __asm("_pwrite$NOCANCEL");
extern int close_nc(int) __asm("_close$NOCANCEL"); extern int fsync_nc(int) __asm("_fsync$NOCANCEL"); extern int fcntl_nc(int, int, ...) __asm("_fcntl$NOCANCEL");
#define W(f) (((f) & (O_WRONLY | O_RDWR | O_CREAT | O_TRUNC)) != 0)
#define OPEN(fn, real) static int fn(const char* p, int f, ...) { va_list a; va_start(a, f); const int m = va_arg(a, int); va_end(a); if (hit(W(f) ? "open-w" : "open-r", p, W(f))) return -1; return real(p, f, m); }
OPEN(f_open, open) OPEN(f_open_nc, open_nc)
static int f_openat(int d, const char* p, int f, ...) { va_list a; va_start(a, f); const int m = va_arg(a, int); va_end(a); if (hit(W(f) ? "openat-w" : "openat-r", p, W(f))) return -1; return openat(d, p, f, m); }
static int f_open_dp(const char* p, int f, int c, int dp, ...) { va_list a; va_start(a, dp); const int m = va_arg(a, int); va_end(a); if (hit(W(f) ? "open-w" : "open-r", p, W(f))) return -1; return open_dprotected_np(p, f, c, dp, m); }
static ssize_t f_read(int d, void* b, size_t n) { if (hitFd("read", d, 0)) return -1; return read(d, b, part(d, n)); }
static ssize_t f_read_nc(int d, void* b, size_t n) { if (hitFd("read", d, 0)) return -1; return read_nc(d, b, part(d, n)); }
static ssize_t f_pread(int d, void* b, size_t n, off_t o) { if (hitFd("pread", d, 0)) return -1; return pread(d, b, part(d, n), o); }
static ssize_t f_pread_nc(int d, void* b, size_t n, off_t o) { if (hitFd("pread", d, 0)) return -1; return pread_nc(d, b, part(d, n), o); }
static ssize_t f_write(int d, const void* b, size_t n) { if (hitFd("write", d, 1)) return -1; return write(d, b, part(d, n)); }
static ssize_t f_write_nc(int d, const void* b, size_t n) { if (hitFd("write", d, 1)) return -1; return write_nc(d, b, part(d, n)); }
static ssize_t f_pwrite(int d, const void* b, size_t n, off_t o) { if (hitFd("pwrite", d, 1)) return -1; return pwrite(d, b, part(d, n), o); }
static ssize_t f_pwrite_nc(int d, const void* b, size_t n, off_t o) { if (hitFd("pwrite", d, 1)) return -1; return pwrite_nc(d, b, part(d, n), o); }
static ssize_t f_writev(int d, const struct iovec* v, int n) { if (hitFd("writev", d, 1)) return -1; return writev(d, v, n); }
/// close は、閉じてから失敗を返す（ネットワークのディスクで、書いた分が送れなかったとき）
static int f_close(int d) { const int h = hitFd("close", d, 1), e = errno, r = close(d); if (h) { errno = e; return -1; } return r; }
static int f_close_nc(int d) { const int h = hitFd("close", d, 1), e = errno, r = close_nc(d); if (h) { errno = e; return -1; } return r; }
static int f_fsync(int d) { if (hitFd("fsync", d, 1)) return -1; return fsync(d); }
static int f_fsync_nc(int d) { if (hitFd("fsync", d, 1)) return -1; return fsync_nc(d); }
static int f_ftruncate(int d, off_t n) { if (hitFd("ftruncate", d, 1)) return -1; return ftruncate(d, n); }
static int f_truncate(const char* p, off_t n) { if (hit("truncate", p, 1)) return -1; return truncate(p, n); }
static int f_rename(const char* a, const char* b) { if (hit("rename", b, 1)) return -1; return rename(a, b); }
static int f_renamex(const char* a, const char* b, unsigned int f) { if (hit("renamex", b, 1)) return -1; return renamex_np(a, b, f); }
static int f_renameatx(int c, const char* a, int d, const char* b, unsigned int f) { if (hit("renameatx", b, 1)) return -1; return renameatx_np(c, a, d, b, f); }
static int f_unlink(const char* p) { if (hit("unlink", p, 1)) return -1; return unlink(p); }
static int f_mkdir(const char* p, mode_t m) { if (hit("mkdir", p, 1)) return -1; return mkdir(p, m); }
static int f_rmdir(const char* p) { if (hit("rmdir", p, 1)) return -1; return rmdir(p); }
static int f_link(const char* a, const char* b) { if (hit("link", b, 1)) return -1; return link(a, b); }
static int f_clonefile(const char* a, const char* b, uint32_t f) { if (hit("clonefile", b, 1)) return -1; return clonefile(a, b, f); }
static int f_fclonefileat(int s, int d, const char* b, uint32_t f) { if (hit("fclonefileat", b, 1)) return -1; return fclonefileat(s, d, b, f); }
static int f_copyfile(const char* a, const char* b, copyfile_state_t s, copyfile_flags_t f) { if (hit("copyfile", b, 1)) return -1; return copyfile(a, b, s, f); }
static int f_fcopyfile(int a, int b, copyfile_state_t s, copyfile_flags_t f) { if (hitFd("fcopyfile", b, 1)) return -1; return fcopyfile(a, b, s, f); }
static int f_setxattr(const char* p, const char* n, const void* v, size_t s, u_int32_t q, int o) { if (hit("setxattr", p, 1)) return -1; return setxattr(p, n, v, s, q, o); }
static int f_fsetxattr(int d, const char* n, const void* v, size_t s, u_int32_t q, int o) { if (hitFd("fsetxattr", d, 1)) return -1; return fsetxattr(d, n, v, s, q, o); }
static int f_removexattr(const char* p, const char* n, int o) { if (hit("removexattr", p, 1)) return -1; return removexattr(p, n, o); }
static ssize_t f_getxattr(const char* p, const char* n, void* v, size_t s, u_int32_t q, int o) { if (hit("getxattr", p, 0)) return -1; return getxattr(p, n, v, s, q, o); }
static ssize_t f_fgetxattr(int d, const char* n, void* v, size_t s, u_int32_t q, int o) { if (hitFd("fgetxattr", d, 0)) return -1; return fgetxattr(d, n, v, s, q, o); }
static int f_stat(const char* p, struct stat* s) { if (hit("stat", p, 0)) return -1; return stat(p, s); }
static int f_lstat(const char* p, struct stat* s) { if (hit("lstat", p, 0)) return -1; return lstat(p, s); }
static int f_fstat(int d, struct stat* s) { if (hitFd("fstat", d, 0)) return -1; return fstat(d, s); }
static int f_fstatat(int d, const char* p, struct stat* s, int f) { if (hit("fstatat", p, 0)) return -1; return fstatat(d, p, s, f); }
static int f_access(const char* p, int m) { if (hit("access", p, 0)) return -1; return access(p, m); }
static int f_chmod(const char* p, mode_t m) { if (hit("chmod", p, 1)) return -1; return chmod(p, m); }
static int f_fchmod(int d, mode_t m) { if (hitFd("fchmod", d, 1)) return -1; return fchmod(d, m); }
static int f_futimens(int d, const struct timespec t[2]) { if (hitFd("futimens", d, 1)) return -1; return futimens(d, t); }
static int f_flock(int d, int o) { if (hitFd("flock", d, 0)) return -1; return flock(d, o); }
static int f_getattrlist(const char* p, void* l, void* b, size_t n, unsigned int o) { if (hit("getattrlist", p, 0)) return -1; return getattrlist(p, l, b, n, o); }
static int f_setattrlist(const char* p, void* l, void* b, size_t n, unsigned int o) { if (hit("setattrlist", p, 1)) return -1; return setattrlist(p, l, b, n, o); }
INTERPOSE(f_open, open) INTERPOSE(f_open_nc, open_nc) INTERPOSE(f_openat, openat) INTERPOSE(f_open_dp, open_dprotected_np) INTERPOSE(f_read, read) INTERPOSE(f_read_nc, read_nc) INTERPOSE(f_pread, pread) INTERPOSE(f_pread_nc, pread_nc)
INTERPOSE(f_write, write) INTERPOSE(f_write_nc, write_nc) INTERPOSE(f_pwrite, pwrite) INTERPOSE(f_pwrite_nc, pwrite_nc) INTERPOSE(f_writev, writev) INTERPOSE(f_close, close) INTERPOSE(f_close_nc, close_nc)
INTERPOSE(f_fsync, fsync) INTERPOSE(f_fsync_nc, fsync_nc) INTERPOSE(f_ftruncate, ftruncate) INTERPOSE(f_truncate, truncate) INTERPOSE(f_rename, rename) INTERPOSE(f_renamex, renamex_np) INTERPOSE(f_renameatx, renameatx_np)
INTERPOSE(f_unlink, unlink) INTERPOSE(f_mkdir, mkdir) INTERPOSE(f_rmdir, rmdir) INTERPOSE(f_link, link) INTERPOSE(f_clonefile, clonefile) INTERPOSE(f_fclonefileat, fclonefileat) INTERPOSE(f_copyfile, copyfile) INTERPOSE(f_fcopyfile, fcopyfile)
INTERPOSE(f_setxattr, setxattr) INTERPOSE(f_fsetxattr, fsetxattr) INTERPOSE(f_removexattr, removexattr) INTERPOSE(f_getxattr, getxattr) INTERPOSE(f_fgetxattr, fgetxattr) INTERPOSE(f_stat, stat) INTERPOSE(f_lstat, lstat) INTERPOSE(f_fstat, fstat)
INTERPOSE(f_fstatat, fstatat) INTERPOSE(f_access, access) INTERPOSE(f_chmod, chmod) INTERPOSE(f_fchmod, fchmod) INTERPOSE(f_futimens, futimens) INTERPOSE(f_flock, flock) INTERPOSE(f_getattrlist, getattrlist) INTERPOSE(f_setattrlist, setattrlist)
