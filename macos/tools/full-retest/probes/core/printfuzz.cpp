// 印刷の排版をでたらめな文書・でたらめな印刷ページ設定で調べる：
//   字が一つも抜けず重ならず順番どおりか・色が画面の色分け（SyntaxColors）と同じか・紙と余白の中に収まるか・行番号の数
// 使い方: printfuzz <作業フォルダー> <文書の TSV（colordisp と同じ：S 節 キー 値 ／ D タイプ \uXXXX 文字列）> [種]
#include "sakura_core/SakuraCore.h"
#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <map>
#include <random>
#include <string>
#include <vector>
using namespace sakura::core; namespace fs = std::filesystem;
static std::u16string un(const std::string& s) { std::u16string r; for (size_t i = 0; i < s.size(); ++i) if (s[i] == '\\' && s[i + 1] == 'u') { r += char16_t(std::stoi(s.substr(i + 2, 4), nullptr, 16)); i += 5; } else r += char16_t(static_cast<unsigned char>(s[i])); return r; }
static std::string u8(const std::u16string& s) { std::string r; for (size_t i = 0; i < s.size(); ++i) { unsigned c = s[i]; if (c >= 0xD800 && c < 0xDC00 && i + 1 < s.size()) c = 0x10000 + ((c - 0xD800) << 10) + (s[++i] - 0xDC00); if (c < 0x80) r += char(c); else if (c < 0x800) { r += char(0xC0 | c >> 6); r += char(0x80 | (c & 63)); } else if (c < 0x10000) { r += char(0xE0 | c >> 12); r += char(0x80 | (c >> 6 & 63)); r += char(0x80 | (c & 63)); } else { r += char(0xF0 | c >> 18); r += char(0x80 | (c >> 12 & 63)); r += char(0x80 | (c >> 6 & 63)); r += char(0x80 | (c & 63)); } } return r; }
struct A { unsigned text = 0; bool b = false, u = false; bool operator==(const A& o) const { return text == o.text && b == o.b && u == o.u; } };
int main(int argc, char** a)
{
	const fs::path dir = fs::absolute(a[1]); fs::create_directories(dir / "home"); ::setenv("HOME", (dir / "home").c_str(), 1); if (!Startup()) return 1;
	std::mt19937 rng(argc > 3 ? std::atoi(a[3]) : 1); auto R = [&](int lo, int hi) { return lo + int(rng() % unsigned(hi - lo + 1)); };
	std::ifstream in(a[2]); std::string l; long docs = 0, pages = 0, chars = 0, empty = 0; std::map<std::string, long> bad; int no = 0; std::map<std::string, int> shown; const auto papers = PaperList();
	auto ng = [&](const char* kind, const std::string& what) { ++bad[kind]; if (shown[kind]++ < 4) std::printf("%s 文書 %d：%s\n", kind, no, what.c_str()); };
	while (std::getline(in, l)) {
		std::vector<std::string> f; for (size_t p = 0;;) { const auto q = l.find('\t', p); f.push_back(l.substr(p, q == std::string::npos ? q : q - p)); if (q == std::string::npos) break; p = q + 1; }
		if (f[0] == "S") { SetCommonSetting(un(f[1]), un(f[2]), un(f[3])); continue; }
		const int type = std::atoi(f[1].c_str()); const std::u16string t = un(f[2]); ++no;
		auto d = Document::Create(); d->ChangeTypeTemporarily(type); d->AppendWithoutUndo(Text(t)); if (d->LineCount() == 0) continue;
		PrintSetting s = GetPrintSetting(0); for (int k = 0; k < 3; ++k) { s.header[k].clear(); s.footer[k].clear(); }
		SetPrintSettingField(s, PrintSettingField::FontHeight, R(0, 2) ? R(7, 60) : R(7, 200)); SetPrintSettingField(s, PrintSettingField::LineSpacing, R(0, 150)); SetPrintSettingField(s, PrintSettingField::Columns, R(1, 4)); SetPrintSettingField(s, PrintSettingField::ColumnSpace, R(0, 30));
		SetPrintSettingField(s, PrintSettingField::MarginTop, R(0, 50)); SetPrintSettingField(s, PrintSettingField::MarginBottom, R(0, 50)); SetPrintSettingField(s, PrintSettingField::MarginLeft, R(0, 50)); SetPrintSettingField(s, PrintSettingField::MarginRight, R(0, 50));
		s.paperSize = papers[R(0, int(papers.size()) - 1)].id; s.orientation = R(0, 1) ? PaperOrientation::Portrait : PaperOrientation::Landscape;
		s.colorPrint = R(0, 3) != 0; s.wordWrap = R(0, 1); s.kinsokuHead = R(0, 1); s.kinsokuTail = R(0, 1); s.kinsokuRet = R(0, 1); s.kinsokuKuto = R(0, 1); s.lineNumber = false;
		if (R(0, 1)) s.header[R(0, 2)] = u"見出し $p/$P"; if (R(0, 1)) s.footer[R(0, 2)] = u"- $p -";
		const auto lay = d->CreatePrintLayout(s); if (!lay) { ng("作れない", ""); continue; } if (lay->IsEmpty()) { ++empty; continue; } ++docs;
		// 画面の字と色
		std::u16string want; std::vector<A> wc; const int last = d->LineCount() - 1;
		for (int n = 0; n <= last; ++n) {
			const auto line = std::u16string(d->GetLine(n, true)); size_t len = line.size(); std::vector<int> c(len, int(ColorIndex::Text)); for (const auto& r : d->SyntaxColors(n)) for (int k = r.from; k < r.to && size_t(k) < len; ++k) c[size_t(k)] = int(r.color);
			for (size_t k = 0; k < len; ++k) { if (line[k] == u'\r' || line[k] == u'\n' || line[k] == u'\t' || line[k] == 0x85 || line[k] == 0x2028 || line[k] == 0x2029) continue; const auto x = d->GetColor(ColorIndex(c[k])); want += line[k]; wc.push_back({ unsigned(x.text), x.bold, x.underline }); }
		}
		// 印刷の字と色
		std::u16string got; std::vector<A> gc; const int H = s.fontHeight, W = (s.fontHeight + 1) / 2; const auto paper = lay->Paper(); const int hh = PrintHeaderHeight(s), fh = PrintFooterHeight(s); const int cw = lay->Columns() * W; int bodyRows = 0;
		for (int p = 0; p < lay->PageCount(); ++p) {
			const PrintPage pg = lay->GetPage(p, ExpandParameterView{}); ++pages; int lastY = -1, lastX = -1, col = -1;
			// ヘッダー・フッターは高さで見分ける（本文は上の余白＋ヘッダー高さ×2 から）
			for (const auto& r : pg.runs) {
				const int top = r.baseline - H; const bool head = hh && top < s.marginTop + hh, foot = fh && r.baseline > paper.height - s.marginBottom - fh * 2 + H; if (head || foot) { if (r.text.find(u"$") != Text::npos) ng("見出しの $", u8(std::u16string(r.text))); continue; }
				if (r.dx.size() != r.text.size()) ng("dx の数", u8(std::u16string(r.text)));
				int w = 0; for (int v : r.dx) w += v; if (r.x < s.marginLeft || r.x + w > paper.width - s.marginRight + 4 * W + 1) ng("左右の外", u8(std::u16string(r.text)) + " x=" + std::to_string(r.x) + " 幅 " + std::to_string(w) + " 紙 " + std::to_string(paper.width) + " 右の余白 " + std::to_string(s.marginRight));
				if (top < s.marginTop || r.baseline > paper.height - s.marginBottom + 1) ng("上下の外", u8(std::u16string(r.text)) + " y=" + std::to_string(r.baseline) + " 紙 " + std::to_string(paper.height) + " 下の余白 " + std::to_string(s.marginBottom) + " 行 " + std::to_string(lay->Lines()) + " 高さ " + std::to_string(H));
				int c = std::max(col, 0); if (r.baseline < lastY || (lay->Lines() == 1 && r.x >= s.marginLeft + (cw + s.columnSpace) * (c + 1))) c = col + 1; if (c >= s.columns) ng("段の数", std::to_string(c)); if (c == col && r.baseline == lastY && r.x < lastX) ng("重なる", u8(std::u16string(r.text)) + " x=" + std::to_string(r.x) + " 前の終わり " + std::to_string(lastX));
				if (r.baseline != lastY || c != col) ++bodyRows; lastY = r.baseline; lastX = r.tab ? r.x : r.x + w; col = c;	// 段は上に戻ったら次。TAB（下線だけ）の幅は原版の数え方で、絵文字の後では少し長い
				if (r.tab) continue; for (char16_t ch : r.text) { got += ch; gc.push_back({ unsigned(r.color), r.bold, r.underline }); }
			}
		}
		// 抜けた字・色
		if (got != want) { size_t k = 0; while (k < got.size() && k < want.size() && got[k] == want[k]) ++k; ng("字が違う", "位置 " + std::to_string(k) + " 印刷「" + u8(got.substr(k, 12)) + "」画面「" + u8(want.substr(k, 12)) + "」長さ " + std::to_string(got.size()) + "/" + std::to_string(want.size())); continue; }
		chars += long(got.size());
		if (s.colorPrint) for (size_t k = 0; k < got.size(); ++k) if (!(gc[k] == wc[k]) && got[k] != u' ' && got[k] != 0x3000) { char m[160]; std::snprintf(m, sizeof m, " 印刷 %06x%s%s 画面 %06x%s%s タイプ %d 位置 %zu 桁 %d", gc[k].text, gc[k].b ? "太" : "", gc[k].u ? "下" : "", wc[k].text, wc[k].b ? "太" : "", wc[k].u ? "下" : "", type, k, lay->Columns()); ng("色が違う", "「" + u8(got.substr(k > 12 ? k - 12 : 0, k > 12 ? 12 : k)) + "|" + u8(got.substr(k, 12)) + "」" + m); break; }
		// 行番号：レイアウト行の数と同じだけ出るか（本文の字は同じか）
		s.lineNumber = true; const auto l2 = d->CreatePrintLayout(s); if (!l2 || l2->IsEmpty() || l2->Lines() < 2) continue; long numbers = 0; std::u16string g2; const int lnw = l2->LineNumberColumns() * W, cw2 = l2->Columns() * W;
		for (int p = 0; p < l2->PageCount(); ++p) { const PrintPage pg = l2->GetPage(p, ExpandParameterView{}); int y = -1, col = 0; for (const auto& r : pg.runs) {
			const int top = r.baseline - H; if ((hh && top < s.marginTop + hh) || (fh && r.baseline > paper.height - s.marginBottom - fh * 2 + H)) continue;
			// 行ごとに最初の 1 つが行番号（本文の左端で終わる）
			if (r.baseline < y) ++col; const bool first = r.baseline != y; y = r.baseline; const int base = s.marginLeft + (cw2 + s.columnSpace) * col + lnw * (col + 1);
			if (first) { ++numbers; if (r.x < s.marginLeft || r.x + int(r.text.size()) * W != base || r.tab) ng("行番号の場所", u8(std::u16string(r.text)) + " x=" + std::to_string(r.x) + " 本文の左端 " + std::to_string(base)); continue; }
			if (!r.tab) g2 += std::u16string(r.text); } }
		if (g2 != want) ng("行番号つきで字が違う", "長さ " + std::to_string(g2.size()) + "/" + std::to_string(want.size())); if (numbers < d->LineCount() - 1) ng("行番号が足りない", std::to_string(numbers) + " 行数 " + std::to_string(d->LineCount()));
	}
	std::printf("文書 %ld（印字できる所がない %ld）、ページ %ld、文字 %ld：", docs, empty, pages, chars); if (bad.empty()) std::printf(" 問題なし"); for (auto& [k, n] : bad) std::printf(" %s %ld", k.c_str(), n); std::printf("\n");
}
