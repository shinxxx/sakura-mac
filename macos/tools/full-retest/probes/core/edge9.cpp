// 端の値（負の列・なくなった行・とても深いアウトライン・長いパス・範囲の外の印刷設定）で核心ライブラリが落ちないか・終わるか。
// 使い方：edge9 <作業フォルダー> [項目の名前の一部]。1 項目ずつ子プロセスで動かし、落ちた・終わらない（60 秒）項目だけ「NG」と書く
#include "sakura_core/SakuraCore.h"
#include <climits>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <functional>
#include <string>
#include <sys/wait.h>
#include <unistd.h>
#include <vector>
using namespace sakura::core;
namespace fs = std::filesystem;
static std::string filter;
static int ng = 0, okCount = 0;
static bool verbose = false;
static Text T(const std::string& s) { return Text(s.begin(), s.end()); }	// ASCII だけ
static std::string U(const Text& t) { std::string r; for (char16_t c : t) { if (c < 0x80) r += char(c); else { char b[8]; std::snprintf(b, sizeof b, "\\u%04X", unsigned(c)); r += b; } } return r; }
static void run(const std::string& name, const std::function<std::string()>& f)
{
	if (!filter.empty() && name.find(filter) == std::string::npos) return;
	std::fflush(stdout); int fd[2]; if (::pipe(fd) != 0) return;
	const pid_t p = ::fork();
	if (p == 0) { ::close(fd[0]); ::alarm(60); const std::string s = f(); const std::string cut = s.substr(0, 4000); (void)!::write(fd[1], cut.data(), cut.size()); ::_exit(0); }
	::close(fd[1]); std::string out; char buf[4096]; for (ssize_t n; (n = ::read(fd[0], buf, sizeof buf)) > 0;) out.append(buf, size_t(n)); ::close(fd[0]);
	int st = 0; ::waitpid(p, &st, 0);
	if (WIFSIGNALED(st)) { ++ng; std::printf("NG %s：シグナル %d（%s）\n", name.c_str(), WTERMSIG(st), WTERMSIG(st) == SIGALRM ? "60 秒で終わらない" : ::strsignal(WTERMSIG(st))); }
	else if (WEXITSTATUS(st) != 0) { ++ng; std::printf("NG %s：終了コード %d\n", name.c_str(), WEXITSTATUS(st)); }
	else { ++okCount; if (verbose || !filter.empty()) std::printf("OK %s：%s\n", name.c_str(), out.c_str()); }
}
#define TAGHEAD "!_TAG_FILE_FORMAT\t2\t/x/\n!_TAG_FILE_SORTED\t1\t/x/\n!_TAG_PROGRAM_NAME\tExuberant Ctags\t//\n"
static const std::string TAGTAIL = [] { std::string r; for (int i = 0; i < 100; ++i) r += "zz" + std::to_string(1000 + i) + "\tz.c\t1;\"\tf\n"; return r; }();
static std::string N(long long v) { return std::to_string(v); }
int main(int argc, char** argv)
{
	const fs::path dir = fs::absolute(argv[1]); fs::create_directories(dir / "home"); ::setenv("HOME", (dir / "home").c_str(), 1);
	if (argc > 2) filter = argv[2]; if (argc > 3) verbose = true;
	if (!Startup()) return 1;
	const std::vector<int> lines = { INT_MIN, -1, 0, 1, 2, 3, INT_MAX }, cols = { INT_MIN, INT_MIN + 1, -100, -1, 0, 3, 100, INT_MAX - 1, INT_MAX };
	auto make = [](int wrap) { auto d = Document::Create(); d->AppendWithoutUndo(u"abc def ghi jkl mno pqr\r\n日本語\tx日本語日本語日本語\r\nlast line"); if (wrap) d->SetWrap(WrapMethod::SettingWidth, wrap); return d; };
	for (int wrap : { 0, 10 }) for (int l : lines) for (int c : cols) {
		run("LogicToLayout wrap" + N(wrap) + " (" + N(l) + "," + N(c) + ")", [&] { auto d = make(wrap); const auto r = d->LogicToLayout(Position{ l, c }); return N(r.line) + "," + N(r.x); });
		run("LayoutToLogic wrap" + N(wrap) + " (" + N(l) + "," + N(c) + ")", [&] { auto d = make(wrap); const auto r = d->LayoutToLogic(LayoutPosition{ l, c }); const auto e = d->LayoutToLogicEx(LayoutPosition{ l, c }); (void)e; return N(r.line) + "," + N(r.column); });
	}
	for (int s : { INT_MIN, INT_MIN + 1, -5, -1, 0, 1, 2, INT_MAX - 1, INT_MAX }) {
		run("StrWidth start " + N(s), [&] { auto d = make(0); return N(d->StrWidth(u"a\tb\t日本", s)); });
		run("StrLayoutLength start " + N(s), [&] { auto d = make(0); return N(d->StrLayoutLength(u"a\tb\t日本", s)); });
	}
	const Text sql = u"-- x\r\nCREATE PACKAGE BODY abc IS\r\nPROCEDURE p IS\r\nBEGIN\r\nNULL;\r\nEND;\r\nEND abc;\r\n";
	for (int wrap : { 0, 10 }) for (bool crlf : { true, false }) for (bool pl : { false, true }) for (int n : { INT_MIN, -1, 0, 1, 3, INT_MAX }) for (int b : { INT_MIN, INT_MIN + 1, -1, 0, 1, 2, 8, 9, INT_MAX }) {
		if (!pl && b != 1) continue;
		run("Jump wrap" + N(wrap) + (crlf ? " 改行" : " 折返") + (pl ? " PLSQL block " + N(b) : std::string()) + " 行 " + N(n), [&] { auto d = Document::Create(); d->AppendWithoutUndo(sql); if (wrap) d->SetWrap(WrapMethod::SettingWidth, wrap); JumpOptions o; o.lineNumber = n; o.lineNumIsCRLF = crlf; o.plsql = pl; o.plsqlBlockFirstLine = b; const auto r = d->JumpPosition(o); return r ? N(r->line) + "," + N(r->column) : std::string("なし"); });
	}
	for (int a : { INT_MIN, -1, 0, 2, 3, 4, INT_MAX }) {
		run("SetBookmark " + N(a), [&] { auto d = make(0); d->SetBookmark(a, true); d->SetBookmark(a, false); return std::string("済"); });
		for (int b : { INT_MIN, -1, 0, 2, 3, 4 }) run("ToggleBookmarks " + N(a) + "〜" + N(b), [&] { auto d = make(0); if (a == INT_MAX || (long long)b - a > 10 ) return std::string("省く"); d->ToggleBookmarks(a, b); return std::string("済"); });
	}
	// 深いアウトライン
	struct Deep { const char* name; OutlineType type; std::function<Text(int)> make; };
	auto rep = [](const Text& a, int n) { Text r; r.reserve(a.size() * size_t(n)); for (int i = 0; i < n; ++i) r += a; return r; };
	const std::vector<Deep> deeps = {
		{ "XML", OutlineType::Xml, [&](int n) { return rep(u"<a>\r\n", n) + rep(u"</a>\r\n", n); } },
		{ "HTML", OutlineType::Html, [&](int n) { return rep(u"<div>\r\n<p>x\r\n", n) + rep(u"</div>\r\n", n); } },
		{ "C++", OutlineType::Cpp, [&](int n) { return rep(u"namespace a {\r\n", n) + u"void f() {\r\n}\r\n" + rep(u"}\r\n", n); } },
		{ "Java", OutlineType::Java, [&](int n) { return rep(u"class A {\r\n", n) + u"void f() {\r\n}\r\n" + rep(u"}\r\n", n); } },
		{ "WZ", OutlineType::WzText, [&](int n) { Text r; const int m = n > 3000 ? 3000 : n; for (int i = 1; i <= m; ++i) { r += Text(size_t(i), u'.'); r += u"t\r\n"; } return r; } },
		{ "Python", OutlineType::Python, [&](int n) { Text r; const int m = n > 3000 ? 3000 : n; for (int i = 0; i < m; ++i) { r += Text(size_t(i), u' '); r += u"class A:\r\n"; } return r; } },
		{ "TeX", OutlineType::Tex, [&](int n) { return rep(u"\\section{a}\r\n\\subsection{b}\r\n", n); } },
		{ "COBOL", OutlineType::Cobol, [&](int n) { return rep(u"000100 A SECTION.\r\n000200 B.\r\n", n); } },
	};
	for (const auto& dp : deeps) for (int n : { 100, 3000, 30000, 300000 }) for (int s : { 0, 2 })
		run(std::string("アウトライン ") + dp.name + " " + N(n) + " 段 並べ替え " + N(s), [&] {
			auto d = Document::Create(); d->AppendWithoutUndo(dp.make(n)); auto r = d->AnalyzeOutline(dp.type); if (s) SortOutlineTree(r, OutlineSort(s));
			const int last = int(r.items.size()) - 1; const auto path = OutlineNodePath(r, last); return N(last + 1) + " 件、最後の項目の深さ " + N(long(path.size())); });
	// 長いパス
	for (int len : { 100, 200, 250, 254, 255, 256, 257, 258, 259, 260, 261, 300, 600, 900 }) {
		fs::path f = dir / "long"; while (int(f.native().size()) + 1 < len) f /= std::string(size_t(std::min(100, std::max(1, len - int(f.native().size()) - 1))), 'd');
		std::error_code ec; fs::create_directories(f, ec);
		run("タイプ別設定 書き出し・読み込み フォルダー " + N(long(f.native().size())) + " 字", [&] {
			const Text p = T((f / "t.ini").native()); const auto e = ExportTypeSetting(1, p); const bool there = fs::exists(f / "t.ini");
			const auto c = CheckTypeSettingFile(p); TypeSettingImportChoice ch; const auto i = ImportTypeSetting(p, 1, ch);
			std::string s = std::string("書き出し ") + (e.succeeded ? "○" : "×") + (there ? "（ある）" : "（ない）") + "、確認 " + (c.succeeded ? "○" : "×") + "、読み込み " + (i.succeeded ? "○" : "×");
			for (auto k : { TypeSettingFile::Colors, TypeSettingFile::RegexKeywords, TypeSettingFile::KeywordHelp }) { const Text q = T((f / ("k" + N(int(k)))).native()); const auto x = ExportTypeSettingFile(k, 1, {}, q); const auto y = ImportTypeSettingFile(k, 1, {}, q); s += std::string("、") + (x.succeeded ? "○" : "×") + (fs::exists(f / ("k" + N(int(k)))) ? "" : "（ない）") + (y.succeeded ? "○" : "×"); }
			return s + " " + U(e.message) + " " + U(i.message); });
		run("履歴・タグ フォルダー " + N(long(f.native().size())) + " 字", [&] { std::ofstream(f / "tags") << TAGHEAD << "abc\tx.c\t3;\"\tf\n"; std::ofstream(f / "a.c") << "abc\n"; TagJumpList t(T((f / "a.c").native()), true); const int n = t.FindDirect(u"abc"); const auto b = t.BestIndex(); const auto g = t.FullPathAndLine(0); return N(n) + "," + N(b) + "," + (g ? N(long(g->path.size())) : "なし"); });
	}
	// tags の 2 列目がとても長い
	for (int len : { 200, 259, 300, 700, 760, 800, 900, 1000, 1010 }) run("tags の 2 列目 " + N(len) + " 字", [&] {
		const fs::path f = dir / "tagsdir" / std::string(120, 'd'); fs::create_directories(f); std::ofstream(f / "tags") << TAGHEAD << "abc\t" << std::string(size_t(len), 'x') << "\t3;\"\tf\n" << TAGTAIL; TagJumpList t(T((f / "a.c").native()), true); const int n = t.FindDirect(u"abc"); const int b = t.BestIndex(); const auto g = t.FullPathAndLine(0); return N(n) + "," + N(b) + "," + (g ? N(long(g->path.size())) : "なし"); });
	for (int len : { 700, 1000 }) run("tags の S_FILE_BASEDIR " + N(len) + " 字＋2 列目 " + N(len) + " 字", [&] {
		const fs::path f = dir / "tagsdir2"; fs::create_directories(f); std::ofstream(f / "tags") << "!_TAG_S_FILE_BASEDIR\t/" << std::string(size_t(len), 'b') << "\t//\n" << TAGHEAD << "abc\t" << std::string(size_t(len), 'x') << "\t3;\"\tf\n" << TAGTAIL; TagJumpList t(T((f / "a.c").native()), true); const int n = t.FindDirect(u"abc"); const int b = t.BestIndex(); const auto g = t.FullPathAndLine(0); return N(n) + "," + N(b) + "," + (g ? N(long(g->path.size())) : "なし"); });
	// 印刷設定
	auto print = [&](const std::string& name, const std::function<void(PrintSetting&)>& set) {
		run("印刷 " + name, [&] { auto d = Document::Create(); Text t; for (int i = 0; i < 300; ++i) t += u"abc 日本語\tdef ghi jkl mno pqr stu vwx yz、日本語日本語日本語日本語。\r\n"; d->AppendWithoutUndo(t); PrintSetting s = GetPrintSetting(0); set(s); const auto l = d->CreatePrintLayout(s); if (!l) return std::string("作れない"); std::string r = N(l->Columns()) + " 桁 " + N(l->Lines()) + " 行 " + N(l->PageCount()) + " ページ" + (l->IsEmpty() ? " 空" : ""); if (!l->IsEmpty()) { l->GetPage(0, {}); l->GetPage(l->PageCount() - 1, {}); l->GetPage(l->PageCount(), {}); l->GetPage(-1, {}); } return r; });
		run("印刷（保存した設定） " + name, [&] { PrintSetting s = GetPrintSetting(0); set(s); SetPrintSetting(0, s); auto d = Document::Create(); d->AppendWithoutUndo(u"abc\r\n日本語\r\n"); const auto l = d->CreatePrintLayout(GetPrintSetting(0)); return l ? N(l->PageCount()) + " ページ" : std::string("作れない"); });
	};
	for (int v : { INT_MIN, -100, -1, 0, 1, 3, 4, 100, 10000, INT_MAX }) {
		print("段数 " + N(v), [v](PrintSetting& s) { s.columns = v; }); print("フォント高 " + N(v), [v](PrintSetting& s) { s.fontHeight = v; }); print("フォント幅 " + N(v), [v](PrintSetting& s) { s.fontWidth = v; });
		print("行送り " + N(v), [v](PrintSetting& s) { s.lineSpacing = v; }); print("段の隙間 " + N(v), [v](PrintSetting& s) { s.columns = 2; s.columnSpace = v; }); print("余白 左 " + N(v), [v](PrintSetting& s) { s.marginLeft = v; }); print("余白 上 " + N(v), [v](PrintSetting& s) { s.marginTop = v; });
		print("行番号＋フォント幅 " + N(v), [v](PrintSetting& s) { s.lineNumber = true; s.fontWidth = v; }); print("用紙 " + N(v), [v](PrintSetting& s) { s.paperSize = std::int16_t(v); });
	}
	// 文字コードの番号
	{ const fs::path f = dir / "enc.txt"; std::ofstream(f) << "abc\r\n\x93\xfa\x96\x7b\r\n";
	for (int v : { INT_MIN, -100, -5, -1, 0, 8, 20, 50, 99, 100, 101, 932, 1252, 9999, 65001, 99999, INT_MAX }) run("開く 文字コード " + N(v), [&] { auto d = Document::Create(); OpenOptions o; o.encoding = v; const auto r = d->Open(T(f.native()), o); return N(int(r)) + "、行 " + N(d->LineCount()); }); }
	for (const char16_t* name : { u".", u"..", u"a.", u" ", u"a ", u".a" }) run("プロファイル名 「" + U(name) + "」", [&] { return N(int(CheckProfileName(name, {}, -1))) + " " + U(ProfileDirectory(name)); });
	std::printf("OK %d 件、NG %d 件\n", okCount, ng); std::fflush(stdout); ::_exit(ng ? 1 : 0);
}
