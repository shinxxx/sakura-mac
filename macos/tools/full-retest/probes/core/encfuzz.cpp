// 文字コード：いろいろな（壊れた）バイト列を開く → 何も変えずに保存 → 同じバイト列か。Grep・Grep 置換も。使い方：encfuzz <フォルダー> <最初の種> <件数> <秒> [v]
#include "sakura_core/SakuraCore.h"
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <ctime>
#include <fcntl.h>
#include <filesystem>
#include <fstream>
#include <functional>
#include <iconv.h>
#include <map>
#include <random>
#include <sstream>
#include <string>
#include <sys/wait.h>
#include <unistd.h>
using namespace sakura::core; namespace fs = std::filesystem;
static std::mt19937 rng; static int R(int n) { return n <= 0 ? 0 : int(rng() % unsigned(n)); }
static Text T(const std::string& s) { return Text(s.begin(), s.end()); }
static std::string Read(const fs::path& p) { std::ifstream f(p, std::ios::binary); std::stringstream s; s << f.rdbuf(); return s.str(); }
static void Write(const fs::path& p, const std::string& s) { std::ofstream f(p, std::ios::binary); f.write(s.data(), std::streamsize(s.size())); }
static std::string Hex(const std::string& s, size_t from, size_t n) { std::string r; char b[8]; for (size_t i = from; i < s.size() && i < from + n; ++i) { std::snprintf(b, 8, "%02X ", (unsigned char)s[i]); r += b; } return r; }
struct E { Encoding code; const char* name; const char* iconvName; };
static const E encs[] = { { 0, "SJIS", "CP932" }, { 1, "JIS", "ISO-2022-JP" }, { 2, "EUC", "EUC-JP" }, { 3, "UTF-16LE", "UTF-16LE" }, { 4, "UTF-8", "UTF-8" }, { 5, "UTF-7", "UTF-7" }, { 6, "UTF-16BE", "UTF-16BE" }, { 7, "CESU-8", "UTF-8" }, { 8, "Latin1", "ISO-8859-1" }, { 12000, "UTF-32LE", "UTF-32LE" }, { 12001, "UTF-32BE", "UTF-32BE" }, { 936, "GBK", "CP936" }, { 949, "CP949", "CP949" }, { 950, "Big5", "CP950" }, { 1252, "CP1252", "CP1252" }, { 1251, "CP1251", "CP1251" }, { 65000 + 1, "CP65001", "UTF-8" } };
static std::string Conv(const std::string& u8, const char* to)
{
	iconv_t c = ::iconv_open((std::string(to) + "//IGNORE").c_str(), "UTF-8"); if (c == iconv_t(-1)) return u8; std::string o(u8.size() * 6 + 64, 0); char* in = const_cast<char*>(u8.data()); size_t il = u8.size(); char* out = o.data(); size_t ol = o.size(); ::iconv(c, &in, &il, &out, &ol); ::iconv(c, nullptr, nullptr, &out, &ol); ::iconv_close(c); o.resize(o.size() - ol); return o;
}
static std::string Src()
{
	static const char* const w[] = { "needle", "abc", " ", "\t", "\r\n", "\r\n", "\n", "\r", "あいう", "漢字", "ｱｲｳ", "ｶﾞ", "、。", "～−", "①Ⅱ", "é", "ß", "😀", "👨‍👩‍👧", "~\\", "+-", "+AGE-", "0123", "한글", "中文", "Привет", "\u3000", "<b>", "髙﨑", "𠮷", "\u2028", "\xC2\x85", "e\xCC\x81" };
	std::string s; for (int i = R(R(6) == 0 ? 3000 : 60); i > 0; --i) s += w[R(int(sizeof w / sizeof *w))]; return s;
}
static std::string Bytes(const E& e, std::string& what)
{
	const int k = R(10); std::string s;
	if (k < 8) { s = Conv(Src(), e.iconvName); what = "正しい文字"; } else { static const std::string set[] = { "\x1B$B@(JI", "+-/AZaz09", "\xE3\x81\x82\xED\xA0\x80\xBF\xF0\x9F", "\x81\x40\x7F\xFC\x9F\xE0\x5C", "\x8E\x8F\xA1\xFE\xB0", std::string("\0\xD8\0\xDC\xFF\xFE", 6) }; const auto& c = set[R(6)]; for (int i = R(200); i > 0; --i) s += R(4) ? c[size_t(R(int(c.size())))] : char(R(256)); what = "ランダム"; }
	if (k >= 3 && !s.empty()) { const int n = 1 + R(k < 6 ? 3 : 20); for (int i = 0; i < n && !s.empty(); ++i) { const size_t p = size_t(R(int(s.size()))); switch (R(4)) { case 0: s[p] = char(R(256)); break; case 1: s.erase(p, size_t(1 + R(3))); break; case 2: s.insert(p, 1, char(R(256))); break; default: s.resize(p); break; } } what += "＋壊す"; }
	if (R(8) == 0) { static const std::string bom[] = { "\xEF\xBB\xBF", "\xFF\xFE", "\xFE\xFF" }; s = bom[R(3)] + s; what += "＋BOM"; } return s;
}
int main(int argc, char** argv)
{
	const fs::path dir = fs::absolute(argv[1]); fs::create_directories(dir / "home"); ::setenv("HOME", (dir / "home").c_str(), 1); if (!Startup()) return 1;
	const unsigned from = unsigned(std::atoi(argv[2])); const int count = std::atoi(argv[3]), sec = std::atoi(argv[4]); const bool v = argc > 5; const auto t0 = std::time(nullptr); int done = 0; std::map<std::string, int> seen;
	auto NG = [&](unsigned s, const std::string& key, const std::string& more) { if (++seen[key] <= 2 || v) { std::printf("NG seed=%u %s\n   %s\n", s, key.c_str(), more.c_str()); std::fflush(stdout); } };
	const fs::path mark = dir / ("cur" + std::to_string(from));	// 途中で落ちたとき、core.sh loop が続きから始める
	for (int sg : { SIGSEGV, SIGBUS, SIGABRT, SIGTRAP }) ::signal(sg, [](int n) { ::write(1, "落ちた\n", 10); ::signal(n, SIG_DFL); ::raise(n); });
	for (unsigned s = from; s < from + unsigned(count) && std::time(nullptr) - t0 < sec; ++s, ++done) {
		rng.seed(s); Write(mark, std::to_string(s)); const E& e = encs[R(17)]; std::string what; const std::string b = Bytes(e, what); const fs::path in = dir / "in.txt", out = dir / "out.txt"; Write(in, b);
		OpenOptions o; o.useHistory = false; o.encoding = R(5) == 0 ? encoding::AutoDetect : e.code; auto d = Document::Create(); if (e.code >= 12000 && b.size() < 3) continue;	// S183（確認済み）
		const auto opened = d->Open(T(in.string()), o); if (opened != Result::Ok && opened != Result::LostSome) { NG(s, std::string("開けない ") + e.name, what); continue; }
		const Text t = d->GetText(); std::error_code ec; fs::remove(out, ec); if (t.empty()) continue;	// 空の文書を UTF-7 で保存すると落ちる（S182、確認済み）
		const auto saved = d->SaveAs(T(out.string())); if (saved != Result::Ok && saved != Result::LostSome) { NG(s, std::string("保存できない ") + e.name + (o.encoding == 99 ? "（自動）" : ""), what); continue; }
		const std::string b2 = Read(out);
		if (b2 != b) { size_t i = 0; while (i < b.size() && i < b2.size() && b[i] == b2[i]) ++i; const std::string nm = o.encoding == 99 ? "（自動）→ " + std::string([&] { std::string r; for (char16_t c : EncodingName(d->GetFileInfo().encoding)) r += char(c); return r; }()) : e.name;
			NG(s, "保存すると違うバイト " + nm + " " + (what.find("壊す") != std::string::npos || what[0] != "正"[0] ? "壊れたバイト" : what.find("BOM") != std::string::npos ? "正しい文字＋ほかの BOM" : "正しい文字だけ"), std::to_string(b.size()) + " → " + std::to_string(b2.size()) + " バイト、位置 " + std::to_string(i) + "\n   前 " + Hex(b, i > 8 ? i - 8 : 0, 32) + "\n   後 " + Hex(b2, i > 8 ? i - 8 : 0, 32)); }
		{	// ほかの文字コードで保存 → 開き直す
			const E& e2 = encs[R(17)]; SaveOptions so; so.encoding = e2.code; so.bom = R(2); so.eol = Eol(R(4)); const fs::path o2 = dir / "out2.txt"; if (d->SaveAs(T(o2.string()), so) == Result::Ok) { auto d2 = Document::Create(); OpenOptions oo; oo.useHistory = false; oo.encoding = R(2) ? encoding::AutoDetect : e2.code; (void)d2->Open(T(o2.string()), oo); (void)d2->GetText(); }
		}
		if (R(3) == 0) {
			const fs::path g = dir / "g"; fs::remove_all(g, ec); fs::create_directories(g); Write(g / "a.txt", b); GrepOptions q; q.key = u"needle"; q.files = u"*.*"; q.folders = T(g.string()); q.subFolder = true; q.charSet = R(2) ? encoding::AutoDetect : e.code; q.outputLineType = R(3); q.outputStyle = 1 + R(3); q.search.regularExpression = R(2); q.replace = R(2); q.replacement = u"thread"; q.backup = R(2);
			GrepSession gs(q); const auto r = gs.Run(); (void)r; const Text ot = gs.TakeOutput(); const std::string a = Read(g / "a.txt");
			if (!q.replace && a != b) NG(s, "Grep だけなのにファイルが変わった", e.name);
			if (q.replace && (e.code == 4 || e.code == 8 || e.code == 1252) && q.charSet == e.code) {
				std::string want = b; for (size_t p = 0; (p = want.find("needle", p)) != std::string::npos; p += 6) want.replace(p, 6, "thread");
				if (a != want) { size_t i = 0; while (i < a.size() && i < want.size() && a[i] == want[i]) ++i; NG(s, std::string("Grep 置換の結果が違う ") + e.name + " " + what, std::to_string(b.size()) + " → " + std::to_string(a.size()) + "（正しくは " + std::to_string(want.size()) + "）位置 " + std::to_string(i) + "\n   元 " + Hex(b, i > 8 ? i - 8 : 0, 32) + "\n   後 " + Hex(a, i > 8 ? i - 8 : 0, 32)); }
			}
		}
	}
	std::printf("%d 件\n", done); for (auto& [k, n] : seen) std::printf("  %5d × %s\n", n, k.c_str()); std::fflush(stdout); ::_exit(seen.empty() ? 0 : 3);
}
