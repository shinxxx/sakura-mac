/*! @file
	@brief 性能第 9 步：すべて置換の速い進め方（行のデータだけ書き換えて、最後に全体のレイアウトを 1 回作り直す）の测试

	同じ入力を「1 つずつレイアウトも直す」（第 8 步までの処理）と「レイアウトを直さない」の両方に通して、
	文書・レイアウトの全部の行・取り消しバッファの中身・キャレット・行の印・取り消した後・やり直した後が
	1 文字も違わないことを確かめる。

	1.0.2（卡死测试）：とても長い行の一致をまとめて置き換えるときと、選択範囲・貼り付けの置換（ReplaceAllLayout）も、同じように比べる。
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "pch.h"
#include "sakura_core/SakuraCore.h"

#include "env/CDocTypeManager.h"
#include "env/DLLSHAREDATA.h"
#include "types/CType.h"

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <functional>
#include <optional>
#include <random>
#include <string>
#include <vector>

using namespace sakura::core;

namespace {

constexpr std::int32_t kFontSize = 16;

std::string Show(const Text& t)
{
	std::string s;
	char buf[16];
	for (const char16_t c : t) {
		if (0x20 <= c && c < 0x7F) {
			s += static_cast<char>(c);
		} else if (c == u'\n') {
			s += "\\n\n";
		} else {
			std::snprintf(buf, sizeof(buf), "\\u%04X", static_cast<unsigned>(c));
			s += buf;
		}
	}
	return s;
}

//! C++ の u"..." にそのまま貼れる形
std::string ShowOneLine(const Text& t)
{
	std::string s;
	char buf[16];
	for (const char16_t c : t) {
		if (0x20 <= c && c < 0x7F && c != u'"' && c != u'\\') {
			s += static_cast<char>(c);
		} else {
			std::snprintf(buf, sizeof(buf), "\\x%04X\" u\"", static_cast<unsigned>(c));
			s += buf;
		}
	}
	return s;
}

//! いろいろな文字の行：半角・TAB・全角・半角カナ・サロゲートペア・異体字セレクタ・結合文字・幅 0 の文字・単独のサロゲート
const std::vector<Text> kLines = {
	u"abc def abc\r\n",
	u"\tabc\tあいう abc\n",
	u"\r\n",
	u"xabcx \U0001F600abc\U0001F600 abc\r",
	u"ｱｲｳ abc ＡＢＣ abcabc 葛\U000E0100abc\r\n",
	u"e\u0301abc\u200Babc a\u0301\n",
	u"abc\xD83D abc \xDE00" u"abc\r\n",
	u"a long line that wraps: abc abc abc abc abc abc abc abc abc abc abc abc abc abc、。abc（abc）abc\r\n",
	u"last abc",
};

Text Join(const std::vector<Text>& lines)
{
	Text t;
	for (const Text& l : lines) t += l;
	return t;
}

struct Variant {
	const char* name;
	WrapMethod wrap;
	std::int32_t columns;
	int indentLayout;
	bool kinsoku;
	int columnSpace = 0;
};
const Variant kVariants[] = {
	{ "nowrap", WrapMethod::None, 80, 0, false },
	{ "wrap10", WrapMethod::SettingWidth, 10, 0, false },
	{ "wrap23-indent", WrapMethod::SettingWidth, 23, 1, false },
	{ "wrap16-kinsoku", WrapMethod::SettingWidth, 16, 2, true },
	{ "nowrap-space3", WrapMethod::None, 80, 0, false, 3 },
	{ "wrap12-space2", WrapMethod::SettingWidth, 12, 1, false, 2 },
};

class MacReplaceFastTest : public ::testing::Test {
public:
	void SetUp() override
	{
		ASSERT_TRUE(Startup());
		SetLayoutFont(u"TestMono", kFontSize);
		ASSERT_TRUE(CDocTypeManager().GetTypeConfig(CTypeConfig(0), m_type));
		Document::SetReplaceAllPathForTest(Document::ReplaceAllPath::Auto);
	}
	void TearDown() override
	{
		Document::SetReplaceAllPathForTest(Document::ReplaceAllPath::Auto);
		Document::SetBulkReplaceMinLinesForTest(5000);
		Document::SetLongLineForTest(0);
		Shutdown(false);
	}
	void Apply(const Variant& v)
	{
		m_type.m_nTextWrapMethod = WRAP_NO_TEXT_WRAP;
		m_type.m_nTabSpace = CKetaXInt(4);
		m_type.m_nColumnSpace = v.columnSpace;
		m_type.m_nIndentLayout = v.indentLayout;
		m_type.m_bKinsokuHead = v.kinsoku;
		m_type.m_bKinsokuTail = v.kinsoku;
		m_type.m_bKinsokuRet = v.kinsoku;
		m_type.m_bKinsokuKuto = v.kinsoku;
		m_type.m_bWordWrap = v.kinsoku;
		ASSERT_TRUE(CDocTypeManager().SetTypeConfig(CTypeConfig(0), m_type));
	}
	std::unique_ptr<Document> Make(const Variant& v, const Text& text)
	{
		auto doc = Document::Create();
		EXPECT_EQ(Result::Ok, doc->Replace(Range{ Position{}, doc->EndPosition() }, text));
		doc->SetWrap(v.wrap, v.columns);
		return doc;
	}

	//! 置換の後の文書の様子（比べるもの全部）
	struct Outcome {
		std::string result;		//!< 置換の結果（状態・数・中止・キャレット・選択）
		std::string text;
		std::string layout;		//!< レイアウトの全部の行
		std::string undo;		//!< 取り消しバッファの中身
		std::string marks;		//!< 行の印（ブックマーク・差分・変更行）と「変更あり」
		std::string afterUndo;	//!< 取り消した後（文書・キャレット・レイアウト・行の印・取り消しバッファ）
		std::string afterRedo;	//!< やり直した後（同じ）
		int undoSteps = 0;		//!< 取り消せる回数
		int count = 0;
		int fastCount = 0;		//!< レイアウトを直さずに置き換えた回数
		int undoFastCount = 0;	//!< 取り消しで（同じ）
		int redoFastCount = 0;	//!< やり直しで（同じ）
	};
	struct Case {
		const char* name;
		Text key;
		Text rep;
		std::uint32_t flags;	//!< 1 単語単位、2 大文字小文字を区別、4 正規表現、8 置換の繰返し、0x10 選択範囲、0x100 * ReplaceTarget
		int cancelAt = -1;		//!< この数だけ置換したら中止（-1：中止しない）
	};
	struct DocSpec {
		const char* name;
		Text text;
		bool cpp = false;		//!< C/C++ の種類（行をまたぐ色分け）
		bool saved = false;		//!< 保存してから置換する（変更行の印がない状態から）
		Text diffOther;			//!< 空でなければ、これとの差分の印を付けておく
	};

	static std::string Pos(const Position& p) { return std::to_string(p.line) + ":" + std::to_string(p.column); }
	static std::string Marks(const Document& doc)
	{
		std::string s = doc.IsModified() ? "modified " : "clean ";
		for (std::int32_t i = 0; i < doc.LineCount(); ++i) {
			s += doc.IsBookmarked(i) ? 'B' : '.';
			s += static_cast<char>('0' + static_cast<int>(doc.GetDiffMark(i)));
			s += doc.IsLineModified(i) ? 'M' : '.';
			s += ' ';
		}
		return s;
	}
	static std::string Snapshot(const Document& doc, const Position& caret, bool undoBuffer = true)
	{
		return Show(doc.GetText()) + "\n@" + Pos(caret) + "\n" + Show(doc.DebugDumpLayout()) + "\n" + Marks(doc) + "\n" + (undoBuffer ? Show(doc.DebugDumpUndo()) : "");
	}

	static std::unique_ptr<Document> Prepare(const Variant& v, const DocSpec& spec)
	{
		auto doc = Document::Create();
		EXPECT_EQ(Result::Ok, doc->Replace(Range{ Position{}, doc->EndPosition() }, spec.text));
		if (spec.cpp) EXPECT_TRUE(doc->ChangeTypeTemporarily(TypeIndexOfExtension(u"cpp")));
		doc->SetWrap(v.wrap, v.columns);
		if (spec.saved) {
			const auto file = std::filesystem::temp_directory_path() / "sakura-replace-fast-test.txt";
			const std::string f = file.string();
			EXPECT_EQ(Result::Ok, doc->SaveAs(Text(f.begin(), f.end())));
			std::filesystem::remove(file);
		}
		if (!spec.diffOther.empty()) doc->ApplyDiff(spec.diffOther, DiffOptions{}, false);
		for (std::int32_t i = 0; i < doc->LineCount(); i += 3) doc->SetBookmark(i, true);
		if (doc->LineCount() > 4) doc->SetBookmark(4, true);
		return doc;
	}
	static ReplaceOptions Options(const Case& c)
	{
		ReplaceOptions opt;
		opt.search.wholeWord = (c.flags & 1) != 0;
		opt.search.matchCase = (c.flags & 2) != 0;
		opt.search.regularExpression = (c.flags & 4) != 0;
		opt.consecutiveAll = (c.flags & 8) != 0;
		opt.selectedArea = (c.flags & 0x10) != 0;
		opt.target = static_cast<ReplaceTarget>((c.flags >> 8) & 3);
		if (c.cancelAt >= 0) opt.progress = [at = c.cancelAt](std::int32_t count, std::int32_t, std::int32_t) { return count < at; };
		return opt;
	}
	//! 置換した後の文書、取り消した後、やり直した後
	void Collect(Document& doc, Outcome& o) const
	{
		o.text = Show(doc.GetText());
		o.layout = Show(doc.DebugDumpLayout());
		if (m_compareUndoBuffer) o.undo = Show(doc.DebugDumpUndo());
		o.marks = Marks(doc);
		Position caret;
		if (doc.CanUndo()) {
			EXPECT_EQ(Result::Ok, doc.Undo(&caret));
			o.undoFastCount = doc.LastBulkReplaceCountForTest();
			o.afterUndo = Snapshot(doc, caret, m_compareUndoBuffer);
			if (doc.CanRedo()) {
				EXPECT_EQ(Result::Ok, doc.Redo(&caret));
				o.redoFastCount = doc.LastBulkReplaceCountForTest();
				o.afterRedo = Snapshot(doc, caret, m_compareUndoBuffer);
			}
		}
		while (doc.CanUndo() && o.undoSteps < 100) {
			EXPECT_EQ(Result::Ok, doc.Undo(&caret));
			++o.undoSteps;
		}
	}

	Outcome Run(Document::ReplaceAllPath path, const Variant& v, const DocSpec& spec, const Case& c)
	{
		Outcome o;
		const auto doc = Prepare(v, spec);
		const ReplaceOptions opt = Options(c);
		SearchView view;
		if (opt.selectedArea) {
			const Position to{ std::min<std::int32_t>(doc->LineCount() - 1, 5), 3 };
			view.selection = Range{ Position{ 1, 0 }, to };
			view.caret = to;
		}
		Document::SetReplaceAllPathForTest(path);
		const ReplaceResult r = doc->ReplaceAll(c.key, c.rep, opt, view);
		o.count = r.count;
		o.fastCount = Document::LastReplaceAllFastCountForTest();
		o.result = "status " + std::to_string(static_cast<int>(r.status)) + " count " + std::to_string(r.count)
			+ (r.canceled ? " canceled" : "") + " caret " + Pos(r.view.caret);
		if (r.view.selection) o.result += " sel " + Pos(r.view.selection->from) + "-" + Pos(r.view.selection->to);
		Collect(*doc, o);
		Document::SetReplaceAllPathForTest(Document::ReplaceAllPath::Auto);
		return o;
	}

	//! 画面の状態を使う置換（ReplaceAllLayout）。range がなければ、貼り付けでファイル全体を置換する
	Outcome RunLayout(Document::ReplaceAllPath path, const Variant& v, const DocSpec& spec, const Case& c, const std::optional<Range>& range, bool paste)
	{
		Outcome o;
		const auto doc = Prepare(v, spec);
		ReplaceOptions opt = Options(c);
		opt.paste = paste;
		opt.selectedArea = range.has_value();
		ReplaceLayoutView view;
		if (range) {
			const Position end = doc->EndPosition();
			view.selected = true;
			view.selectFrom = doc->LogicToLayout(std::min(range->from, end));
			view.selectTo = view.caret = doc->LogicToLayout(std::min(range->to, end));
			view.caretLogic = std::min(range->to, end);
		}
		Document::SetReplaceAllPathForTest(path);
		const ReplaceLayoutResult r = doc->ReplaceAllLayout(c.key, c.rep, opt, view, ClipboardKind::Normal);
		o.count = r.count;
		o.fastCount = Document::LastReplaceAllFastCountForTest();
		const auto at = [](const LayoutPosition& p) { return std::to_string(p.line) + ":" + std::to_string(p.x); };
		o.result = "status " + std::to_string(static_cast<int>(r.status)) + " count " + std::to_string(r.count) + (r.canceled ? " canceled" : "")
			+ " caret " + at(r.view.caret) + " " + Pos(r.view.caretLogic);
		if (r.view.selected) o.result += " sel " + at(r.view.selectFrom) + "-" + at(r.view.selectTo);
		Collect(*doc, o);
		Document::SetReplaceAllPathForTest(Document::ReplaceAllPath::Auto);
		return o;
	}

	static void ExpectSame(const Outcome& slow, const Outcome& o, const std::string& label)
	{
		EXPECT_EQ(slow.result, o.result) << label;
		EXPECT_EQ(slow.text, o.text) << label;
		EXPECT_EQ(slow.layout, o.layout) << label;
		EXPECT_EQ(slow.undo, o.undo) << label;
		EXPECT_EQ(slow.marks, o.marks) << label;
		EXPECT_EQ(slow.afterUndo, o.afterUndo) << label;
		EXPECT_EQ(slow.afterRedo, o.afterRedo) << label;
		EXPECT_EQ(slow.undoSteps, o.undoSteps) << label;
	}

	//! 同じ入力を 3 つの進め方に通して比べる。@return 1 つずつ直す進め方の結果
	Outcome Compare(const Variant& v, const DocSpec& spec, const Case& c)
	{
		const std::string label = std::string(v.name) + " / " + spec.name + " / " + c.name;
		if (getenv("SAKURA_SHOW_CASES")) { std::printf("case %s\n", label.c_str()); std::fflush(stdout); }
		const auto t0 = std::chrono::steady_clock::now();
		struct Timer {
			std::chrono::steady_clock::time_point t0; const std::string& label;
			~Timer() { const auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now() - t0).count(); if (getenv("SAKURA_SHOW_SLOW_CASES") && ms > 300) std::printf("slow case %lld ms: %s\n", static_cast<long long>(ms), label.c_str()); }
		} timer{ t0, label };
		const Outcome slow = Run(Document::ReplaceAllPath::Slow, v, spec, c);
		EXPECT_EQ(0, slow.fastCount) << label;
		for (const auto path : { Document::ReplaceAllPath::Fast, Document::ReplaceAllPath::Auto }) {
			const std::string l = label + (path == Document::ReplaceAllPath::Fast ? " (fast)" : " (auto)");
			const Outcome o = Run(path, v, spec, c);
			ExpectSame(slow, o, l);
			if (path == Document::ReplaceAllPath::Fast) {
				m_fastTotal += o.fastCount;
				m_fastCases += o.fastCount > 0 ? 1 : 0;
			}
		}
		++m_cases;
		m_replaced += slow.count;
		return slow;
	}

	STypeConfig m_type{};
	bool m_compareUndoBuffer = true;	//!< 取り消しバッファの中身も比べる
	int m_cases = 0;
	long long m_replaced = 0;
	long long m_fastTotal = 0;
	int m_fastCases = 0;
};

//! 置換の組（検索文字列・置換後・選択肢）
const std::vector<MacReplaceFastTest::Case>& Cases()
{
	using C = MacReplaceFastTest::Case;
	static const std::vector<C> cases = {
		// ふつうの検索
		{ "plain", u"abc", u"X", 0 },
		{ "plain-delete", u"abc", u"", 0 },
		{ "plain-grow", u"abc", u"abcabc", 0 },
		{ "plain-newline", u"abc", u"a\r\nb", 0 },
		{ "plain-two-newlines", u"abc ", u"\n\n", 0 },
		{ "plain-case", u"ABC", u"x", 2 },
		{ "plain-nocase", u"ABC", u"x", 0 },
		{ "plain-word", u"abc", u"W", 1 },
		{ "plain-nomatch", u"zzzz", u"y", 0 },
		{ "plain-space", u" ", u"", 0 },
		{ "plain-tab", u"\t", u"    ", 0 },
		{ "plain-kanji", u"あ", u"亜", 0 },
		{ "plain-before-ivs", u"葛", u"X", 0 },
		{ "plain-high-surrogate", Text(1, char16_t(0xD83D)), u"H", 0 },
		{ "plain-before-combining", u"e", u"E", 0 },
		{ "plain-to-surrogate", u"abc", u"\U0001F600", 0 },
		{ "plain-to-combining", u"abc", u"\u0301", 0 },
		{ "plain-to-zwsp", u"abc", u"a\u200B", 0 },
		{ "plain-to-cr", u"abc", u"\r", 0 },
		{ "plain-make-pair", u" ", Text(1, char16_t(0xD83D)), 0 },
		// 挿入・行削除
		{ "insert-before", u"abc", u"<", 0x100 },
		{ "insert-after", u"abc", u">", 0x200 },
		{ "insert-before-newline", u"abc", u"\r\n", 0x100 },
		{ "insert-after-newline", u"abc", u"\n", 0x200 },
		{ "delete-line", u"abc", u"", 0x300 },
		{ "delete-line-rare", u"last", u"", 0x300 },
		// 正規表現（行単位の置換）
		{ "re", u"a(b)c", u"[$1]", 4 },
		{ "re-case", u"A(B)C", u"[$1]", 6 },
		{ "re-line-head", u"^", u"> ", 4 },
		{ "re-line-end", u"$", u";", 4 },
		{ "re-eol-to-lf", u"\\r\\n", u"\\n", 4 },
		{ "re-join-lines", u"\\r\\n", u"", 4 },
		{ "re-join-any", u"[\\r\\n]+", u" ", 4 },
		{ "re-delete-lines", u"^.*abc.*\\r?\\n?", u"", 4 },
		{ "re-split", u" ", u"\\r\\n", 4 },
		{ "re-empty", u"x*", u"-", 4 },
		{ "re-lookahead", u"(?=abc)", u"_", 4 },
		{ "re-double", u"[a-c]", u"$&$&", 4 },
		{ "re-dot", u".", u"..", 4 },
		{ "re-alt-end", u"abc|$", u"!", 4 },
		{ "re-cr", u"\\r", u"", 4 },
		{ "re-word", u"abc", u"W", 5 },
		{ "re-surrogate", u"\\x{1F600}", u"s", 4 },
		{ "re-to-surrogate", u"abc", u"\U0001F600", 4 },
		{ "re-nomatch", u"q{3}", u"", 4 },
		{ "re-insert-before", u"abc", u"<", 0x104 },
		{ "re-insert-after", u"abc", u">", 0x204 },
		{ "re-delete-line", u"^$", u"", 0x304 },
		{ "re-delete-line-abc", u"abc$", u"", 0x304 },
		// 正規表現（置換の繰返し）
		{ "rec", u"a(b)c", u"[$1]", 12 },
		{ "rec-line-head", u"^", u"> ", 12 },
		{ "rec-line-end", u"$", u";", 12 },
		{ "rec-eol-to-lf", u"\\r\\n", u"\\n", 12 },
		{ "rec-join-lines", u"\\r\\n", u"", 12 },
		{ "rec-cr", u"\\r", u"", 12 },
		{ "rec-empty", u"x*", u"-", 12 },
		{ "rec-lookahead", u"(?=abc)", u"_", 12 },
		{ "rec-delete-lines", u"^.*abc.*\\r?\\n?", u"", 12 },
		{ "rec-split", u" ", u"\\r\\n", 12 },
		{ "rec-insert-before", u"abc", u"<", 0x10C },
		// 選択範囲（速い進め方は使わない）
		{ "selection", u"abc", u"X", 0x10 },
		{ "selection-re", u"a(b)c", u"$1\\r\\n", 0x14 },
		// 中止
		{ "cancel-0", u"abc", u"X", 0, 0 },
		{ "cancel-3", u"abc", u"X", 0, 3 },
		{ "cancel-3-newline", u"abc", u"\r\n", 0, 3 },
		{ "cancel-re-2", u"a(b)c", u"[$1]", 4, 2 },
		{ "cancel-rec-5", u"a(b)c", u"[$1]", 12, 5 },
		{ "cancel-60", u"abc", u"XY", 0, 60 },
		{ "cancel-400", u"abc", u"XY", 0, 400 },
	};
	return cases;
}

//! 行の多い文書（Auto で途中から切り替わる。1000 行以上は複数のスレッドでレイアウトする）
Text ManyLines(int n, bool cpp)
{
	Text t;
	for (int i = 0; i < n; ++i) {
		const std::string num = std::to_string(i);
		t += Text(num.begin(), num.end());
		switch (i % 7) {
		case 0: t += u" abc def abc ghi\r\n"; break;
		case 1: t += u"\tabc あいう abcabc\n"; break;
		case 2: t += cpp ? u" /* abc\r\n" : u"\r\n"; break;
		case 3: t += cpp ? u" abc */ \"abc\" // abc\r\n" : u" x abc \U0001F600abc\r\n"; break;
		case 4: t += u" a long line that wraps abc abc abc abc abc abc abc abc abc abc abc ABC last\r\n"; break;
		case 5: t += u" no match here\r"; break;
		default: t += u" abc\r\n"; break;
		}
	}
	t += u"last abc";
	return t;
}

} // namespace

