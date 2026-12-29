// 全部の文字コード・コードページ：真ん中の行が壊れているファイルを開いても、その後ろの行が黙って消えないか（読み込みが途中で終わらないか）。
// 使い方：cptail <作業フォルダー> <種> <秒>
#include "sakura_core/SakuraCore.h"
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <map>
#include <random>
#include <set>
#include <sstream>
#include <string>
#include <unistd.h>
using namespace sakura::core; namespace fs = std::filesystem;
int main(int, char** a)
{
	const fs::path dir = fs::absolute(a[1]); fs::create_directories(dir / "home"); ::setenv("HOME", (dir / "home").c_str(), 1); if (!Startup()) return 1;
	const auto T = [](const fs::path& p) { const auto s = p.string(); return Text(s.begin(), s.end()); };
	const auto read = [](const fs::path& p) { std::ostringstream x; x << std::ifstream(p, std::ios::binary).rdbuf(); return x.str(); };
	std::set<int> codes; for (const auto& c : CodePageChoices()) codes.insert(c.code); for (const auto& c : EncodingChoices()) if (c.code < 90) codes.insert(c.code);
	std::mt19937 g(unsigned(std::atoi(a[2]))); const int sec = std::atoi(a[3]); const auto t0 = std::chrono::steady_clock::now();
	struct Plain { std::string head, mid, eol, tail; }; std::map<int, Plain> plain; std::string skip;
	for (int code : codes) {	// 文字ごとのバイトの並びを、この App の保存で作る
		const auto bytes = [&](const Text& t) { auto d = Document::Create(); d->AppendWithoutUndo(t); SaveOptions o; o.encoding = code; o.bom = false; fs::remove(dir / "p.txt"); return d->SaveAs(T(dir / "p.txt"), o) == Result::Ok ? read(dir / "p.txt") : std::string(); };
		const auto head = bytes(u"abc\r\n"), two = bytes(u"abc\r\nxyz\r\n"); if (head.empty() || two.size() <= head.size() || two.compare(0, head.size(), head) != 0) { skip += std::to_string(code) + " "; continue; }
		const auto e = bytes(u"\r\n"); plain[code] = { head, bytes(u"12345678"), e, two.substr(head.size()) };
	}
	long n = 0, failed = 0; std::map<int, long> lost, bad; std::map<int, std::string> sample;
	while (std::chrono::steady_clock::now() - t0 < std::chrono::seconds(sec)) for (const auto& [code, p] : plain) {
		std::string mid; const int len = 1 + int(g() % 24), mode = int(g() % 4); for (int i = 0; i < len; ++i) mid += char(mode == 0 ? g() % 256 : mode == 1 ? 0x80 + g() % 128 : mode == 2 ? (g() % 2 ? 0x81 + g() % 126 : 0x20 + g() % 0x5F) : 0x20 + g() % 0x5F);
		const size_t unit = code == 12000 || code == 12001 ? 4 : code == 3 || code == 6 || code == 1200 || code == 1201 ? 2 : 1; while (mid.size() % unit) mid += '\x01';	// 単位の途中で切れていると後ろもずれるので、そろえる
		std::string clean; for (unsigned char c : mid) if (c != 0x0D && c != 0x0A && c != 0x15 && c != 0x25 && c != 0x1B && c != 0x0E && c != 0x0F && c != '+' && c != '~') clean += char(c); while (clean.size() % unit) clean += '\x01'; mid = clean;	// 改行・切り替えの記号（JIS・UTF-7・EBCDIC・HZ）は抜く
		std::ofstream(dir / "in.txt", std::ios::binary | std::ios::trunc) << p.head << mid << p.eol << p.tail;
		auto d = Document::Create(); OpenOptions o; o.encoding = code; o.useHistory = false; const auto r = d->Open(T(dir / "in.txt"), o); ++n; if (r != Result::Ok && r != Result::LostSome) { ++failed; continue; }
		const Text t = d->GetText(); const Text end = u"xyz\r\n"; if (t.size() >= end.size() && t.compare(t.size() - end.size(), end.size(), end) == 0) continue;
		const bool gone = t.find(u"xyz") == Text::npos; ++(gone ? lost : bad)[code]; if (gone && !sample.count(code)) { std::string h; char b[4]; for (unsigned char c : mid) { std::snprintf(b, sizeof b, "%02X", c); h += b; } sample[code] = h + " → 残った文字 " + std::to_string(t.size()); }
	}
	std::printf("%zu 種（調べられない：%s）、%ld 件、開けない %ld\n", plain.size(), skip.c_str(), n, failed);
	for (const auto& [c, k] : lost) std::printf("NG 後ろの行が消える %d × %ld：%s\n", c, k, sample[c].c_str()); for (const auto& [c, k] : bad) std::printf("  最後の行の形が違う %d × %ld（前の行の文字とくっついた）\n", c, k);
	std::fflush(stdout); ::_exit(lost.empty() ? 0 : 3);
}
