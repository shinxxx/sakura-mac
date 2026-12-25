// 正規表現の検索：短い文と、いろいろなパターン・オプションの組み合わせ（落ちるものを探す）
#include "sakura_core/SakuraCore.h"
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <random>
#include <string>
#include <vector>
#include <sys/wait.h>
#include <unistd.h>
using namespace sakura::core; namespace fs = std::filesystem;
static std::string S(const Text& t) { std::string s; char b[16]; for (char16_t c : t) { if (c >= 0x20 && c < 0x7F) s += char(c); else { std::snprintf(b, sizeof b, "<%04X>", unsigned(c)); s += b; } } return s; }
int main(int argc, char** argv)
{
	const fs::path dir = argv[1]; fs::create_directories(dir / "home"); ::setenv("HOME", (dir / "home").c_str(), 1);
	if (!Startup()) return 1;
	const std::vector<Text> texts = { u"abc\r\n", u"ﾊ\r\n", u"ﾊabc\r\n", u"abcﾊ\r\n", u"ハ\r\n", u"a", u"", u"\r\n", u"\xDCED\xDCB8\xDC80\r\n", u"\xDC8A\xDC8B\r\n", u"ＡＢＣ１２３\r\n", u"\U0001F600\r\n", u"?ﾊ?\r\n", u"0x1F\n", u"が\r\n", u"\xDC82`\xDC82" u"a\r\n", u"\tabc def ghi\r\n", u"\xD83D\r\n" };
	const std::vector<Text> keys = { u"ﾊ", u"ﾊ+", u"ﾊﾟ", u"ｱｲｳ", u"ア", u"ハ", u"a", u"A", u"abc", u"ABC", u"Ａ", u"ａｂｃ", u"é", u"É", u"ß", u"ẞ", u"ſ", u"K", u"\u212A", u"ﬀ", u"İ", u"ı", u"Σ", u"ς", u"漢", u"\U0001F600", u"\U00010400", u"\xDC8A", u"\xDCED", u"[ﾊ]", u"[^ﾊ]", u"[ア-ン]", u"ﾊ|a", u"(ﾊ)", u"^ﾊ", u"ﾊ$", u".", u"\\w", u"\\W", u"\\b", u"が", u"か\u3099", u"ŉ", u"ǰ", u"ΐ", u"և", u"ẖ", u"ﬗ", u"ﬆ", u"Ⱥ", u"ⱥ" };
	int n = 0, ng = 0;
	for (const auto& k : keys) for (int f = 0; f < 4; ++f) {
		std::fflush(stdout); const pid_t p = ::fork();
		if (p == 0) {
			for (const auto& t : texts) for (int dirn = 0; dirn < 2; ++dirn) { ::write(3, "", 0); auto d = Document::Create(); d->AppendWithoutUndo(t); SearchOptions o; o.regularExpression = true; o.matchCase = f & 1; o.wholeWord = f & 2; SearchView v; if (dirn) { v.caret = d->EndPosition(); d->SearchPrev(k, o, v, false); } else { d->SearchNext(k, o, v, false); d->FindAll(k, o); d->SearchMarks(0, k, o); } }
			::_exit(0);
		}
		int st = 0; ::waitpid(p, &st, 0); ++n;
		if (WIFSIGNALED(st) || WEXITSTATUS(st)) { ++ng; std::printf("落ちる key=%s 大小文字=%d 单词=%d signal=%d\n", S(k).c_str(), f & 1, (f & 2) >> 1, WIFSIGNALED(st) ? WTERMSIG(st) : -WEXITSTATUS(st)); }
	}
	std::printf("%d 组，NG %d\n", n, ng); Shutdown(false); return 0;
}