// レイアウトを見ずに求めた「レイアウト位置にして戻した位置」は、本当にレイアウトを通した位置と同じ
TEST_F(MacReplaceFastTest, SafePositionsSurviveTheLayoutRoundTrip)
{
	int nSafe = 0, nUnsafeSame = 0, nUnsafeMoved = 0;
	for (const Variant& v : kVariants) {
		Apply(v);
		for (int withLastEol = 0; withLastEol < 2; ++withLastEol) {
			std::vector<Text> lines = kLines;
			// TAB の直後の異体字セレクタ（前は、行末の位置だけ行の幅の数え方が食い違って手前に戻った。1.0.2 で直した）
			lines.insert(lines.begin() + 7, u"tab\t\U000E0100abc\tabc\r\n");
			lines.back() += u"\t\U000E0100";
			if (withLastEol) lines.back() += u"\r\n";
			const auto doc = Make(v, Join(lines));
			const int nLines = static_cast<int>(lines.size());
			for (int y = 0; y <= nLines + 1; ++y) {
				const int nLen = y < nLines ? static_cast<int>(lines[y].size()) : 0;
				for (int x = 0; x <= nLen + 1; ++x) {
					const auto r = doc->DebugLayoutRoundTrip(y, x);
					const bool same = r.line == y && r.column == x;
					if (r.known) {
						++nSafe;
						EXPECT_TRUE(r.line == r.knownLine && r.column == r.knownColumn)
							<< v.name << " eol=" << withLastEol << " (" << y << "," << x << ") -> (" << r.line << "," << r.column
							<< ") known (" << r.knownLine << "," << r.knownColumn << ")";
					} else if (same) {
						++nUnsafeSame;
						if (getenv("SAKURA_SHOW_ROUNDTRIP")) std::printf("unsafe but same: %s eol=%d (%d,%d) len=%d\n", v.name, withLastEol, y, x, nLen);
					} else {
						++nUnsafeMoved;
						if (getenv("SAKURA_SHOW_ROUNDTRIP")) std::printf("moved: %s eol=%d (%d,%d) -> (%d,%d) len=%d\n", v.name, withLastEol, y, x, r.line, r.column, nLen);
					}
				}
			}
		}
	}
	EXPECT_LT(1500, nSafe);
	EXPECT_LT(0, nUnsafeMoved);	// 動く位置（サロゲートペアの間等）が入力に入っている
	std::printf("known %d, unknown-but-same %d, unknown-moved %d\n", nSafe, nUnsafeSame, nUnsafeMoved);
}

