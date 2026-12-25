// 画面の色分け（SyntaxColors）と色付き HTML コピー（GetColorHtml）を、同じでたらめな文書で 1 文字ずつ比べる
// 使い方: colordisp <作業フォルダー> <文書の TSV（S 節 キー 値 ／ D タイプ \uXXXX 文字列）>
#include "sakura_core/SakuraCore.h"
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <map>
#include <string>
#include <unistd.h>
#include <vector>
using namespace sakura::core; namespace fs = std::filesystem;
static std::u16string un(const std::string& s) { std::u16string r; for (size_t i = 0; i < s.size(); ++i) if (s[i] == '\\' && s[i + 1] == 'u') { r += char16_t(std::stoi(s.substr(i + 2, 4), nullptr, 16)); i += 5; } else r += char16_t((unsigned char)s[i]); return r; }
static std::string u8(const std::u16string& s) { std::string r; for (size_t i = 0; i < s.size(); ++i) { unsigned c = s[i]; if (c >= 0xD800 && c < 0xDC00 && i + 1 < s.size()) { c = 0x10000 + ((c - 0xD800) << 10) + (s[++i] - 0xDC00); r += char(0xF0 | c >> 18); r += char(0x80 | (c >> 12 & 63)); r += char(0x80 | (c >> 6 & 63)); r += char(0x80 | (c & 63)); } else if (c < 0x80) r += c == '\n' ? '~' : c == '\r' ? '^' : c == '\t' ? '>' : char(c); else if (c < 0x800) { r += char(0xC0 | c >> 6); r += char(0x80 | (c & 63)); } else { r += char(0xE0 | c >> 12); r += char(0x80 | (c >> 6 & 63)); r += char(0x80 | (c & 63)); } } return r; }
struct A { unsigned text = 0, back = 0; bool b = false, u = false; bool operator==(const A& o) const { return text == o.text && back == o.back && b == o.b && u == o.u; } };
int main(int, char** a)
{
	const fs::path dir = fs::absolute(a[1]); fs::create_directories(dir / "home"); ::setenv("HOME", (dir / "home").c_str(), 1); if (!Startup()) return 1;
	std::ifstream in(a[2]); std::string l; long docs = 0, chars = 0, bad = 0; int shown = 0, no = 0; std::map<int, long> badType;
	while (std::getline(in, l)) {
		std::vector<std::string> f; for (size_t p = 0;;) { const auto q = l.find('\t', p); f.push_back(l.substr(p, q == std::string::npos ? q : q - p)); if (q == std::string::npos) break; p = q + 1; }
		if (f[0] == "S") { if (!SetCommonSetting(un(f[1]), un(f[2]), un(f[3]))) std::printf("設定できない %s %s %s\n", f[1].c_str(), f[2].c_str(), f[3].c_str()); continue; }
		const int type = std::atoi(f[1].c_str()); const std::u16string t = un(f[2]); ++no;
		auto d = Document::Create(); d->ChangeTypeTemporarily(type); d->AppendWithoutUndo(Text(t)); if (d->LineCount() == 0) continue;
		const int last = d->LineCount() - 1; const Text lastText = d->GetLine(last, true);
		const auto html = d->GetColorHtml(LayoutPosition{}, d->LogicToLayout(d->EndPosition()), false, false, Text(), SearchOptions{}); ++docs;
		// HTML → 1 文字ごとの色
		std::vector<A> h; std::u16string ht; A now; const auto base = d->GetColor(ColorIndex::Text); const auto rgb = [](std::uint32_t c) { return unsigned(c); }; now.text = 0xFFFFFFFF;
		size_t i = html.find(u'>') + 1; const size_t end = html.rfind(u"</pre>");
		while (i < end) {
			if (html[i] == u'<') { const size_t e = html.find(u'>', i); const std::string tag = u8(std::u16string(html.substr(i, e - i + 1))); i = e + 1;
				if (tag == "<b>") now.b = true; else if (tag == "</b>") now.b = false; else if (tag == "<u>") now.u = true; else if (tag == "</u>") now.u = false; else if (tag == "</span>") now.text = 0xFFFFFFFF; else { now.text = unsigned(std::stoul(tag.substr(tag.find("color:#") + 7, 6), nullptr, 16)); now.back = unsigned(std::stoul(tag.substr(tag.find("background-color:#") + 18, 6), nullptr, 16)); } continue; }
			char16_t c = html[i]; if (c == u'&') { const size_t e = html.find(u';', i); const auto n = html.substr(i, e - i + 1); c = n == u"&amp;" ? u'&' : n == u"&lt;" ? u'<' : u'>'; i = e; }
			h.push_back(now); ht += c; ++i;
		}
		std::u16string all; std::vector<A> g; std::vector<int> col;
		for (int n = 0; n <= last; ++n) {
			const auto line = std::u16string(d->GetLine(n, true)); size_t len = line.size(); std::vector<int> c(len, int(ColorIndex::Text)); for (const auto& r : d->SyntaxColors(n)) for (int k = r.from; k < r.to && size_t(k) < len; ++k) c[size_t(k)] = r.color;
			for (size_t k = 0; k < len; ++k) { const auto s = d->GetColor(ColorIndex(c[k])); g.push_back({ rgb(s.text), rgb(s.back), s.bold, s.underline }); col.push_back(c[k]); } all += line;
		}
		// HTML に最後の改行だけがないのはよい。途中で切れたもの（空のものも）は「文字が違う」に数える
		std::u16string x = ht; const auto onlyLastEol = [&] { return all.size() > x.size() && all.compare(0, x.size(), x) == 0 && all.find_first_not_of(u"\r\n", x.size()) == std::u16string::npos && all.size() - x.size() <= 2; };
		if (onlyLastEol()) {} else if (all != x) { // 改行（LineText に含まれないとき）を抜いて比べる
			std::u16string y; std::vector<A> hy; for (size_t k = 0; k < ht.size(); ++k) if (ht[k] != u'\r' && ht[k] != u'\n') { y += ht[k]; hy.push_back(h[k]); } std::u16string z; std::vector<A> gz; std::vector<int> cz; for (size_t k = 0; k < all.size(); ++k) if (all[k] != u'\r' && all[k] != u'\n') { z += all[k]; gz.push_back(g[k]); cz.push_back(col[k]); }
			if (y != z) { if (shown++ < 5) std::printf("文字が違う 文書 %d\n  H %s\n  D %s\n", no, u8(y).c_str(), u8(z).c_str()); ++bad; continue; } h = hy; g = gz; col = cz; ht = y; }
		const unsigned plain = rgb(base.text), plainBack = rgb(base.back); bool ng = false;
		for (size_t k = 0; k < ht.size() && k < g.size(); ++k) { ++chars; A p = h[k]; if (p.text == 0xFFFFFFFF) { p.text = plain; p.back = plainBack; p.b = base.bold; p.u = base.underline; }
			if (ht[k] == u'\r' || ht[k] == u'\n') continue;
			if (!(p == g[k])) { if (!ng && shown++ < 2000) { size_t s = k; while (s > 0 && ht[s - 1] != u'\n') --s; std::printf("違う 文書 %d タイプ %d 位置 %zu「%s」｜%s｜ HTML=%06x/%06x%s%s 画面=%06x/%06x%s%s（色 %d）\n", no, type, k - s, u8(ht.substr(s, k - s)).c_str(), u8(ht.substr(k, 24)).c_str(), p.text, p.back, p.b ? "b" : "", p.u ? "u" : "", g[k].text, g[k].back, g[k].b ? "b" : "", g[k].u ? "u" : "", col[k]); } ng = true; } }
		if (ng) { ++bad; ++badType[type]; }
	}
	std::printf("文書 %ld、文字 %ld、違う文書 %ld：", docs, chars, bad); for (auto& [t, n] : badType) std::printf(" タイプ %d＝%ld", t, n); std::printf("\n"); std::fflush(stdout); ::_exit(0);
}
