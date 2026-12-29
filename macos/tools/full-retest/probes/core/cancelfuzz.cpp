// 時間のかかる操作を、でたらめな時点で取り消したとき（第 9 次全面テスト）。1 つのスレッドと、いくつかのスレッドに分けたときの両方。
//  ① 開く：Canceled が返り、空の無題になる。そのあと編集・取り消し・もう一度開くのが、ふつうにできる（編集していた文書で開き直すときも）
//  ② 折り返し方法の変更：折り返しの設定も排版も前のまま。そのあと編集しても、排版し直したものと同じ
//  ③ すべて置換：途中まで置換した内容になり、「元に戻す」で前の内容、「やり直し」で途中までの内容
// 使い方：cancelfuzz <作業フォルダー> <最初の種> <件数> <秒>
#include "sakura_core/SakuraCore.h"
#include "../../../../core/api/Parallel.h"
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <random>
#include <string>
#include <unistd.h>
#include <vector>
using namespace sakura::core;
namespace fs = std::filesystem;
static Text T(const std::string& s) { return Text(s.begin(), s.end()); }
static std::mt19937 g;
static int R(int n) { return n <= 0 ? 0 : int(g() % unsigned(n)); }
static std::string Show(const Text& t, size_t max = 60) { std::string s; char b[12]; for (size_t i = 0; i < t.size() && i < max; ++i) { if (t[i] >= 0x20 && t[i] < 0x7F) s += char(t[i]); else { std::snprintf(b, sizeof b, "<%04X>", unsigned(t[i])); s += b; } } return s; }
//! 折り返すときの最大幅は使わない（fuzz.cpp と同じ）
static Text Dump(Document& d) { auto a = d.DebugDumpLayout(); if (d.GetViewSettings().wrapMethod != WrapMethod::None) a.erase(std::min(a.size(), a.rfind(u"maxwidth"))); return a; }
static Position P(Document& d)
{
	const int n = d.LineCount(); if (n <= 0 || R(12) == 0) return d.EndPosition();
	Position p; p.line = R(n); p.column = R(d.LineLength(p.line) + 1); const Text t = d.GetLine(p.line, true); const size_t c = size_t(p.column);
	if (c > 0 && c < t.size() && (t[c - 1] & 0xFC00) == 0xD800 && (t[c] & 0xFC00) == 0xDC00) --p.column;
	return p;
}
static Text Word() { static const std::vector<Text> w = { u"abc", u"\r\n", u"\n", u"あいう", u"漢字", u"\t", u"/*", u"*/", u"\"", u"  ", u"\U0001F600", u"xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx", u"\r\n\r\n", u"// c" }; return w[size_t(R(int(w.size())))]; }
int main(int argc, char** argv)
{
	const fs::path dir = fs::absolute(argv[1]); const int s0 = std::atoi(argv[2]), n = std::atoi(argv[3]); const double sec = std::atof(argv[4]);
	fs::create_directories(dir / "home"); ::setenv("HOME", (dir / "home").c_str(), 1); if (!Startup()) return 1;
	const auto t0 = std::chrono::steady_clock::now(); int done = 0, bad = 0, openCanceled = 0, wrapCanceled = 0, replaceStopped = 0, tooLate = 0; const int cores = int(std::thread::hardware_concurrency());
	Document::SetProgressIntervalForTest(0);	// 進み具合を毎回知らせる（ふだんは 16 ミリ秒ごと）
	std::string why; int seed = s0;
	const auto Bad = [&](const std::string& w) { ++bad; if (bad <= 12) { std::printf("NG 種 %d：%s\n", seed, w.c_str()); std::fflush(stdout); } };
	//! 少し編集して、排版し直したものと同じか・全部取り消すと元の内容に戻るか
	const auto Use = [&](Document& d, const char* when) {
		const Text before = d.GetText(); const int k = 1 + R(6); int steps = 0;
		for (int i = 0; i < k; ++i) { const auto a = P(d); auto b = a; if (R(2)) { b = P(d); } Range r{ a, b }; if (b < a) std::swap(r.from, r.to); const Text was = d.GetText(); if (d.Replace(r, Word()) == Result::Ok && d.GetText() != was) ++steps; }
		if (!d.VerifyLayoutBlocks()) Bad(std::string(when) + "：VerifyLayoutBlocks"); const Text x = Dump(d); d.Relayout(); if (x != Dump(d)) Bad(std::string(when) + "：編集した後の排版が、排版し直したものと違う");
		const Text after = d.GetText(); int u = 0; while (d.GetText() != before && d.CanUndo() && u < 100) { d.Undo(); ++u; } if (d.GetText() != before) Bad(std::string(when) + "：全部取り消しても前の内容に戻らない"); while (u-- > 0) d.Redo(); if (d.GetText() != after) Bad(std::string(when) + "：やり直すと違う"); };
	auto reused = Document::Create();	// ずっと使い回す文書（開き直す・別のファイルを開くのを取り消す）
	for (; seed < s0 + n; ++seed) {
		if (std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count() > sec) break;
		std::ofstream(dir / ("cur" + std::to_string(s0))) << seed; g.seed(unsigned(seed)); const int badBefore = bad;
		// ファイル
		static const std::vector<std::string> piece = { "a", "b ", "\t", "あ", "漢字", "😀", "/*", "*/", "int f(int x) {", "}", "// c", "\"s\"", "word word ", "　", "ｱｲｳ", "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" };
		const int len = 1 + R(R(3) ? 400 : 6000), eolRate = 2 + R(12); std::string b; if (R(4) == 0) b = "\xEF\xBB\xBF";
		for (int i = 0; i < len; ++i) { if (R(eolRate) == 0) b += R(5) ? "\r\n" : R(2) ? "\n" : "\r"; else b += piece[size_t(R(int(piece.size())))]; }
		const char* ext[] = { "txt", "cpp", "html", "py" }; const fs::path f = dir / (std::string("in.") + ext[R(4)]); std::ofstream(f, std::ios::binary) << b;
		const int threads = R(3) == 0 ? 1 : R(2) ? 2 + R(3) : cores; g_parallelRule.minSize = 1; g_parallelRule.threads = threads;
		OpenOptions o; o.useHistory = false; o.encoding = R(2) ? 4 : encoding::AutoDetect;
		// ① 開く
		int total = 0; auto plain = Document::Create(); OpenOptions count = o; count.progress = [&](ProgressPhase, int) { ++total; return true; };
		if (plain->Open(T(f.native()), count) != Result::Ok) { Bad("ふつうに開けない"); continue; }
		const Text text = plain->GetText(), layout = Dump(*plain); const auto wrap = plain->GetViewSettings();
		const bool reuse = R(2); auto fresh = Document::Create(); Document& d = reuse ? *reused : *fresh; if (reuse && d.LineCount() > 0 && R(2)) Use(d, "開く前");
		for (int k = 0; k < 3; ++k) {
			const int at = R(4) == 0 ? R(3) : R(total + 1); int calls = 0; OpenOptions c = o; c.progress = [&](ProgressPhase, int) { return calls++ != at; };
			const auto r = d.Open(T(f.native()), c); const std::string w = "開くのを取り消す（スレッド " + std::to_string(threads) + "、" + std::to_string(at) + "/" + std::to_string(total) + " 回目" + (reuse ? "、使い回し" : "") + "）";
			if (r == Result::Canceled) {
				++openCanceled; if (d.LineCount() != 0 || d.LayoutLineCount() != 0 || !d.GetText().empty()) Bad(w + "：空にならない 行 " + std::to_string(d.LineCount())); if (d.IsModified() || d.CanUndo() || !d.GetFileInfo().path.empty()) Bad(w + "：無題になっていない"); if (!d.VerifyLayoutBlocks()) Bad(w + "：VerifyLayoutBlocks");
				if (R(3) == 0) Use(d, w.c_str());
			} else if (r == Result::Ok) { ++tooLate; if (d.GetText() != text) Bad(w + "：最後まで開いたのに内容が違う"); } else Bad(w + "：結果 " + std::to_string(int(r)));
		}
		if (d.Open(T(f.native()), o) != Result::Ok || d.GetText() != text || Dump(d) != layout || d.IsModified() || d.CanUndo()) Bad("取り消した後でもう一度開いたものが違う（スレッド " + std::to_string(threads) + (reuse ? "、使い回し）" : "）"));
		// ② 折り返し
		for (int k = 0; k < 3; ++k) {
			if (R(3) == 0) d.SetWrap(WrapMethod(R(3)), 10 + R(120)); if (R(3) == 0) Use(d, "折り返しを変える前");
			const Text was = d.GetText(), before = Dump(d); const auto vs = d.GetViewSettings(); const auto m = WrapMethod(R(3)); const int col = 10 + R(120), at = R(3) == 0 ? 0 : R(200); int calls = 0; bool said = false;
			const bool changed = d.SetWrap(m, col, [&](ProgressPhase, int) { if (calls++ >= at) said = true; return !said; }); const std::string w = "折り返しの変更を取り消す（" + std::to_string(int(vs.wrapMethod)) + "/" + std::to_string(vs.wrapColumns) + " → " + std::to_string(int(m)) + "/" + std::to_string(col) + "、" + std::to_string(at) + " 回目）";
			if (d.GetText() != was) Bad(w + "：内容が変わった"); if (!d.VerifyLayoutBlocks()) Bad(w + "：VerifyLayoutBlocks");
			if (said && !changed) { ++wrapCanceled; const auto now = d.GetViewSettings(); if (now.wrapMethod != vs.wrapMethod || now.wrapColumns != vs.wrapColumns) Bad(w + "：設定が前のままでない"); if (Dump(d) != before) Bad(w + "：排版が前と違う"); }
			const Text a = Dump(d); d.Relayout(); if (a != Dump(d)) Bad(w + "：排版し直すと違う"); if (R(2)) Use(d, w.c_str());
		}
		// ③ すべて置換
		if (d.TextLength() < 60000) for (int k = 0; k < 2; ++k) {
			static const std::vector<Text> keys = { u"a", u"[ab]", u"\\r\\n", u"$", u"^", u"word", u"x+", u"漢", u".", u"\\s+" }, tos = { u"", u"yy", u"$&$&", u"\\r\\n", u"字" };
			ReplaceOptions ro; ro.search.regularExpression = true; ro.search.matchCase = R(2); ro.target = ReplaceTarget(R(2)); ro.consecutiveAll = R(4) == 0; const auto key = keys[size_t(R(int(keys.size())))], to = tos[size_t(R(int(tos.size())))];
			const Text before = d.GetText(); const bool undoable = d.CanUndo(); const int at = R(4) == 0 ? 0 : R(60); int calls = 0; bool said = false; ro.progress = [&](std::int32_t, std::int32_t, std::int32_t) { if (calls++ >= at) said = true; return !said; };
			SearchView v; v.caret = P(d); d.ReplaceAll(key, to, ro, v); if (said) ++replaceStopped; const Text after = d.GetText(); const std::string w = "すべて置換を止める（" + Show(key) + " → " + Show(to) + "、" + std::to_string(at) + " 回目）";
			if (!d.VerifyLayoutBlocks()) Bad(w + "：VerifyLayoutBlocks"); const Text x = Dump(d); d.Relayout(); if (x != Dump(d)) Bad(w + "：排版し直すと違う");
			if (after != before) { d.Undo(); if (d.GetText() != before) Bad(w + "：「元に戻す」1 回で前の内容に戻らない"); if (d.CanUndo() != undoable) Bad(w + "：元に戻した後、まだ戻せる／戻せなくなった"); d.Redo(); if (d.GetText() != after) Bad(w + "：「やり直し」で違う"); }
		}
		++done; if (bad != badBefore && bad > 200) break;
	}
	std::printf("%d 件。取り消した：開く %d 回（間に合わず最後まで開いた %d 回）・折り返し %d 回・すべて置換 %d 回。違った %d\n", done, openCanceled, tooLate, wrapCanceled, replaceStopped, bad); std::fflush(stdout); ::_exit(bad ? 3 : 0);
}