// いろいろな文字・改行の文書で、置換の組と折り返しの組み合わせを全部比べる
TEST_F(MacReplaceFastTest, SameResultOnMixedDocument)
{
	std::vector<Text> withEol = kLines;
	withEol.erase(withEol.begin() + 6);	// 単独のサロゲートのある行は保存できないので除く
	withEol.back() += u"\r\n";
	const DocSpec docs[] = {
		{ "mixed", Join(kLines) },
		{ "mixed-eol-saved", Join(withEol), false, true },
		{ "mixed-diff", Join(kLines), false, false, u"abc def abc\r\nchanged\r\n\r\nlast abc" },
	};
	for (const Variant& v : kVariants) {
		Apply(v);
		for (const DocSpec& d : docs) {
			for (const Case& c : Cases()) Compare(v, d, c);
		}
	}
	// 速い進め方が実際に使われている（ほとんどの組でレイアウトを直さずに置き換えた）
	EXPECT_LT(m_cases / 2, m_fastCases);
	std::printf("cases %d, replaced %lld, without layout %lld (in %d cases)\n", m_cases, m_replaced, m_fastTotal, m_fastCases);
}

// 行の多い文書（1000 行以上は複数のスレッドでレイアウトする）：Auto は途中から切り替わる
TEST_F(MacReplaceFastTest, SameResultOnManyLines)
{
	// 時間のかかる組（全部の行をつないで 1 行にする等）を除いた代表の組
	const std::vector<std::string> names = {
		"plain", "plain-delete", "plain-newline", "plain-two-newlines", "plain-word", "plain-nomatch", "plain-high-surrogate",
		"plain-make-pair", "insert-before", "insert-after-newline", "delete-line", "re", "re-line-head", "re-eol-to-lf",
		"re-join-lines", "re-delete-lines", "re-split", "re-alt-end", "rec", "rec-join-lines", "rec-lookahead", "selection",
		"cancel-3", "cancel-60", "cancel-400",
	};
	const DocSpec docs[] = {
		{ "many", ManyLines(1100, false) },
		{ "many-saved", ManyLines(1050, false), false, true },
	};
	const Variant variants[] = { kVariants[0], kVariants[2] };
	for (const Variant& v : variants) {
		Apply(v);
		for (const DocSpec& d : docs) {
			for (const Case& c : Cases()) {
				if (std::find(names.begin(), names.end(), c.name) == names.end()) continue;
				if (&d == &docs[1] && std::string(c.name).find("surrogate") != std::string::npos) continue;
				Compare(v, d, c);
			}
		}
	}
	EXPECT_EQ(static_cast<int>(names.size()) * 4 - 2, m_cases);
	EXPECT_LT(m_cases / 2, m_fastCases);
	std::printf("cases %d, replaced %lld, without layout %lld (in %d cases)\n", m_cases, m_replaced, m_fastTotal, m_fastCases);
}

