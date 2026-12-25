// 2 GB を超えるファイルを開いて、行の数・途中の行・最後の行を確かめ、1 文字入れて保存する（位置を 32 ビットで数えている所がないか）
// bigfile <作業フォルダー> <MB> [1 行の長さ（改行こみ。省略時 100000）]。メモリーをファイルの 3〜4 倍使う（12 GB を超えたら自分で止まる）。ほかのテストと同時に動かさない
#include "sakura_core/SakuraCore.h"
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <mach/mach.h>
#include <string>
#include <thread>
#include <unistd.h>
using namespace sakura::core; namespace fs = std::filesystem;
static double GB() { task_vm_info_data_t i; mach_msg_type_number_t n = TASK_VM_INFO_COUNT; task_info(mach_task_self(), TASK_VM_INFO, task_info_t(&i), &n); return double(i.phys_footprint) / 1e9; }
static std::string Line(long long k, size_t len) { char h[32]; std::snprintf(h, sizeof h, "%012lld ", k); std::string s(h); while (s.size() < len - 1) s += "abcdefghij klmnopqrst "; s.resize(len - 1); return s; }
int main(int argc, char** a)
{
	const fs::path dir = fs::absolute(a[1]), f = dir / "big.txt", o = dir / "out.txt"; const long long mb = std::atoll(a[2]); const size_t len = argc > 3 ? size_t(std::atoll(a[3])) : 100000;
	fs::create_directories(dir / "home"); ::setenv("HOME", (dir / "home").c_str(), 1); const long long lines = mb * 1048576 / (long long)len;
	const auto t0 = std::chrono::steady_clock::now(); const auto sec = [&] { return std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count(); };
	std::thread([] { for (;;) { if (GB() > 12) { std::printf("メモリーが 12 GB を超えたので止める\n"); std::fflush(stdout); ::_exit(9); } ::usleep(200000); } }).detach();
	{ std::FILE* w = std::fopen(f.c_str(), "wb"); std::string b; for (long long k = 1; k <= lines; ++k) { b += Line(k, len); b += '\n'; if (b.size() > (16u << 20) || k == lines) { if (std::fwrite(b.data(), 1, b.size(), w) != b.size()) { std::printf("書けない\n"); return 1; } b.clear(); } } std::fclose(w); }
	std::printf("%.1f 秒：ファイル %.2f GB、%lld 行（1 行 %zu 字）\n", sec(), double(fs::file_size(f)) / 1e9, lines, len); std::fflush(stdout);
	if (!Startup()) return 1; auto d = Document::Create(); const Result r = d->Open(Text(f.u16string()));
	std::printf("%.1f 秒：開いた 結果=%d メモリー %.1f GB 行=%d\n", sec(), int(r), GB(), int(d->LineCount())); std::fflush(stdout);
	int ng = 0; const auto same = [&](long long k) { const Text t = d->GetLine(std::int32_t(k - 1)); const std::string w = Line(k, len); const bool ok = t.size() == w.size() && std::equal(t.begin(), t.end(), w.begin(), [](char16_t x, char y) { return x == char16_t((unsigned char)y); }); ng += !ok; std::printf("  %lld 行目 %s\n", k, ok ? "OK" : "NG"); };
	for (long long k : { 1LL, lines / 2, 2147483648LL / (long long)len, 2147483648LL / (long long)len + 1, 2147483648LL / (long long)len + 2, lines }) if (k <= lines) same(k);
	d->Insert(Position{ std::int32_t(lines - 1), 0 }, u"あ"); const Result s = d->SaveAs(Text(o.u16string()));
	const auto want = fs::file_size(f) + 3, got = fs::exists(o) ? fs::file_size(o) : 0; std::printf("%.1f 秒：1 文字入れて保存 結果=%d 大きさ %s（%ju / %ju）\n", sec(), int(s), got == want ? "OK" : "NG", std::uintmax_t(got), std::uintmax_t(want)); ng += got != want;
	fs::remove(f); fs::remove(o); std::printf("NG %d\n", ng); std::fflush(stdout); ::_exit(ng ? 2 : 0);
}