// 行をまたぐ色分け（ブロックコメント）のある種類：コメントの始まり・終わりを置換で消したり作ったりしても、行頭の色分けの状態が同じ
TEST_F(MacReplaceFastTest, SameResultWithBlockComments)
{
	const DocSpec docs[] = {
		{ "cpp-small", u"int abc; /* abc\r\nabc */ abc\r\n// abc\r\n\"abc\" /* abc */ abc\r\n#if 0\r\nabc\r\n#endif\r\nabc", true },
		{ "cpp-many", ManyLines(280, true), true },
	};
	std::vector<Case> cases = Cases();
	cases.push_back({ "open-comment", u"/*", u"", 0 });
	cases.push_back({ "close-comment", u"*/", u"", 0 });
	cases.push_back({ "make-comment", u"abc", u"/*", 0 });
	cases.push_back({ "make-close", u"abc", u"*/", 0 });
	cases.push_back({ "make-line-comment", u"abc", u"//", 0 });
	cases.push_back({ "quote", u"\"", u"", 0 });
	cases.push_back({ "re-open-comment", u"/\\*", u"", 4 });
	cases.push_back({ "re-make-comment", u"^(\\d+)", u"/*$1", 4 });
	const Variant variants[] = { kVariants[0], kVariants[1] };
	for (const Variant& v : variants) {
		Apply(v);
		for (const DocSpec& d : docs) {
			for (const Case& c : cases) Compare(v, d, c);
		}
	}
	EXPECT_LT(m_cases / 2, m_fastCases);
	std::printf("cases %d, replaced %lld, without layout %lld (in %d cases)\n", m_cases, m_replaced, m_fastTotal, m_fastCases);
}

/*!
	1.0.2（卡死测试）：とても長い行では、行の中の一致をまとめて 1 回で置き換える。どの行も「とても長い」ことにして、1 つずつ置き換えたときと
	比べる。取り消しバッファの中身だけは違う（1 行が 1 つの置換になる）。取り消した後・やり直した後は同じ
*/
TEST_F(MacReplaceFastTest, SameResultWhenALineIsReplacedAtOnce)
{
	m_compareUndoBuffer = false;
	Document::SetLongLineForTest(1);
	std::vector<Text> withoutEol = kLines;
	withoutEol.back() += u" abc";	// 改行のない最後の行に 2 つ
	const DocSpec docs[] = {
		{ "mixed", Join(withoutEol) },
		{ "mixed-diff", Join(kLines), false, false, u"abc def abc\r\nchanged\r\n\r\nlast abc" },
		{ "many", ManyLines(150, false) },
		{ "cpp", ManyLines(60, true), true },
	};
	for (const Variant& v : kVariants) {
		Apply(v);
		for (const DocSpec& d : docs) {
			for (const Case& c : Cases()) {
				if ((c.flags & (1 | 4)) != 0) continue;		// 単語単位・正規表現は 1 つずつ
				if (0 < c.cancelAt) continue;				// 中止するかは、まとめた後に聞く（下のテスト）
				Compare(v, d, c);
			}
		}
	}
	EXPECT_LT(m_fastTotal * 3 / 2, m_replaced) << "まとめて置き換えた";
	std::printf("cases %d, replaced %lld in %lld edits\n", m_cases, m_replaced, m_fastTotal);
}

//! とても長い行をまとめて置き換える途中の中止：そこまでの分だけ置き換える
TEST_F(MacReplaceFastTest, CancelWhileReplacingALongLine)
{
	Apply(kVariants[0]);
	Text text;
	for (int i = 0; i < 5000; ++i) text += u"abc,";
	const auto doc = Make(kVariants[0], text);
	ReplaceOptions options;
	options.progress = [](std::int32_t count, std::int32_t, std::int32_t) { return count < 2000; };
	const ReplaceResult r = doc->ReplaceAll(u"abc", u"x", options, SearchView{});
	EXPECT_TRUE(r.canceled);
	EXPECT_EQ(2048, r.count);	// 1024 個ごとに聞く
	EXPECT_EQ(Text(u"x,x,abc,"), doc->GetText().substr(2 * 2046, 8));
	EXPECT_EQ((Position{ 0, 2 * 2048 - 1 }), r.view.caret);	// 最後に置換した文字列の右
	ASSERT_EQ(Result::Ok, doc->Undo());
	EXPECT_EQ(text, doc->GetText());
}

/*!
	1.0.2（卡死测试）：選択範囲と貼り付けの置換（原版のレイアウト位置での処理をまねたもの）は、同じ結果になると分かるところまで、
	行のデータだけ書き換える処理に任せる。任せないとき（Slow）と何も違わないことを、いろいろな範囲で確かめる。
	時間がかかるので、折り返し方（kVariants の番号）と、1 行をまとめて置き換えるかどうかで分けて、同時に動かす
*/
class MacReplaceRangesTest : public MacReplaceFastTest, public ::testing::WithParamInterface<std::tuple<int, int>> {};

TEST_P(MacReplaceRangesTest, SameResultInRangesAndPastes)
{
	const Variant& v = kVariants[std::get<0>(GetParam())];
	const int longLine = std::get<1>(GetParam());
	const DocSpec docs[] = {
		{ "mixed", Join(kLines) },
		{ "many", ManyLines(70, false) },
		{ "cpp", ManyLines(28, true), true },
	};
	const std::optional<Range> ranges[] = {
		std::nullopt,
		Range{ { 0, 0 }, { 99999, 0 } },	// 全部
		Range{ { 0, 4 }, { 0, 9 } },		// 1 行の途中
		Range{ { 1, 0 }, { 4, 0 } },		// 行頭まで
		Range{ { 1, 2 }, { 7, 40 } },		// 長い行の途中まで
		Range{ { 7, 26 }, { 7, 60 } },		// 折り返した行の途中
		Range{ { 3, 1 }, { 3, 12 } },
		Range{ { 4, 6 }, { 5, 7 } },
	};
	m_compareUndoBuffer = false;	// CRLF の後ろまでの置換の範囲を、原版の処理は CR と LF の間までと記録する。取り消し・やり直しの結果は同じ
	Document::SetLongLineForTest(longLine);	// 1：どの行も、まとめて置き換える
	Apply(v);
	for (const DocSpec& d : docs) {
		if (&d != &docs[0] && v.columnSpace == 0 && v.columns == 16) continue;
		for (const Case& c : Cases()) {
			if ((c.flags & 0x310) != 0 || (longLine && ((c.flags & (1 | 4)) != 0 || 0 < c.cancelAt))) continue;
			for (const auto& range : ranges) {
				for (const bool paste : { false, true }) {
					if (!range && !paste) continue;		// ファイル全体は ReplaceAll（上のテスト）
					const std::string label = std::string(v.name) + " / " + d.name + " / " + c.name + (paste ? " / paste" : "")
						+ (range ? " / " + Pos(range->from) + "-" + Pos(range->to) : "") + (longLine ? " / line at once" : "");
					const Outcome slow = RunLayout(Document::ReplaceAllPath::Slow, v, d, c, range, paste);
					const auto path = m_cases % 3 ? Document::ReplaceAllPath::Fast : Document::ReplaceAllPath::Auto;	// Auto の途中の切り替えは、下のテスト
					const Outcome o = RunLayout(path, v, d, c, range, paste);
					ExpectSame(slow, o, label);
					++m_cases;
					m_replaced += slow.count;
					m_fastTotal += o.fastCount;
					m_fastCases += o.fastCount > 0 ? 1 : 0;
					if (HasFailure()) return;	// 1 つ見つかれば十分（たくさんあるので、出力が長くなりすぎる）
				}
			}
		}
	}
	EXPECT_LT(m_cases / 4, m_fastCases);
	std::printf("cases %d, replaced %lld, edits without layout %lld (in %d cases)\n", m_cases, m_replaced, m_fastTotal, m_fastCases);
}
INSTANTIATE_TEST_SUITE_P(, MacReplaceRangesTest, ::testing::Combine(::testing::Range(0, static_cast<int>(std::size(kVariants))), ::testing::Values(0, 1)));

/*!
	1.0.2（卡死测试）：選択範囲の置換と、行が長くなる置換の取り消し・やり直しは、1 つずつレイアウトも直した分が全体のレイアウト 1 回分になった
	ところで切り替える（先にある一致は数えない）。どこで切り替わっても、最後まで 1 つずつのときと何も違わない
*/
TEST_F(MacReplaceFastTest, SameResultWhenSwitchingInTheMiddle)
{
	const std::vector<std::string> names = {
		"plain", "plain-delete", "plain-newline", "plain-two-newlines", "plain-make-pair", "re", "re-line-head", "re-line-end", "re-eol-to-lf",
		"re-join-lines", "re-join-any", "re-delete-lines", "re-split", "re-alt-end", "rec", "rec-join-lines", "rec-lookahead", "rec-split", "cancel-400",
	};
	Text longLine;	// 長い行は 1 つ直すのにも時間がかかるので、置換が少なくても途中で切り替わる（取り消し・やり直しも）
	for (int i = 0; i < 40; ++i) longLine += Text(130, u'-') + u"\t\u3042\u3044\u3046\U0001F600 abc";
	longLine += u"\r\n";
	const DocSpec docs[] = {
		{ "many", ManyLines(1100, false) },
		{ "cpp", ManyLines(400, true), true },
		{ "many-long", longLine + ManyLines(1100, false) },
		{ "cpp-long", longLine + ManyLines(400, true), true },
	};
	const std::vector<Range> ranges = { { { 10, 2 }, { 390, 3 } }, { { 5, 0 }, { 95, 0 } } }, longRanges = { { { 0, 5 }, { 4, 0 } } };
	m_compareUndoBuffer = false;	// CRLF の後ろまでの置換の範囲の書き方だけが違う（上のテストと同じ）
	int nReplace = 0, nUndo = 0, nRedo = 0;	// 途中で切り替わった数
	for (const Variant& v : { kVariants[0], kVariants[2] }) {
		Apply(v);
		for (const DocSpec& d : docs) {
			for (const Case& c : Cases()) {
				if (std::find(names.begin(), names.end(), c.name) == names.end()) continue;
				for (const Range& range : std::strstr(d.name, "long") ? longRanges : ranges) {
					const std::string label = std::string(v.name) + " / " + d.name + " / " + c.name + " / " + Pos(range.to);
					const Outcome slow = RunLayout(Document::ReplaceAllPath::Slow, v, d, c, range, false);
					const Outcome fast = RunLayout(Document::ReplaceAllPath::Fast, v, d, c, range, false);	// 全部を、レイアウトを直さずに
					const Outcome o = RunLayout(Document::ReplaceAllPath::Auto, v, d, c, range, false);
					ExpectSame(slow, fast, label + " (fast)");
					ExpectSame(slow, o, label);
					EXPECT_LT(0, slow.count) << label;
					EXPECT_EQ(0, slow.undoFastCount + slow.redoFastCount) << label;
					++m_cases;
					const auto inTheMiddle = [](int n, int all) { return 0 < n && n < all ? 1 : 0; };	// 一度の編集で一致をいくつも置き換えることもあるので、一致の数とは比べない
					nReplace += inTheMiddle(o.fastCount, fast.fastCount);
					nUndo += inTheMiddle(o.undoFastCount, fast.undoFastCount);
					nRedo += inTheMiddle(o.redoFastCount, fast.redoFastCount);
				}
			}
		}
	}
	std::printf("cases %d, switched in the middle: replace %d, undo %d, redo %d\n", m_cases, nReplace, nUndo, nRedo);
	EXPECT_EQ(static_cast<int>(names.size()) * 12, m_cases);
	EXPECT_LT(m_cases / 3, nReplace);
	EXPECT_LT(30, nUndo);
	EXPECT_LT(30, nRedo);
}

// Auto の決め方：少なければ 1 つずつ、多いと分かったら切り替える。どの場合も結果は同じ（上のテスト）
TEST_F(MacReplaceFastTest, AutoSwitchesOnlyWhenWorthIt)
{
	Apply(kVariants[0]);
	const DocSpec many{ "many", ManyLines(1100, false) };
	const DocSpec cpp{ "cpp", ManyLines(1100, true), true };
	const DocSpec tiny{ "tiny", u"abc abc\r\nabc" };
	const auto run = [&](const DocSpec& d, const Case& c) { return Run(Document::ReplaceAllPath::Auto, kVariants[0], d, c); };

	// 一致が少ない（全体のレイアウト 1 回のほうが高い）：最後まで 1 つずつ
	Outcome o = run(many, { "few", u"[12] abc", u"x", 4 });	// 10 行に 1 つより少ない
	EXPECT_LT(50, o.count);
	EXPECT_GT(110, o.count);
	EXPECT_EQ(0, o.fastCount);
	o = run(many, { "one", u"last abc", u"x", 0 });
	EXPECT_EQ(1, o.count);
	EXPECT_EQ(0, o.fastCount);
	// 一致が多い：50 個置換したところで先を数えて、残りはレイアウトを直さない
	o = run(many, { "many", u"abc", u"x", 0 });
	EXPECT_LT(2000, o.count);
	EXPECT_EQ(o.count - 50, o.fastCount);
	// 行をまたぐ色分けのある種類は全体のレイアウトが高いので、もっと多くないと切り替えない
	o = run(cpp, { "cpp-few", u"last abc", u"x", 0 });
	EXPECT_EQ(0, o.fastCount);
	o = run(cpp, { "cpp-some", u"no match", u"x", 0 });	// テキストの種類なら切り替える数（下の many-some）
	EXPECT_EQ(157, o.count);
	EXPECT_EQ(0, o.fastCount);
	o = run(many, { "many-some", u"\tabc", u"x", 0 });
	// 50 個のところで数えた残り（107）は釣り合う数（1101 行 ÷ 10 = 110）より少ないので続け、110 個置換したところで切り替える
	EXPECT_EQ(157, o.count);
	EXPECT_EQ(157 - 110, o.fastCount);
	o = run(cpp, { "cpp-many", u"abc", u"x", 0 });
	EXPECT_EQ(o.count - 50, o.fastCount);
	// 行の少ない文書（全体のレイアウトが安い）：最初から
	o = run(tiny, { "tiny", u"abc", u"x", 0 });
	EXPECT_EQ(3, o.count);
	EXPECT_EQ(3, o.fastCount);
	// 中止したところまでで同じ
	o = run(many, { "cancel", u"abc", u"x", 0, 200 });
	EXPECT_EQ(200, o.count);
	EXPECT_EQ(150, o.fastCount);
	// 選択範囲の置換はレイアウトを直す進め方のまま（原版と同じ）
	o = run(many, { "selection", u"abc", u"x", 0x10 });
	EXPECT_EQ(0, o.fastCount);
	// 画面の選択範囲の置換：後ろにどれだけ一致があっても、選んだ分が少なければ 1 つずつ。多ければ、1 つずつの分が全体の 1 回分になってから切り替える
	const auto inRange = [&](std::int32_t lines) { return RunLayout(Document::ReplaceAllPath::Auto, kVariants[0], many, { "range", u"abc", u"x", 0 }, Range{ { 0, 0 }, { lines, 0 } }, false); };
	o = inRange(30);
	EXPECT_LT(60, o.count);
	EXPECT_GT(110, o.count);
	EXPECT_EQ(0, o.fastCount);
	o = inRange(900);
	EXPECT_LT(1500, o.count);
	EXPECT_EQ(o.count - 110, o.fastCount);
	// 行は少なくても長い行がある文書：全体の 1 回分は文字の数でも数える
	const DocSpec longLine{ "long", ManyLines(8, false) + Text(200000, u'x') + u"\r\n" };
	o = RunLayout(Document::ReplaceAllPath::Auto, kVariants[0], longLine, { "range", u"b", u"y", 0 }, Range{ { 0, 0 }, { 7, 0 } }, false);
	EXPECT_LT(4, o.count);
	EXPECT_EQ(0, o.fastCount);
	// 置換後の位置がレイアウトを見ないと分からない所（サロゲートペアができる）に来たら、そこでレイアウトを作り直して 1 つずつに戻る
	o = Run(Document::ReplaceAllPath::Fast, kVariants[0], { "pair", u"a b c d \xDE00 e f g" }, { "make-pair", u" ", Text(1, char16_t(0xD83D)), 0 });
	EXPECT_EQ(7, o.count);
	EXPECT_EQ(4, o.fastCount);
}

// 1.0.2：取り消し・やり直しも、置換が多ければレイアウトを最後に 1 回だけ作り直す（結果が同じことは上のテストの afterUndo・afterRedo）
TEST_F(MacReplaceFastTest, UndoAndRedoOfManyReplacesSkipTheLayout)
{
	Apply(kVariants[0]);
	const auto doc = Make(kVariants[0], ManyLines(1100, false));
	const Text before = doc->GetText();
	const ReplaceResult r = doc->ReplaceAll(u"abc", u"xy", ReplaceOptions{}, SearchView{});
	ASSERT_LT(2000, r.count);
	const Text after = doc->GetText();
	ASSERT_EQ(Result::Ok, doc->Undo());
	EXPECT_EQ(r.count, doc->LastBulkReplaceCountForTest());
	EXPECT_EQ(before, doc->GetText());
	ASSERT_EQ(Result::Ok, doc->Redo());
	EXPECT_EQ(r.count, doc->LastBulkReplaceCountForTest());
	EXPECT_EQ(after, doc->GetText());
	// 1 回の小さい編集の取り消しは、いつもどおりその行だけ直す
	ASSERT_EQ(Result::Ok, doc->Replace(Range{ Position{ 3, 0 }, Position{ 3, 1 } }, u"q"));
	ASSERT_EQ(Result::Ok, doc->Undo());
	EXPECT_EQ(0, doc->LastBulkReplaceCountForTest());
}

// 1.0.2：文書の大部分を入れ替える 1 回の置換（全文の変換・ソート・大きな貼り付け等）とその取り消し・やり直し：
// その行だけ直すときと、全体のレイアウトを作り直すときで、何も違わない
TEST_F(MacReplaceFastTest, SameResultOnOneBigReplace)
{
	std::mt19937 rng(20261222);
	const auto pick = [&rng](int n) { return static_cast<int>(rng() % static_cast<unsigned>(n)); };
	std::vector<Text> pieces = kLines;
	for (const Text& t : { Text(u"a"), Text(u"\r"), Text(u"\n"), Text(u"/*"), Text(u"*/ x\r\n"), Text(u"\t\t"), Text(u"\xDE00") }) pieces.push_back(t);
	int nBulk = 0;
	for (int i = 0; i < 400; ++i) {
		const Variant& v = kVariants[pick(static_cast<int>(std::size(kVariants)))];
		Apply(v);
		const bool cpp = pick(4) == 0;
		const auto random = [&](int n) {
			Text t;
			for (int k = 0; k < n; ++k) t += pieces[pick(static_cast<int>(pieces.size()))];
			return t;
		};
		const Text text = random(1 + pick(i % 20 == 0 ? 1500 : 30));
		const Text insert = random(pick(i % 20 == 0 ? 1500 : 30));
		const unsigned a = rng(), b = rng(), c = rng(), e = rng();
		const auto run = [&](bool bulk) {
			Document::SetBulkReplaceMinLinesForTest(INT32_MAX);
			auto doc = Document::Create();
			EXPECT_EQ(Result::Ok, doc->Replace(Range{ Position{}, doc->EndPosition() }, text));
			if (cpp) EXPECT_TRUE(doc->ChangeTypeTemporarily(TypeIndexOfExtension(u"cpp")));
			doc->SetWrap(v.wrap, v.columns);
			for (std::int32_t k = 0; k < doc->LineCount(); k += 3) doc->SetBookmark(k, true);
			const auto position = [&](unsigned y, unsigned x) {
				const std::int32_t line = static_cast<std::int32_t>(y % static_cast<unsigned>(std::max(1, doc->LineCount())));
				const std::int32_t length = static_cast<std::int32_t>(doc->GetLine(line).size());
				return Position{ line, static_cast<std::int32_t>(x % static_cast<unsigned>(length + 1)) };
			};
			// 半分は文書の全部、半分は途中の範囲
			Range range{ Position{}, doc->EndPosition() };
			if (a % 2) {
				range = Range{ position(a / 2, b), position(c, e) };
				if (range.to < range.from) std::swap(range.from, range.to);
			}
			Document::SetBulkReplaceMinLinesForTest(bulk ? 0 : INT32_MAX);
			std::string s;
			Position caret;
			const Result result = doc->Replace(range, insert);
			s += "result " + std::to_string(static_cast<int>(result)) + "\n" + Snapshot(*doc, Position{});
			if (result == Result::Ok) {
				if (!bulk) EXPECT_EQ(0, doc->LastBulkReplaceCountForTest());
				if (bulk && doc->LastBulkReplaceCountForTest() > 0) ++nBulk;
				EXPECT_EQ(Result::Ok, doc->Undo(&caret));
				s += "\nundo\n" + Snapshot(*doc, caret);
				EXPECT_EQ(Result::Ok, doc->Redo(&caret));
				s += "\nredo\n" + Snapshot(*doc, caret);
			}
			const Position end = doc->AppendWithoutUndo(insert);
			s += "\nappend\n" + Snapshot(*doc, end);
			return s;
		};
		const std::string slow = run(false), fast = run(true);
		ASSERT_EQ(slow, fast) << i << " " << v.name << " cpp " << cpp << "\ntext: " << ShowOneLine(text) << "\ninsert: " << ShowOneLine(insert);
	}
	EXPECT_LT(200, nBulk);
	std::printf("bulk %d\n", nBulk);
}

// 1.0.2：いつ全体のレイアウトを作り直すか
TEST_F(MacReplaceFastTest, OneBigReplaceUsesBulkOnlyWhenWorthIt)
{
	Apply(kVariants[0]);
	const Text big = ManyLines(6000, false);
	auto doc = Document::Create();
	EXPECT_EQ(Position({ 5999 + 1, 8 }), doc->AppendWithoutUndo(big));
	EXPECT_EQ(1, doc->LastBulkReplaceCountForTest());	// 大きな追加（Grep の結果等）
	// 5000 行より少ない：いつもどおり
	auto small = Document::Create();
	small->AppendWithoutUndo(ManyLines(1100, false));
	EXPECT_EQ(0, small->LastBulkReplaceCountForTest());
	// 行をまたぐ色分けのある種類：全体のレイアウトが 1 つのスレッドなので、いつもどおり
	auto cpp = Document::Create();
	EXPECT_TRUE(cpp->ChangeTypeTemporarily(TypeIndexOfExtension(u"cpp")));
	cpp->AppendWithoutUndo(big);
	EXPECT_EQ(0, cpp->LastBulkReplaceCountForTest());
}

// 1.0.2：選んだ行のインデントを足す・消す、改行コードをそろえて保存する：1 行ずつ直すときと、レイアウトを最後に 1 回だけ作り直すときで、何も違わない
TEST_F(MacReplaceFastTest, SameResultOnLineEdits)
{
	std::mt19937 rng(20261226);
	const auto pick = [&rng](int n) { return static_cast<int>(rng() % static_cast<unsigned>(n)); };
	const Text pieces[] = { u"\t", u"\t", u" ", u"  ", u"    ", u"        ", u"a", u"bc", u"、", u"日本", u"。", u"\U0001F600", u"\u200B", u"\u0301", u"葛\U000E0100",
		u"\U000E0100", u"\xD83D", u"\xDE00", u"ｱ", u"(", u")", u"long word here", u",", u"/*", u"*/", u"//", u"\"", u"\u3000" };
	const Text eols[] = { u"\r\n", u"\r\n", u"\n", u"\r", u"\n\n", u"" };
	const auto file = (std::filesystem::temp_directory_path() / "sakura-line-edits-test.txt").string();
	int nBulk = 0, nChanged = 0;
	for (int i = 0; i < 500; ++i) {
		const Variant& v = kVariants[pick(static_cast<int>(std::size(kVariants)))];
		Apply(v);
		const bool cpp = pick(4) == 0;
		Text text;
		for (int n = 1 + pick(i % 20 == 0 ? 1500 : 120); 0 < n; --n) {
			for (int k = pick(6); 0 < k; --k) text += pieces[pick(static_cast<int>(std::size(pieces)))];
			text += eols[pick(static_cast<int>(std::size(eols)))];
		}
		const int op = pick(7);
		const bool all = pick(3) == 0;
		const unsigned a = rng(), b = rng();
		int nBulkCount = 0;
		const auto run = [&](Document::ReplaceAllPath path) {
			auto doc = Document::Create();
			EXPECT_EQ(Result::Ok, doc->Replace(Range{ Position{}, doc->EndPosition() }, text));
			if (cpp) EXPECT_TRUE(doc->ChangeTypeTemporarily(TypeIndexOfExtension(u"cpp")));
			doc->SetWrap(v.wrap, v.columns);
			for (std::int32_t k = 0; k < doc->LineCount(); k += 3) doc->SetBookmark(k, true);
			const std::string before = Snapshot(*doc, Position{});
			const unsigned nRows = static_cast<unsigned>(doc->LayoutLineCount()) + 1;
			std::int32_t top = all ? 0 : static_cast<std::int32_t>(a % nRows), bottom = all ? static_cast<std::int32_t>(nRows) : static_cast<std::int32_t>(b % nRows);
			if (bottom < top) std::swap(top, bottom);
			Document::SetReplaceAllPathForTest(path);
			std::string s;
			switch (op) {
			case 0: s = std::to_string(doc->UnindentLines(top, bottom, u'\t')); break;
			case 1: s = std::to_string(doc->UnindentLines(top, bottom, u' ')); break;
			case 2: s = std::to_string(doc->IndentLines(top, bottom, u"\t")); break;
			case 3: s = std::to_string(doc->IndentLines(top, bottom, u"    ")); break;
			case 4: s = std::to_string(doc->IndentLines(top, bottom, u"\u3000")); break;
			default: {
				SaveOptions options;
				options.eol = static_cast<Eol>(1 + static_cast<int>(a % 6));
				options.encoding = encoding::UTF16LE;
				s = std::to_string(static_cast<int>(doc->SaveAs(Text(file.begin(), file.end()), options)));
				break;
			}
			}
			const std::string after = Snapshot(*doc, Position{});
			nBulkCount = after == before ? 0 : doc->LastBulkReplaceCountForTest();
			if (path == Document::ReplaceAllPath::Slow) nChanged += after == before ? 0 : 1;
			s += "\n" + after;
			Position caret;
			if (doc->CanUndo()) EXPECT_EQ(Result::Ok, doc->Undo(&caret));
			s += "\nundo\n" + Snapshot(*doc, caret);
			if (doc->CanRedo()) EXPECT_EQ(Result::Ok, doc->Redo(&caret));
			return s + "\nredo\n" + Snapshot(*doc, caret);
		};
		const std::string slow = run(Document::ReplaceAllPath::Slow);
		EXPECT_EQ(0, nBulkCount);
		const std::string fast = run(Document::ReplaceAllPath::Fast);
		if (0 < nBulkCount) ++nBulk;
		ASSERT_EQ(slow, fast) << i << " " << v.name << " op " << op << " cpp " << cpp << "\ntext: " << ShowOneLine(text);
		ASSERT_EQ(slow, run(Document::ReplaceAllPath::Auto)) << i << " " << v.name << " op " << op << " cpp " << cpp << " (auto)\ntext: " << ShowOneLine(text);
	}
	std::filesystem::remove(file);
	EXPECT_LT(300, nChanged);
	EXPECT_LT(200, nBulk);
	std::printf("changed %d, bulk %d\n", nChanged, nBulk);
}

// 1.0.2：行ごとの編集は、直す行が多いときだけ、レイアウトを最後に 1 回作り直す
TEST_F(MacReplaceFastTest, LineEditsSkipTheLayoutOnlyWhenWorthIt)
{
	Apply(kVariants[0]);
	const Text text = ManyLines(1100, false);
	const auto file = (std::filesystem::temp_directory_path() / "sakura-line-edits-test.txt").string();
	auto doc = Make(kVariants[0], text);
	const std::int32_t nLines = doc->LineCount();
	ASSERT_EQ(1101, nLines);
	EXPECT_EQ(nLines, doc->IndentLines(0, nLines, u"\t"));
	EXPECT_EQ(nLines, doc->LastBulkReplaceCountForTest());
	EXPECT_EQ(nLines, doc->UnindentLines(0, nLines, u'\t'));
	EXPECT_EQ(nLines, doc->LastBulkReplaceCountForTest());
	EXPECT_EQ(text, doc->GetText());
	// 改行コードをそろえて保存：CRLF でない行（7 行に 2 つ）だけ直す
	SaveOptions options;
	options.eol = Eol::CRLF;
	ASSERT_EQ(Result::Ok, doc->SaveAs(Text(file.begin(), file.end()), options));
	EXPECT_EQ(157 + 157, doc->LastBulkReplaceCountForTest());
	std::filesystem::remove(file);

	const auto count = [&](std::int32_t bottom, const Text& indent) {
		auto fresh = Make(kVariants[0], text);
		fresh->IndentLines(0, bottom, indent);
		EXPECT_NE(text, fresh->GetText());
		return fresh->LastBulkReplaceCountForTest();
	};
	EXPECT_EQ(0, count(40, u"\t"));			// 少ない
	EXPECT_EQ(0, count(100, u"\t"));		// 文書の行の 10 分の 1 より少ない
	EXPECT_EQ(200, count(200, u"\t"));
}

// 1.0.2：TAB の直後に異体字セレクタがある行の改行を直しても壊れない
// （前は、レイアウト位置を通した改行の終わりが改行の始めより前に戻って、長さが負の範囲を消し、メモリーを壊していた）
TEST_F(MacReplaceFastTest, EolOfLineWithTabAndVariationSelector)
{
	const auto file = (std::filesystem::temp_directory_path() / "sakura-line-edits-test.txt").string();
	const Text line = u"\t\U000E0100//";
	const Text before = line + u"\r\n" + line + u"\r" + line + u"\r\nnext";
	for (const Variant& v : kVariants) {
		Apply(v);
		for (const auto path : { Document::ReplaceAllPath::Slow, Document::ReplaceAllPath::Fast, Document::ReplaceAllPath::Auto }) {
			const auto doc = Make(v, before);
			Document::SetReplaceAllPathForTest(path);
			SaveOptions options;
			options.eol = Eol::LF;
			options.encoding = encoding::UTF8;
			ASSERT_EQ(Result::Ok, doc->SaveAs(Text(file.begin(), file.end()), options));
			EXPECT_EQ(line + u"\n" + line + u"\n" + line + u"\nnext", doc->GetText()) << v.name;
			EXPECT_EQ(4, doc->LineCount()) << v.name;
			ASSERT_EQ(Result::Ok, doc->Undo());
			EXPECT_EQ(before, doc->GetText()) << v.name;
		}
	}
	std::filesystem::remove(file);
}

// 1.0.2：行は少なくても長い行がある文書：短い行だけ直した編集の取り消しで、全体のレイアウトを作り直さない
TEST_F(MacReplaceFastTest, LongLinesKeepTheLocalLayout)
{
	Apply(kVariants[0]);
	Text text;
	for (int i = 0; i < 60; ++i) text += u"short\r\n";
	for (int i = 0; i < 20; ++i) text += Text(20000, u'x') + u"\r\n";
	const auto doc = Make(kVariants[0], text);
	EXPECT_EQ(60, doc->IndentLines(0, 60, u"\t"));
	ASSERT_EQ(Result::Ok, doc->Undo());
	EXPECT_EQ(0, doc->LastBulkReplaceCountForTest());
	EXPECT_EQ(text, doc->GetText());
	// 短い行を 5000 行足しても、残りの行の文字のほうがずっと多ければその行だけ
	Text many;
	for (int i = 0; i < 6000; ++i) many += u"s\n";
	doc->AppendWithoutUndo(many);
	EXPECT_EQ(0, doc->LastBulkReplaceCountForTest());
}

// でたらめな文書・検索文字列・置換後・選択肢（種は固定）でも同じ
TEST_F(MacReplaceFastTest, SameResultOnRandomInputs)
{
	// SAKURA_REPLACE_RANDOM="種 回数" でもっとたくさん試せる
	unsigned seed = 20261213;
	int nRounds = 600;
	if (const char* env = getenv("SAKURA_REPLACE_RANDOM")) std::sscanf(env, "%u %d", &seed, &nRounds);
	std::mt19937 rng(seed);
	const auto pick = [&rng](int n) { return static_cast<int>(rng() % static_cast<unsigned>(n)); };
	// 文書の部品：半角・空白・TAB・全角・サロゲートペア（上位・下位を別々にも）・異体字セレクタ・結合文字・改行いろいろ
	const std::vector<Text> atoms = {
		u"a", u"a", u"b", u"b", u"c", u"ab", u"abc", u" ", u" ", u"\t", u"あ", u"ｱ", u"\U0001F600", Text(1, char16_t(0xD83D)),
		Text(1, char16_t(0xDE00)), u"葛\U000E0100", u"́", u"​", u",", u"\r\n", u"\r\n", u"\n", u"\r", u"/*", u"*/",
	};
	const std::vector<Text> plainKeys = { u"a", u"b", u"ab", u"abc", u" ", u"a ", u"\t", u"あ", u"\U0001F600", Text(1, char16_t(0xD83D)),
		Text(1, char16_t(0xDE00)), u"葛", u"c", u",", u"/*" };
	const std::vector<Text> regexKeys = { u"a", u"a+", u"[ab]", u"^", u"$", u"^a", u"b$", u"\\r\\n", u"\\n", u"\\r", u"[\\r\\n]+", u"a*",
		u"(a)(b)?", u".", u"\\s", u"^.*$", u"(?=b)", u"\\t", u"b|$", u"^$", u"a\\r?\\n", u"\\x{1F600}" };
	const std::vector<Text> plainReps = { u"", u"X", u"aa", u"a", u"\r\n", u"\n", u"x\r\ny", u"\U0001F600", Text(1, char16_t(0xD83D)),
		Text(1, char16_t(0xDE00)), u"́", u"\U000E0100", u"\t", u" ", u"\r" };
	const std::vector<Text> regexReps = { u"", u"X", u"$&$&", u"[$1]", u"\\r\\n", u"\\n", u"$1\\r\\n$2", u"a", u"\\t", u"-" };
	const std::uint32_t targets[] = { 0, 0, 0, 0x100, 0x200, 0x300 };
	std::vector<std::string> names;
	names.reserve(nRounds);
	for (int i = 0; i < nRounds; ++i) {
		Text text;
		const int nAtoms = 1 + pick(i % 5 == 0 ? 400 : 60);
		for (int k = 0; k < nAtoms; ++k) text += atoms[pick(static_cast<int>(atoms.size()))];
		const bool regex = pick(2) == 0;
		Case c{};
		names.push_back("random-" + std::to_string(i));
		c.name = names.back().c_str();
		c.key = regex ? regexKeys[pick(static_cast<int>(regexKeys.size()))] : plainKeys[pick(static_cast<int>(plainKeys.size()))];
		c.rep = regex ? regexReps[pick(static_cast<int>(regexReps.size()))] : plainReps[pick(static_cast<int>(plainReps.size()))];
		c.flags = targets[pick(6)] | (regex ? 4u : 0u) | (pick(3) == 0 ? 8u : 0u) | (pick(4) == 0 ? 2u : 0u) | (pick(6) == 0 ? 1u : 0u);
		if (pick(8) == 0) c.cancelAt = pick(6);
		const Variant& v = kVariants[pick(static_cast<int>(std::size(kVariants)))];
		Apply(v);
		const DocSpec doc{ "random", text, pick(4) == 0 };
		const Outcome o = Compare(v, doc, c);
		if (HasFailure()) {
			std::printf("random %d: key \"%s\" rep \"%s\" flags %x cancel %d cpp %d\ntext: %s\n", i, Show(c.key).c_str(), Show(c.rep).c_str(),
						c.flags, c.cancelAt, doc.cpp ? 1 : 0, ShowOneLine(text).c_str());
			break;
		}
	}
	EXPECT_EQ(nRounds, m_cases);
	EXPECT_LT(nRounds / 4, m_fastCases);
	std::printf("cases %d, replaced %lld, without layout %lld (in %d cases)\n", m_cases, m_replaced, m_fastTotal, m_fastCases);
}
