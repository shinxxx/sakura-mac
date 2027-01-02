/*! @file
	@brief Mac 版核心库的对外接口の実装：検索・置換・ジャンプ

	第 110 步（代码整理第 4 轮）で SakuraCore.cpp から分けた。内容はそのまま、場所だけ移した。
	全体の説明は SakuraCore.cpp の先頭、共通で使うものは SakuraCoreImpl.h。
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "StdAfx.h"
#include "SakuraCoreImpl.h"
#include "onig_time_limit.h"

namespace sakura::core {

// ---------------------------------------------------------------------------
// 查找、替换、跳转（第 32 步）
// ---------------------------------------------------------------------------

SearchSettings GetSearchSettings()
{
	const auto& sShare = GetDllShareData();
	const auto& s = sShare.m_Common.m_sSearch;
	SearchSettings r;
	r.options.regularExpression = s.m_sSearchOption.bRegularExp;
	r.options.matchCase = s.m_sSearchOption.bLoHiCase;
	r.options.wholeWord = s.m_sSearchOption.bWordOnly;
	r.notifyNotFound = s.m_bNOTIFYNOTFOUND != FALSE;
	r.autoCloseFind = s.m_bAutoCloseDlgFind != FALSE;
	r.autoCloseReplace = s.m_bAutoCloseDlgReplace != FALSE;
	r.searchAll = s.m_bSearchAll != FALSE;
	r.consecutiveAll = s.m_bConsecutiveAll != FALSE;
	r.selectedArea = s.m_bSelectedArea != FALSE;
	r.caretTextForSearch = s.m_bCaretTextForSearch != FALSE;
	r.inheritKeyOtherView = s.m_bInheritKeyOtherView;
	r.jumpLineNumIsCRLF = sShare.m_bLineNumIsCRLF_ForJump;
	return r;
}

void SetSearchSettings(const SearchSettings& r)
{
	auto& sShare = GetDllShareData();
	auto& s = sShare.m_Common.m_sSearch;
	s.m_sSearchOption = SSearchOption(r.options.regularExpression, r.options.matchCase, r.options.wholeWord);
	s.m_bNOTIFYNOTFOUND = r.notifyNotFound;
	s.m_bAutoCloseDlgFind = r.autoCloseFind;
	s.m_bAutoCloseDlgReplace = r.autoCloseReplace;
	s.m_bSearchAll = r.searchAll;
	s.m_bConsecutiveAll = r.consecutiveAll;
	s.m_bSelectedArea = r.selectedArea;
	s.m_bCaretTextForSearch = r.caretTextForSearch;
	s.m_bInheritKeyOtherView = r.inheritKeyOtherView;
	sShare.m_bLineNumIsCRLF_ForJump = r.jumpLineNumIsCRLF;
}

namespace {

template <class TRecent>
std::vector<Text> RecentTexts()
{
	TRecent recent;
	std::vector<Text> result;
	for (int i = 0; i < recent.GetItemCount(); i++) {
		if (const WCHAR* p = recent.GetItemText(i)) result.emplace_back(p);
	}
	return result;
}

} // namespace

std::vector<Text> SearchKeyHistory() { return RecentTexts<CRecentSearch>(); }
std::vector<Text> ReplaceKeyHistory() { return RecentTexts<CRecentReplace>(); }

void AddSearchKey(const Text& key)
{
	// CDlgFind::GetData：_MAX_PATH 以上の長さは履歴に入れない
	if (key.size() < _MAX_PATH) CSearchKeywordManager().AddToSearchKeyArr(key.c_str());
}

void AddReplaceKey(const Text& key)
{
	if (key.size() < _MAX_PATH) CSearchKeywordManager().AddToReplaceKeyArr(key.c_str());
}

std::int32_t SearchKeySequence() { return GetDllShareData().m_Common.m_sSearch.m_nSearchKeySequence; }
std::int32_t ReplaceKeySequence() { return GetDllShareData().m_Common.m_sSearch.m_nReplaceKeySequence; }

std::optional<Text> RegexpSyntaxError(const Text& pattern, bool matchCase)
{
	// CheckRegexpSyntax（メッセージは界面层が「正規表現の構文に誤りがあります。」と一緒に出す）
	CBregexp cRegexp;
	if (!InitRegexp(nullptr, cRegexp, false)) {
		return Text(u"regular expression library is not available");
	}
	const int nOption = matchCase ? CBregexp::optCaseSensitive : CBregexp::optNothing;
	if (!cRegexp.Compile(pattern.c_str(), nullptr, nOption, false)) {
		return Text(cRegexp.GetLastMessage());
	}
	return std::nullopt;
}

Text RegexpVersion()
{
	CBregexp cRegexp;
	if (!InitRegexp(nullptr, cRegexp, false)) return Text();
	const WCHAR* p = cRegexp.GetVersionW();
	if (!p) return Text();
	// 第 68 步の確認（2026-12-05 shin）：Mac 版には DLL がないので「bregonig.dll Ver.4.20 …」の「.dll」を出さない
	Text version(p);
	for (size_t pos; (pos = version.find(u".dll")) != Text::npos;) version.erase(pos, 4);
	return version;
}

//! 查找文字标记用的条件（每次绘制一行都要用，编译好留着）
struct SearchMarkCache {
	Text key;
	SearchOptions options;
	std::unique_ptr<PreparedPattern> prepared;
	//! 1.0.2：この検索文字列の色付けに使ってよい時間。使い切ったら、検索文字列を変えるまで色を付けない
	sakura_regex_budget time = RegexPaintBudget();
};

namespace {

//! 指向换行符中间或之后的位置改成下一行的开头（与 Document::Impl::NormalizePosition 相同）
Position NormalizeLogic(const CDocLineMgr& lines, const CLogicPoint& pt)
{
	const CDocLine* pLine = lines.GetLine(pt.GetY2());
	if (pLine && pt.GetX2() > pLine->GetLengthWithoutEOL()) {
		return Position{ pt.GetY2() + 1, 0 };
	}
	return FromLogic(pt);
}

//! 一个字的长度（原版 CNativeW::GetSizeOfChar：补充平面的字是 2，其余是 1）
int CharSizeAt(const WCHAR* pLine, int nLen, int nIdx)
{
	return CNativeW::GetSizeOfChar(pLine, nLen, nIdx) == 2 ? 2 : 1;
}

} // namespace

/*!
	Command_SEARCH_NEXT（選択状態のロックなし）を論理位置で行う。
	@param bReplaceAll すべて置換の途中（先頭からの再検索はしない）
	@param pMatch [out] 見つかった範囲（論理位置そのまま。NormalizePosition の前）
*/
static SearchStatus SearchNextLogic(CDocLineMgr& lines, const CSearchStringPattern& pattern, const SearchView& view,
									bool searchAll, bool bReplaceAll, CLogicRange* pMatch)
{
	// 検索開始位置を調整：選択があれば選択の終わりから。長さ０の選択（長さ０の一致）は１文字進める
	bool b0Match = false;
	CLogicPoint ptStart = ToLogic(view.caret);
	if (view.selection) {
		ptStart = ToLogic(view.selection->to);
		b0Match = view.selection->IsEmpty();
	}
	CLogicInt nLineNum = ptStart.GetY2();
	CLogicInt nIdx = ptStart.GetX2();
	if (b0Match) {
		const CDocLine* pDocLine = lines.GetLine(nLineNum);
		const int nLineLen = pDocLine ? pDocLine->GetLengthWithEOL() : 0;
		if (pDocLine && nIdx < nLineLen) {
			nIdx += CLogicInt(CharSizeAt(pDocLine->GetPtr(), nLineLen, nIdx));
		} else {
			++nIdx;	// 念のため行末は別処理
		}
	}
	const CLogicInt nLineNumOld = nLineNum;
	const CLogicInt nIdxOld = nIdx;

	const CRegexTimeLimit limit;	// 1.0.2（卡死测试）
	CSearchAgent agent(&lines);
	if (agent.SearchWord(CLogicPoint(nIdx, nLineNum), SEARCH_FORWARD, pMatch, pattern)) {
		return SearchStatus::Found;
	}
	// 先頭から再検索（すべて置換の実行中は行わない）
	if (searchAll && !bReplaceAll) {
		if (agent.SearchWord(CLogicPoint(0, 0), SEARCH_FORWARD, pMatch, pattern)) {
			// 原版：(nLineNumOld > nLineNum) || (nLineNumOld == nLineNum && nIdxOld > nIdx) で「▼先頭から再検索しました」
			return (0 < nLineNumOld || 0 < nIdxOld) ? SearchStatus::Wrapped : SearchStatus::Found;
		}
	}
	return limit.IsTimedOut() ? SearchStatus::TimedOut : SearchStatus::NotFound;
}

static bool IsFound(SearchStatus status) { return status == SearchStatus::Found || status == SearchStatus::Wrapped; }

//! 見つかった範囲を選択して、カーソルを先頭へ（原版 SetSelectArea、MoveCursor(sRangeA.GetFrom())）
static SearchView SelectMatch(const CDocLineMgr& lines, const CLogicRange& match)
{
	const Range range{ NormalizeLogic(lines, match.GetFrom()), NormalizeLogic(lines, match.GetTo()) };
	return SearchView{ range.from, range };
}

SearchResult Document::SearchNext(const Text& key, const SearchOptions& options, const SearchView& view, bool searchAll)
{
	auto& d = *m_impl;
	SearchResult r;
	// 選択を解除して、カーソルは選択の終わりへ（原版：見つからないときもこの位置）
	r.view = SearchView{ view.selection ? view.selection->to : view.caret, std::nullopt };
	if (key.empty()) return r;
	PreparedPattern prepared(key, options);
	if (!prepared.ok) {
		r.status = SearchStatus::InvalidPattern;
		r.error = prepared.error;
		return r;
	}
	CLogicRange match;
	r.status = SearchNextLogic(d.lines, prepared.pattern, view, searchAll, false, &match);
	if (IsFound(r.status)) {
		r.view = SelectMatch(d.lines, match);
	}
	return r;
}

SearchResult Document::SearchPrev(const Text& key, const SearchOptions& options, const SearchView& view, bool searchAll)
{
	auto& d = *m_impl;
	SearchResult r;
	r.view = SearchView{ view.caret, std::nullopt };	// 選択を解除（カーソルはそのまま）
	if (key.empty()) return r;
	PreparedPattern prepared(key, options);
	if (!prepared.ok) {
		r.status = SearchStatus::InvalidPattern;
		r.error = prepared.error;
		return r;
	}

	CLogicInt nLineNum = CLogicInt(view.caret.line);
	CLogicInt nIdx = CLogicInt(view.caret.column);
	bool bStart = true;
	bool bSkipFirst = false;	// 第 89 步
	if (d.lines.GetLineCount() <= nLineNum) {
		// [EOF] から前検索：１行前の行末（行末の \0 にも一致させるため +1）から
		nLineNum = CLogicInt(d.lines.GetLineCount() - 1);
		const CDocLine* pDocLine = d.lines.GetLine(nLineNum);
		if (!pDocLine) {
			bStart = false;
		} else {
			nIdx = CLogicInt(pDocLine->GetLengthWithEOL() + 1);
		}
	} else if (options.wholeWord && !options.regularExpression) {
		// 第 89 步：単語単位の前検索で、キャレットが改行のある行の行末より右（改行の後ろ）のとき、原版 v2.4.3 の
		// SearchWordBackwardByWord は PrevOrNextWord が改行の位置を返して WhereCurrentWord が単語でないとするので、その行を飛ばして
		// 前の行の行末からさかのぼる（最初の行なら見つからない）
		const CDocLine* pDocLine = d.lines.GetLine(nLineNum);
		if (pDocLine && pDocLine->GetEol().IsValid() && pDocLine->GetLengthWithoutEOL() < nIdx) {
			if (0 < nLineNum) {
				--nLineNum;
				nIdx = d.lines.GetLine(nLineNum)->GetLengthWithoutEOL();
			} else {
				bSkipFirst = true;	// 最初の行：見つからない（末尾から再検索は「折り返した」）
			}
		}
	}
	const CRegexTimeLimit limit;	// 1.0.2（卡死测试）
	CSearchAgent agent(&d.lines);
	CLogicRange match;
	if (bStart && !bSkipFirst && agent.SearchWord(CLogicPoint(nIdx, nLineNum), SEARCH_BACKWARD, &match, prepared.pattern)) {
		r.status = SearchStatus::Found;
	} else if (searchAll) {
		// 末尾から再検索（原版は最終レイアウト行の MAXLINEKETAS から）
		const CLogicInt nLast = CLogicInt(d.lines.GetLineCount() - 1);
		if (0 <= nLast && agent.SearchWord(CLogicPoint(CLogicInt(std::numeric_limits<int>::max() / 2), nLast),
										   SEARCH_BACKWARD, &match, prepared.pattern)) {
			r.status = bStart ? SearchStatus::Wrapped : SearchStatus::Found;
		}
	}
	// 前検索は行の頭から順に探して最後の一致を選ぶので、時間切れなら見つかっていても正しい一致とは限らない
	if (limit.IsTimedOut()) r.status = SearchStatus::TimedOut;
	if (IsFound(r.status)) {
		r.view = SelectMatch(d.lines, match);
	}
	return r;
}

namespace {

//! 正規表現の置換後文字列：選択始点挿入は「置換後$&」、選択終点追加は「$&置換後」（原版 Command_REPLACE）
Text RegexReplacementFor(const Text& replacement, ReplaceTarget target)
{
	switch (target) {
	case ReplaceTarget::InsertBefore: return replacement + u"$&";
	case ReplaceTarget::InsertAfter:  return u"$&" + replacement;
	default:                          return replacement;
	}
}

//! 行削除の範囲：行頭から次の行の行頭まで（最終行に改行がなければ行末まで）
CLogicRange LineRange(const CDocLineMgr& lines, CLogicInt nLine)
{
	CLogicPoint ptTo(CLogicInt(0), nLine + 1);
	if (lines.GetLineCount() <= nLine + 1) {
		const CDocLine* pDocLine = lines.GetLine(nLine);
		if (pDocLine && pDocLine->GetEol().IsNone()) {
			ptTo = CLogicPoint(pDocLine->GetLengthWithEOL(), nLine);
		}
	}
	return CLogicRange(CLogicPoint(CLogicInt(0), nLine), ptTo);
}

} // namespace

ReplaceResult Document::ReplaceNext(const Text& key, const Text& replacement, const ReplaceOptions& options, const SearchView& view)
{
	auto& d = *m_impl;
	// 第 85 步：原版 Command_REPLACE は検索でキャレットを一致の位置（挿入・行削除では置き換える範囲の始め）へ動かしてから置き換えるので、
	// 取り消すと置換した位置に戻る。命令の前のカーソル（SetUndoCaret）は入れない
	const SuppressUndoCaret suppressUndoCaret(d);
	ReplaceResult r;
	// 選択があれば、その先頭にカーソルを移して選択を解除（原版 Command_LEFT）
	const SearchView start{ view.selection ? view.selection->from : view.caret, std::nullopt };
	r.view = start;
	if (key.empty()) return r;
	PreparedPattern prepared(key, options.search);
	if (!prepared.ok) {
		r.status = SearchStatus::InvalidPattern;
		r.error = prepared.error;
		return r;
	}
	const bool bRegularExp = options.search.regularExpression;
	const ReplaceTarget target = options.target;
	const bool bPaste = options.paste && target != ReplaceTarget::DeleteLine;	// 行削除のときは貼り付けない

	CBregexp cRegexp;
	if (bRegularExp && !bPaste && target != ReplaceTarget::DeleteLine) {
		if (!InitRegexp(nullptr, cRegexp, false)) {
			r.status = SearchStatus::InvalidPattern;
			r.error = u"regular expression library is not available";
			return r;
		}
	}

	/* 次を検索 */
	CLogicRange match;
	r.status = SearchNextLogic(d.lines, prepared.pattern, start, options.searchAll, false, &match);
	if (!IsFound(r.status)) return r;
	r.view = SelectMatch(d.lines, match);

	BeginEdit();
	CLogicRange sel = match;						// 置換する範囲（選択範囲）
	if (bPaste || !bRegularExp) sel = d.WholeEol(sel);
	CLogicPoint ptCaret = sel.GetFrom();
	CLogicPoint ptTmp(CLogicInt(0), CLogicInt(0));	// 選択始点挿入のときの、挿入後に進める量
	if (bPaste || !bRegularExp) {
		if (target == ReplaceTarget::InsertBefore) {
			ptTmp = CLogicPoint(sel.GetTo().GetX2() - sel.GetFrom().GetX2(), sel.GetTo().GetY2() - sel.GetFrom().GetY2());
			sel.SetTo(sel.GetFrom());
		} else if (target == ReplaceTarget::InsertAfter) {
			sel.SetTo(ToLogic(d.NormalizePosition(sel.GetTo())));	// 改行の後ろは次の行の行頭
			ptCaret = sel.GetTo();
			sel.SetFrom(sel.GetTo());
		}
	}
	if (target == ReplaceTarget::DeleteLine) {
		sel = LineRange(d.lines, match.GetFrom().GetY2());
	}

	bool bReplaced = true;
	CLogicPoint ptNew = ptCaret;
	if (bPaste) {
		const Text text = GetEditSettings().convertEolOnPaste ? ConvertEolToNewLine(replacement) : replacement;
		ptNew = d.ReplaceWithUndo(sel, text.data(), static_cast<int>(text.size()));
	} else if (target == ReplaceTarget::DeleteLine) {
		ptNew = d.ReplaceWithUndo(sel, nullptr, 0);
	} else if (bRegularExp) {
		// 物理行、物理行長、物理行での検索マッチ位置
		const CLogicInt nLine = sel.GetFrom().GetY2();
		const CDocLine* pcDocLine = d.lines.GetLine(nLine);
		const WCHAR* pLine = pcDocLine->GetPtr();
		const CLogicInt nIdx = sel.GetFrom().GetX2();
		const CLogicInt nLen = pcDocLine->GetLengthWithEOL();
		const Text rep2 = RegexReplacementFor(replacement, target);
		const int nFlag = options.search.matchCase ? CBregexp::optCaseSensitive : CBregexp::optNothing;
		cRegexp.Compile(key.c_str(), rep2.c_str(), nFlag);
		const CRegexTimeLimit limit;	// 1.0.2（卡死测试）
		if (cRegexp.Replace(pLine, nLen, nIdx)) {
			const CLogicInt matchLen = cRegexp.GetMatchLen();
			CLogicInt nIdxTo = nIdx + matchLen;		// 検索文字列の末尾
			if (matchLen == 0) {
				// ０文字マッチの時(無限置換にならないように１文字進める)
				if (nIdxTo < nLen) {
					nIdxTo += CLogicInt(CharSizeAt(pLine, nLen, nIdxTo));
				}
				sel.SetTo(CLogicPoint(nIdxTo, nLine));
			}
			// 行末から検索文字列末尾までの文字数
			CLogicInt colDiff = nLen - nIdxTo;
			// \rを置換するとその後ろの\nが消えてしまう問題の対応：改行にかかっていたら、行全体を置換する
			if (colDiff < pcDocLine->GetEol().GetLen()) {
				colDiff = CLogicInt(0);
				sel.SetTo(CLogicPoint(nLen, nLine));
			}
			const Text replaced(cRegexp.GetString(), cRegexp.GetStringLen() - colDiff);
			ptNew = d.ReplaceWithUndo(sel, replaced.data(), static_cast<int>(replaced.size()));
		} else if (limit.IsTimedOut()) {
			EndEdit();
			r.status = SearchStatus::TimedOut;
			return r;
		} else {
			bReplaced = false;
		}
	} else {
		ptNew = d.ReplaceWithUndo(sel, replacement.data(), static_cast<int>(replacement.size()));
	}
	if (bReplaced) r.count = 1;

	// 挿入後の検索開始位置を調整
	if (target == ReplaceTarget::InsertBefore) {
		ptNew = CLogicPoint(ptNew.GetX2() + ptTmp.GetX2(), ptNew.GetY2() + ptTmp.GetY2());
	}
	const SearchView after{ bReplaced ? d.NormalizePosition(ptNew) : FromLogic(ptCaret), std::nullopt };
	EndEdit();

	/* 次を検索 */
	r.view = after;
	r.next = SearchNextLogic(d.lines, prepared.pattern, after, options.searchAll, false, &match);
	if (IsFound(r.next)) {
		r.view = SelectMatch(d.lines, match);
	}
	return r;
}

// ---------------------------------------------------------------------------
// 性能第 9 步：すべて置換を速くする

namespace {

Document::ReplaceAllPath g_replaceAllPath = Document::ReplaceAllPath::Auto;
std::int32_t g_lastReplaceAllFastCount = 0;

/*!
	全体のレイアウトの作り直し 1 回と釣り合う置換の数：論理行の数 ÷ この数。
	1 つずつレイアウトを直す置換は 1 回およそ 3 µs（位置の変換と、その行のレイアウトのやり直し。行が長いほどかかる）、
	全体のレイアウトは 1 行およそ 0.3 µs（複数のスレッド）。行をまたぐ色分け（ブロックコメント等）のある種類は
	1 つのスレッドで作るので 1 行およそ 1.5 µs
*/
constexpr int kLinesPerReplaceParallel = 10;
constexpr int kLinesPerReplaceSingle = 2;
//! この数だけ置換したら、先を数えて決める（原版はこの数で bFastMode に切り替える）
constexpr int kLookaheadAt = 50;
//! 1.0.2：1 回の置換で入れる行がこれより少なければ、いつもどおりその行だけ直す
constexpr int kBulkReplaceMinLines = 5000;
//! 1.0.2：取り消す置換 1 つにつき、文書の文字がこれより多ければ全体のレイアウトは作り直さない
constexpr int kCharsPerReplace = 2000;
//! 1.0.2（卡死测试）：上の「1 行」の長さ（文字）。長い行のレイアウトには、この長さの行がいくつもあるのと同じだけかかる
constexpr int kCharsPerLine = 50;
std::int32_t g_bulkReplaceMinLines = kBulkReplaceMinLines;
//! 1.0.2（卡死测试）：行がこれより長ければ、行の中の一致をまとめて置き換える（文字）
constexpr int kLongLine = 10000;
std::int32_t g_longLine = kLongLine;

//! pt から後ろの一致を limit 個まで数える（置換はしない。進め方を決めるためだけ）
int CountMatchesAhead(CDocLineMgr& lines, const CSearchStringPattern& pattern, CLogicPoint pt, int limit)
{
	const CRegexTimeLimit timeLimit;	// 1.0.2：時間がかかりすぎたら、そこまでの数で決める
	CSearchAgent agent(&lines);
	int n = 0;
	while (n < limit) {
		CLogicRange match;
		if (!agent.SearchWord(pt, SEARCH_FORWARD, &match, pattern)) break;
		++n;
		pt = match.GetTo();
		if (match.GetFrom() == match.GetTo()) {
			// 長さ０の一致：1 文字進める。行末なら次の行へ
			const CDocLine* pLine = lines.GetLine(pt.GetY2());
			if (!pLine) break;
			if (pt.GetX2() < pLine->GetLengthWithoutEOL()) {
				pt.x += 1;
			} else {
				pt = CLogicPoint(CLogicInt(0), pt.GetY2() + CLogicInt(1));
				if (!lines.GetLine(pt.GetY2())) break;
			}
		}
	}
	return n;
}

/*!
	一致が改行にかかる（CRLF の片方だけになる）ことがあるか。普通の検索の一致は検索文字列と同じ文字の並びなので、
	検索文字列に改行の文字がなければ、改行にはかからない。1.0.2：すべて置換で、一致ごとに行末を調べなくて済む
*/
bool CanMatchEol(const Text& key, bool bRegularExp)
{
	return bRegularExp || std::any_of(key.begin(), key.end(), [](WCHAR c) { return WCODE::IsLineDelimiter(c, true); });
}

} // namespace

void Document::SetRegexTimeLimitForTest(std::int32_t ms)
{
	static const std::uint64_t nDefault = sakura_regex_limit_ns;
	sakura_regex_limit_ns = 0 < ms ? static_cast<std::uint64_t>(ms) * 1000 * 1000 : nDefault;
}

void Document::SetReplaceAllPathForTest(ReplaceAllPath path) { g_replaceAllPath = path; }
void Document::SetBulkReplaceMinLinesForTest(std::int32_t lines) { g_bulkReplaceMinLines = lines; }
void Document::SetLongLineForTest(std::int32_t chars) { g_longLine = 0 < chars ? chars : kLongLine; }

std::int32_t Document::LastBulkReplaceCountForTest() const { return m_impl->bulkReplaceCount; }

int Document::Impl::LinesPerReplace()
{
	ActivateColors();
	return CColorStrategyPool::getInstance()->HasRangeBasedColorStrategies() ? kLinesPerReplaceSingle : kLinesPerReplaceParallel;
}

bool Document::Impl::WantsBulkForUndo(int nReplaces)
{
	if (g_replaceAllPath == ReplaceAllPath::Slow || layout.m_tsvInfo.m_nTsvMode != TSV_MODE_NONE) return false;
	if (g_replaceAllPath == ReplaceAllPath::Fast) return true;
	if (nReplaces < kLookaheadAt || nReplaces < lines.GetLineCount() / LinesPerReplace()) return false;
	// 全体のレイアウトの時間は文字数でも決まる：長い行がある文書で、短い行だけ直した編集の取り消しが遅くならないように
	return TextLengthOutside(0, 0) <= static_cast<long long>(nReplaces) * kCharsPerReplace;
}

/*!
	先にある一致は数えない：選択範囲の後ろに文書がどれだけ続いていても、待たせない。1 つずつ直すほうが速いままならそれだけで終わり、
	途中で切り替えても、かかる時間は速いほうの 2 倍くらいまで。行をつなぐ置換・長い行を分けた置換の取り消し（行がどんどん長くなる）でも、長さの 2 乗にならない
*/
bool Document::Impl::OutweighsWholeLayout(LayoutWork& work, const CLogicRange& range)
{
	if (g_replaceAllPath == ReplaceAllPath::Slow || layout.m_tsvInfo.m_nTsvMode != TSV_MODE_NONE) return false;
	if (work.nLinesPerReplace == 0) {
		work.nLinesPerReplace = LinesPerReplace();
		work.nWhole = std::max(lines.GetLineCount() / work.nLinesPerReplace, kLookaheadAt);
	}
	if (work.nWhole <= work.nSpent && !work.bCounted) {	// 行を全部たどるので、始めには調べない
		work.bCounted = true;
		const int nPerReplace = lines.GetLineCount() < 1000 ? kLinesPerReplaceSingle : work.nLinesPerReplace;	// 少ない行は 1 つのスレッドで（CLayoutMgr::_DoLayout）
		work.nWhole = std::max(work.nWhole, TextLengthOutside(0, 0) / (kCharsPerLine * nPerReplace));
	}
	if (work.nWhole <= work.nSpent) return true;
	const auto nLength = [&](CLogicInt y) { const CDocLine* p = lines.GetLine(y); return p ? static_cast<long long>(p->GetLengthWithEOL()) : 0; };
	const CLogicInt nFrom = range.GetFrom().GetY2(), nTo = range.GetTo().GetY2();
	// 改行を消すと（行を分けた置換の取り消しも）、後ろの行もつながる。3 倍：長い行に 1 つずつだけなら、最後まで 1 つずつ直せるように（全体を 1 回作るのと同じくらい）
	work.nSpent += 1 + (nLength(nFrom) + (nTo == nFrom ? 0 : nLength(nTo))) / (kCharsPerLine * 3);
	return false;
}

bool Document::Impl::WantsBulkForLineEdits(int nLines)
{
	if (!WantsBulkForUndo(nLines)) return false;
	if (g_replaceAllPath == ReplaceAllPath::Fast) return true;
	// 全体のレイアウトが 1 つのスレッドになる種類では、1 行ずつ直すほうが速い。
	// 「折り返さない」では、最大幅の行を探し直す時間がかかるので、まとめて作り直すほうが速い
	return LinesPerReplace() == kLinesPerReplaceParallel || wrapMethodCur == WRAP_NO_TEXT_WRAP;
}

bool Document::Impl::WantsBulkForOneReplace(const CLogicRange& range, const COpeLineData* pInsData)
{
	const int nInserted = pInsData ? static_cast<int>(pInsData->size()) : 0;
	if (nInserted < g_bulkReplaceMinLines) return false;
	if (g_bulkReplaceMinLines <= 0) return layout.m_tsvInfo.m_nTsvMode == TSV_MODE_NONE;	// テスト：いつも
	if (layout.m_tsvInfo.m_nTsvMode != TSV_MODE_NONE) return false;
	// 直す行の数が、置換した後の全部の行の 1/3 以上のとき。全体のレイアウトが 1 つのスレッドになる種類では速くならない
	const int nDeleted = range.GetTo().GetY2() - range.GetFrom().GetY2();
	const long long nAfter = static_cast<long long>(lines.GetLineCount()) - nDeleted + nInserted;
	if (3LL * nInserted < nAfter || LinesPerReplace() != kLinesPerReplaceParallel) return false;
	// 残る行の文字が、入れる文字より多すぎない（長い行がある文書）
	long long nInsertedLength = 0;
	for (const CLineData& line : *pInsData) nInsertedLength += line.cmemLine.GetStringLength();
	return TextLengthOutside(range.GetFrom().GetY2(), range.GetTo().GetY2()) <= 2 * nInsertedLength;
}

long long Document::Impl::TextLengthOutside(int nFrom, int nTo) const
{
	long long nLength = 0;
	int y = 0;
	for (const CDocLine* p = lines.GetDocLineTop(); p; p = p->GetNextLine(), ++y) {
		if (y < nFrom || nTo <= y) nLength += p->GetLengthWithEOL();
	}
	return nLength;
}
std::int32_t Document::LastReplaceAllFastCountForTest() { return g_lastReplaceAllFastCount; }

Text Document::DebugDumpLayout() const
{
	auto& d = *m_impl;
	std::u16string s;
	auto num = [&s](long long v) {
		const std::string t = std::to_string(v);
		s.append(t.begin(), t.end());
		s += u' ';
	};
	for (const CLayout* p = d.layout.GetTopLayout(); p != nullptr; p = p->GetNextLayout()) {
		num(p->GetLogicLineNo());
		num(p->GetLogicOffset());
		num(p->GetLengthWithEOL());
		num(p->GetIndent());
		num(static_cast<int>(p->GetLayoutEol().GetType()));
		num(static_cast<int>(p->GetColorTypePrev()));
		num(p->GetColorInfo() != nullptr ? 1 : 0);
		num(p->GetLayoutWidth());
		s += u'\n';
	}
	s += u"lines ";
	num(d.layout.GetLineCount());
	s += u"maxwidth ";
	num(d.layout.GetMaxTextWidth());
	return s;
}

Text Document::DebugDumpUndo() const
{
	auto& d = *m_impl;
	std::u16string s;
	auto num = [&s](long long v) {
		const std::string t = std::to_string(v);
		s.append(t.begin(), t.end());
		s += u' ';
	};
	auto point = [&](const CLogicPoint& pt) { num(pt.GetY2()); num(pt.GetX2()); };
	auto data = [&](const COpeLineData& lines) {
		s += u'[';
		for (const CLineData& line : lines) {
			num(line.nSeq);
			s += u'"';
			for (int i = 0; i < line.cmemLine.GetStringLength(); ++i) {
				const WCHAR c = line.cmemLine.GetStringPtr()[i];
				if (c == u'\r') s += u"\\r"; else if (c == u'\n') s += u"\\n"; else s += static_cast<char16_t>(c);
			}
			s += u"\" ";
		}
		s += u"] ";
	};
	s += u"pointer ";
	num(d.opeBuf.GetCurrentPointer());
	s += u"nomodified ";
	num(d.opeBuf.GetNoModifiedSeq());
	s += u'\n';
	for (int i = 0; i < d.opeBuf.GetBlkCount(); ++i) {
		COpeBlk* pBlk = d.opeBuf.GetBlk(i);
		s += u"block ";
		num(pBlk->GetNum());
		s += u'\n';
		for (int j = 0; j < pBlk->GetNum(); ++j) {
			COpe* pOpe = pBlk->GetOpe(j);
			num(static_cast<int>(pOpe->GetCode()));
			point(pOpe->m_ptCaretPos_PHY_Before);
			point(pOpe->m_ptCaretPos_PHY_After);
			switch (pOpe->GetCode()) {
			case OPE_REPLACE: {
				auto* p = static_cast<CReplaceOpe*>(pOpe);
				point(p->m_ptCaretPos_PHY_To);
				num(p->m_nOrgInsSeq);
				data(p->m_pcmemDataIns);
				data(p->m_pcmemDataDel);
				break;
			}
			case OPE_DELETE: {
				auto* p = static_cast<CDeleteOpe*>(pOpe);
				point(p->m_ptCaretPos_PHY_To);
				data(p->m_cOpeLineData);
				break;
			}
			case OPE_INSERT:
				data(static_cast<CInsertOpe*>(pOpe)->m_cOpeLineData);
				break;
			default:
				break;
			}
			s += u'\n';
		}
	}
	return s;
}

Document::RoundTripForTest Document::DebugLayoutRoundTrip(std::int32_t line, std::int32_t column) const
{
	auto& d = *m_impl;
	const CLogicPoint pt{ CLogicInt(column), CLogicInt(line) };
	CLayoutPoint ptLayout;
	d.layout.LogicToLayout(pt, &ptLayout);
	CLogicPoint ptBack;
	d.layout.LayoutToLogic(ptLayout, &ptBack);
	RoundTripForTest r;
	r.line = static_cast<std::int32_t>(ptBack.GetY2());
	r.column = static_cast<std::int32_t>(ptBack.GetX2());
	CLogicPoint ptKnown;
	r.known = d.LayoutRoundTrip(pt, &ptKnown);
	r.knownLine = static_cast<std::int32_t>(ptKnown.GetY2());
	r.knownColumn = static_cast<std::int32_t>(ptKnown.GetX2());
	return r;
}

struct Document::RangeReplace {
	bool bStopped = false;	//!< 任せられない一致があったので、そこでやめた（続きは ReplaceAllLayout の処理で）
	bool bReplaced = false;	//!< 1 つ以上置換した
	CLogicPoint ptLast;		//!< 最後に置換した文字列の後ろ
	int linDif = 0;			//!< 置換後の行調整
	int colDif = 0;			//!< 置換後の桁調整
};

namespace {

/*!
	選択範囲置換の範囲の終わり（原版 Command_REPLACE_ALL の ptColLineP・linDif・colDif）。置換で行・桁がずれた分を足していく。
	1 つずつの置換と、長い行の一致をまとめて置き換えるときで、同じ数え方をする
*/
struct RangeEnd {
	CLogicPoint pt;		//!< 置換前の終点
	int linDif = 0;		//!< 置換後の行調整
	int colDif = 0;		//!< 置換後の桁調整

	int Row() const { return pt.y + linDif; }
	int Column() const { return pt.x + colDif; }

	//! 一致の終わりが範囲内か。選択終点が行頭なら、その行は範囲に含まない
	bool Contains(const CLogicPoint& ptMatchEnd) const
	{
		if (ptMatchEnd.y != Row()) return ptMatchEnd.y < Row();
		return pt.x != 0 && ptMatchEnd.x <= Column();
	}

	/*!
		1 つ置換した後の補正
		@param ptOld	置換した部分の終わり（置換前の位置）
		@param ptNew	置換した文字列の後ろ
		@param nLines	増えた行数
		@param nOldLen	置換前の、ptOld の行の長さ（改行は１文字と数える）
	*/
	void Replaced(const CLogicPoint& ptOld, const CLogicPoint& ptNew, int nLines, int nOldLen)
	{
		linDif += nLines;
		if (ptNew.y != Row()) return;
		// 最終行で置換した時、又は、置換の結果、選択エリア最終行まで到達した時
		colDif += ptNew.x - ptOld.x;
		// 行連結や改行の置換で、置換前後で行が異なってしまうときは行の長さで補正する
		if (nLines < 0 || ptNew.y != ptOld.y) colDif += nOldLen;
	}
};

} // namespace

ReplaceResult Document::ReplaceAll(const Text& key, const Text& replacement, const ReplaceOptions& options, const SearchView& view)
{
	return ReplaceAll(key, replacement, options, view, nullptr);
}

ReplaceResult Document::ReplaceAll(const Text& key, const Text& replacement, const ReplaceOptions& options, const SearchView& view,
								   RangeReplace* pRange)
{
	auto& d = *m_impl;
	// 第 70 步：すべて置換は置換ごとにカーソルを一致の位置へ動かしてから置き換える（原版 Command_REPLACE_ALL）ので、
	// 取り消すと最初の一致の位置に戻る。命令の前のカーソル（SetUndoCaret）は入れない
	const SuppressUndoCaret suppressUndoCaret(d);
	ReplaceResult r;
	r.view = view;
	if (key.empty()) return r;
	PreparedPattern prepared(key, options.search);
	if (!prepared.ok) {
		r.status = SearchStatus::InvalidPattern;
		r.error = prepared.error;
		return r;
	}
	const bool bRegularExp = options.search.regularExpression;
	const ReplaceTarget target = options.target;
	const bool bPaste = options.paste && target != ReplaceTarget::DeleteLine;
	const bool bConsecutiveAll = options.consecutiveAll;
	const bool bSelectedArea = options.selectedArea && view.selection && !view.selection->IsEmpty();
	const bool bWholeEol = (bPaste || !bRegularExp) && CanMatchEol(key, bRegularExp);	// 一致が改行にかかったら、改行全体にする

	// 置換後文字列（原版：「改行コードを変換して貼り付ける」のときは、貼り付けでなくても変換する）
	Text repKey = replacement;
	if (GetEditSettings().convertEolOnPaste) repKey = ConvertEolToNewLine(repKey);

	CBregexp cRegexp;
	if (bRegularExp && !bPaste) {
		if (!InitRegexp(nullptr, cRegexp, false)) {
			r.status = SearchStatus::InvalidPattern;
			r.error = u"regular expression library is not available";
			return r;
		}
		int nFlag = options.search.matchCase ? CBregexp::optCaseSensitive : CBregexp::optNothing;
		nFlag |= bConsecutiveAll ? CBregexp::optNothing : CBregexp::optGlobal;
		const Text rep2 = RegexReplacementFor(repKey, target);
		if (!cRegexp.Compile(key.c_str(), rep2.c_str(), nFlag)) {
			r.status = SearchStatus::InvalidPattern;
			r.error = Text(cRegexp.GetLastMessage());
			return r;
		}
	}
	r.status = SearchStatus::Found;

	// 範囲：選択範囲置換は選択の始点から、ファイル全体置換はファイルの先頭から
	RangeEnd rangeEnd;	// 選択範囲の終点
	Position ptStart{ 0, 0 };
	if (bSelectedArea) {
		rangeEnd.pt = ToLogic(view.selection->to);
		ptStart = view.selection->from;
	}
	CLogicPoint ptLastLogic = ToLogic(ptStart);

	BeginEdit();
	CLogicRange cSelectLogic;
	SearchView cur{ ptStart, std::nullopt };
	const auto findNext = [&] {
		const SearchStatus status = SearchNextLogic(d.lines, prepared.pattern, cur, false, true, &cSelectLogic);
		if (status == SearchStatus::TimedOut) r.timedOut = true;	// 1.0.2：それまでに置換した分は残してやめる
		return IsFound(status);
	};
	bool bFound = findNext();

	int lineCnt = 0;				// 置換前の行数
	int linOldLen = 0;				// 検査後の行の長さ
	CLogicPoint ptOld(CLogicInt(0), CLogicInt(-1));
	std::optional<CLogicPoint> ptPrevEnd;	// 前回の置換の後ろ（長さ０の一致の無限置換を止めるため）
	bool bPrevEmpty = false;				// 前回の一致は長さ０

	// 性能第 9 步：置換が多いときは、行のデータだけ書き換えて、最後に全体のレイアウトを 1 回作り直す
	// （原版 bFastMode：選択範囲・貼り付けでなく、50 個置換したら切り替える。ここでは「全体のレイアウト 1 回より
	//   1 つずつ直すほうが高くつく」と分かったときに切り替える。どちらで進めても結果は同じ）
	struct ReplaceAllBulkScope {
		Impl& d;
		const std::function<void()>* pProgress = nullptr;
		~ReplaceAllBulkScope()
		{
			g_lastReplaceAllFastCount = d.bulkReplaceCount;
			d.EndBulkNoLayout(pProgress);
			d.bulkTrack = false;
		}
	} bulkScope{ d };
	d.bulkReplaceCount = 0;
	d.bulkGaveUp = false;
	const bool bFastAllowed = (pRange || (!bSelectedArea && !bPaste)) && g_replaceAllPath != ReplaceAllPath::Slow
		&& d.layout.m_tsvInfo.m_nTsvMode == TSV_MODE_NONE;
	d.bulkTrack = bFastAllowed;
	bool bLookedAhead = false;
	Impl::LayoutWork work;
	int nLinesPerReplace = kLinesPerReplaceParallel;
	if (bFastAllowed && bFound) {
		nLinesPerReplace = d.LinesPerReplace();
	}
	std::int32_t nProgressCount = 0, nProgressLine = 0, nProgressLines = 0;	// 最後に知らせた進み具合
	const std::function<void()> layoutProgress = [&] {
		// 最後のレイアウトの途中：「置換中」の窓口が固まらないように入力を処理する。置換は終わっているので中止はしない。
		// 表示は最後に知らせたまま（1 つずつ直す進め方で最後に出る数と同じ）
		if (options.progress) options.progress(nProgressCount, nProgressLine, nProgressLines);
	};
	if (options.progress) bulkScope.pProgress = &layoutProgress;

	// レイアウト位置にして戻しても動かない位置か（レイアウトを見なくても分かるとき）
	const auto isExact = [&](const CLogicPoint& pt) { CLogicPoint ptOut; return d.LayoutRoundTrip(pt, &ptOut) && ptOut == pt; };

	/*
		1.0.2（卡死测试）：とても長い行で、first から後ろの一致をまとめて 1 回で置き換える（普通の検索だけ。単語単位の検索は、置換した文字で
		次の単語の区切りが変わることがあるので除く）。1 つずつ置き換えると、そのたびに行の残りを動かすので、行の長さの 2 乗の時間がかかった
		（200 万文字の 1 行で約 20 秒。取り消し・やり直しにも同じだけかかり、途中でやめられない）。
		結果（文字・件数・選択範囲・行の印・取り消しとやり直しの後のカーソル）は 1 つずつのときと同じ。
		@return false：1 つもまとめられなかった（いつもどおり 1 つずつ置き換える）
	*/
	const auto replaceInLongLine = [&](const CLogicRange& first) {
		const int y = first.GetFrom().GetY2();
		const CDocLine* pcDocLine = d.lines.GetLine(CLogicInt(y));
		const WCHAR* pLine = pcDocLine->GetPtr();
		const int nTextLen = pcDocLine->GetLengthWithoutEOL();
		const bool bInsertBefore = target == ReplaceTarget::InsertBefore;
		const bool bInsertAfter = target == ReplaceTarget::InsertAfter;

		// 置換後文字列の改行の数と、最後の改行の後ろの長さ
		const bool bExtEol = ExtEolEnabled();
		const int nRepLen = static_cast<int>(repKey.size());
		int nRepLines = 0, nRepTail = nRepLen;
		for (int i = 0; i < nRepLen; ++i) {
			if (!WCODE::IsLineDelimiter(repKey[i], bExtEol)) continue;
			if (repKey[i] == WCODE::CR && i + 1 < nRepLen && repKey[i + 1] == WCODE::LF) ++i;
			++nRepLines;
			nRepTail = nRepLen - i - 1;
		}

		CLogicRange match = first;
		// 1 つずつ置き換えていたら、match はそのとき nRow 行目の、今より nShift 桁右にある
		int nRow = y, nShift = 0;
		const auto insertAt = [&] { return bInsertAfter ? match.GetTo().x : match.GetFrom().x; };
		// 行頭に改行で終わる文字列を入れると、行の印（ブックマーク等）は元の行と一緒に下へ動き、行の途中に入れると動かない（CSearchAgent::ReplaceData）。
		// 印が同じ行に残るように、行頭から続く一致と、その後ろの一致は、分けて置き換える
		const bool bMovesMark = insertAt() == 0 && 0 < nRepLines && nRepTail == 0;
		int nCopied = 0;		// この行のここまでは text に入れた
		int nCount = 0;
		const auto canReplace = [&] {
			const CLogicPoint from = match.GetFrom(), to = match.GetTo();
			if (from.y != y || to.y != y || nTextLen < to.x || from == to) return false;
			if (0 < nCount && std::max(kLongLine, nTextLen / 100) < from.x - nCopied) return false;	// 間の文字も取り消しバッファに入るので、離れた一致までは広げない
			if (bMovesMark && insertAt() + nShift != 0) return false;
			if (bSelectedArea) {
				if (!rangeEnd.Contains(CLogicPoint(to.x + nShift, nRow))) return false;
				// 改行のない最後の行の行末：置換後文字列が改行で終わると、増える行数が改行の数より 1 つ少ない
				if (to.x == nTextLen && pcDocLine->GetEol().IsNone()) return false;
			}
			return isExact(from) && isExact(to);
		};
		Text text;				// 入れ替える文字列
		int nMatchLen = 0;		// 最後の一致の長さ
		while (canReplace()) {
			const int nFrom = match.GetFrom().x, nTo = match.GetTo().x, nInsertAt = insertAt();
			if (0 < nCount) text.append(pLine + nCopied, nInsertAt - nCopied);
			text += repKey;
			nCopied = bInsertBefore ? nFrom : nTo;
			nMatchLen = nTo - nFrom;
			++nCount;
			const int nInsertedTo = nRepLines ? nRepTail : nInsertAt + nShift + nRepLen;	// 入れた文字列の後ろ
			if (bSelectedArea) {
				rangeEnd.Replaced(CLogicPoint(nTo + nShift, nRow), CLogicPoint(nInsertedTo + (bInsertBefore ? nMatchLen : 0), nRow + nRepLines),
								  nRepLines, nTextLen + nShift + 1);
			}
			nRow += nRepLines;
			nShift = nInsertedTo - nCopied;
			cur = SearchView{ FromLogic(match.GetTo()), std::nullopt };
			if (!findNext()) break;
			match = cSelectLogic;
			if (options.progress && nCount % 1024 == 0 && !options.progress(r.count + nCount, nProgressLine, nProgressLines)) {
				r.canceled = true;
				break;
			}
		}
		if (nCount == 0) return false;
		// 範囲の始めは最初の置換、終わりは最後の置換と同じ所
		const CLogicRange range(bInsertAfter ? first.GetTo() : first.GetFrom(), CLogicPoint(nCopied, y));
		ptLastLogic = d.ReplaceWithUndo(range, text.data(), static_cast<int>(text.size()));
		if (bInsertBefore) ptLastLogic.x += nMatchLen;
		r.count += nCount;
		return true;
	};

	while (bFound) {
		// 第 76 步：進捗表示・中止（原版は 16 ms ごとに BlockingHook、キャンセルなら止める）
		nProgressCount = r.count;
		nProgressLine = static_cast<std::int32_t>(cSelectLogic.GetFrom().y);
		nProgressLines = static_cast<std::int32_t>(d.lines.GetLineCount());
		if (options.progress && !options.progress(nProgressCount, nProgressLine, nProgressLines)) {
			r.canceled = true;
			break;
		}
		const CLogicRange found = cSelectLogic;
		// 文書の末尾で長さ０の一致を置換した直後に、また同じ位置で一致したら止める（原版は止まらない）
		const bool bEmpty = found.GetFrom() == found.GetTo();
		if (bEmpty && ptPrevEnd && *ptPrevEnd == found.GetFrom()) {
			if (d.NormalizePosition(found.GetFrom()) == EndPosition()) break;
			if (bPaste && bPrevEmpty) {
				// 1.0.2（卡死测试）：「$」等を貼り付けで置換すると、貼り付けた後ろがまた一致して終わらなかった（原版も止まらない）。1 文字進めて探す
				const Position pos = FromLogic(found.GetFrom());
				cur = SearchView{ pos, Range{ pos, pos } };
				ptPrevEnd.reset();
				bFound = findNext();
				continue;
			}
		}
		bPrevEmpty = bEmpty;

		if (bWholeEol) cSelectLogic = d.WholeEol(cSelectLogic);

		/* 検索後の位置を確認 */
		if (bSelectedArea) {
			lineCnt = d.lines.GetLineCount();
			ptOld = cSelectLogic.GetTo();
			// 置換前の行の長さ(改行は１文字と数える)
			linOldLen = d.lines.GetLine(ptOld.GetY2())->GetLengthWithoutEOL() + 1;
			if (!rangeEnd.Contains(ptOld)) break;	// 行は範囲内？
		}
		if (pRange) {
			// ReplaceAllLayout の代わりに置き換えているとき：レイアウト位置で考えないと同じ結果にならない一致（長さ０・文字の途中等）は、
			// あちらの処理に任せる
			const CDocLine* pcToLine = d.lines.GetLine(found.GetTo().GetY2());
			const bool bAfterEol = pcToLine && pcToLine->GetEol().IsValid() && found.GetTo().x == pcToLine->GetLengthWithEOL();
			bool bStop = bEmpty || (bWholeEol && bSelectedArea) || !isExact(found.GetFrom()) || !(bAfterEol || isExact(found.GetTo()));
			if (!bStop && bRegularExp && !bPaste && bSelectedArea && rangeEnd.Row() == ptOld.y && rangeEnd.Column() < pcToLine->GetLengthWithoutEOL()) {
				bStop = !isExact(CLogicPoint(rangeEnd.Column(), ptOld.y));	// 正規表現の置換は、選択範囲の終わりまでを置き換える
			}
			if (bStop) {
				pRange->bStopped = true;
				break;
			}
		}

		CLogicPoint ptCaret = cSelectLogic.GetFrom();	// MoveCursorFastMode(pcSelectLogic->GetFrom())
		CLogicPoint ptTmpLogic(CLogicInt(0), CLogicInt(0));
		if (bPaste || !bRegularExp) {
			if (target == ReplaceTarget::InsertBefore) {
				ptTmpLogic = CLogicPoint(cSelectLogic.GetTo().x - cSelectLogic.GetFrom().x, cSelectLogic.GetTo().y - cSelectLogic.GetFrom().y);
				cSelectLogic.SetTo(cSelectLogic.GetFrom());
			} else if (target == ReplaceTarget::InsertAfter) {
				cSelectLogic.SetTo(ToLogic(d.NormalizePosition(cSelectLogic.GetTo())));	// 改行の後ろは次の行の行頭
				ptCaret = cSelectLogic.GetTo();
				cSelectLogic.SetFrom(cSelectLogic.GetTo());
			}
		}
		// 行削除 選択範囲を行全体に拡大。カーソル位置を行頭へ
		if (target == ReplaceTarget::DeleteLine) {
			cSelectLogic = LineRange(d.lines, cSelectLogic.GetFrom().GetY2());
			ptCaret = cSelectLogic.GetFrom();
		}

		// 性能第 9 步：進め方を決める
		// （レイアウトを見ないと分からない位置があったら bulkGaveUp：最後まで 1 つずつレイアウトを直す）
		if (bFastAllowed && !d.bulkNoLayout && !d.bulkGaveUp) {
			bool bFast = g_replaceAllPath == ReplaceAllPath::Fast || d.OutweighsWholeLayout(work, cSelectLogic);
			if (!bFast && !pRange) {
				const int nBreakEven = d.lines.GetLineCount() / nLinesPerReplace;
				bFast = nBreakEven <= r.count;
				if (!bFast && !bLookedAhead && kLookaheadAt <= r.count) {
					// 残りの一致が全体のレイアウト 1 回と釣り合う数より多いか、先を数えて決める
					bLookedAhead = true;
					bFast = nBreakEven <= CountMatchesAhead(d.lines, prepared.pattern, found.GetFrom(), nBreakEven);
				}
			}
			if (bFast) d.BeginBulkNoLayout();
		}

		// 1.0.2（卡死测试）：とても長い行は、行の中の一致をまとめて置き換える（1 つずつレイアウトも直す進め方のときも。その行のレイアウトも 1 回で済む）
		if (bFastAllowed && !bRegularExp && !bWholeEol && !options.search.wholeWord && target != ReplaceTarget::DeleteLine
			&& g_longLine <= d.lines.GetLine(found.GetFrom().GetY2())->GetLengthWithEOL() && replaceInLongLine(found)) {
			if (pRange) pRange->bReplaced = true;
			if (r.canceled) break;
			ptPrevEnd = ptLastLogic;
			cur = SearchView{ FromLogic(ptLastLogic), std::nullopt };
			bFound = d.lines.GetLine(ptLastLogic.GetY2()) != nullptr && findNext();
			continue;
		}

		bool bReplaced = true;
		CLogicPoint ptNew = ptCaret;
		if (bPaste || target == ReplaceTarget::DeleteLine || !bRegularExp) {
			const Text& text = (target == ReplaceTarget::DeleteLine) ? Text() : repKey;
			ptNew = d.ReplaceWithUndo(cSelectLogic, text.data(), static_cast<int>(text.size()));
			++r.count;
		} else {
			// 物理行、物理行長、物理行での検索マッチ位置
			const CLogicInt nLogicLineNum = cSelectLogic.GetFrom().GetY2();
			const CDocLine* pcDocLine = d.lines.GetLine(nLogicLineNum);
			const WCHAR* pLine = pcDocLine->GetPtr();
			const CLogicInt nIdx = cSelectLogic.GetFrom().GetX2();
			CLogicInt nLen = pcDocLine->GetLengthWithEOL();
			if (!bConsecutiveAll && bSelectedArea) {
				// 選択範囲置換の場合は行内の選択範囲末尾まで置換範囲を縮める
				if (rangeEnd.Row() == ptOld.y) {
					if (nLen - pcDocLine->GetEol().GetLen() > rangeEnd.Column()) {
						nLen = CLogicInt(rangeEnd.Column());
					}
				}
			}
			const CRegexTimeLimit limit;	// 1.0.2（卡死测试）
			const int nReplace = cRegexp.Replace(pLine, nLen, nIdx);
			if (limit.IsTimedOut()) {
				r.timedOut = true;
				break;
			}
			if (nReplace) {
				r.count += nReplace;
				CLogicInt exTail(0);	// 置換せずに残す部分の長さ
				if (!bConsecutiveAll) {
					// 行単位での置換処理：選択範囲を物理行末までのばす
					cSelectLogic.SetTo(CLogicPoint(nLen, nLogicLineNum));
				} else {
					CLogicInt nIdxTo = nIdx + cRegexp.GetMatchLen();	// 検索文字列の末尾
					if (nIdx == nIdxTo && nIdxTo < nLen) {
						// ０文字マッチの時：無限置換にならないように１文字進める
						nIdxTo += CLogicInt(CharSizeAt(pLine, nLen, nIdxTo));
					}
					// \rを置換するとその後ろの\nが消えてしまう問題の対応：改行にかかっていたら、行全体を置換する
					if (nLen < nIdxTo + pcDocLine->GetEol().GetLen()) {
						nIdxTo = nLen;
					}
					exTail = nLen - nIdxTo;
					if (nIdxTo != nIdx + cRegexp.GetMatchLen()) {
						cSelectLogic.SetTo(CLogicPoint(nIdxTo, nLogicLineNum));
					}
				}
				ptOld.x = nLen - exTail;
				const Text replaced(cRegexp.GetString(), cRegexp.GetStringLen() - exTail);
				ptNew = d.ReplaceWithUndo(cSelectLogic, replaced.data(), static_cast<int>(replaced.size()));
			} else if (pRange) {
				pRange->bStopped = true;	// 一致したのに置換できない（\K 等）：次に探す位置が違うので、ReplaceAllLayout の処理に任せる
				break;
			} else {
				bReplaced = false;
			}
		}

		// 挿入後の位置調整
		if (bReplaced) {
			if (target == ReplaceTarget::InsertBefore) {
				ptNew = CLogicPoint(ptNew.x + ptTmpLogic.x, ptNew.y + ptTmpLogic.y);
			}
			ptLastLogic = ptNew;
		} else {
			// 置換できなかった（原版は同じ位置を探し続ける）：一致の後ろから探す
			ptNew = found.GetTo();
			if (found.GetFrom() == found.GetTo()) ptNew.x += 1;
			// 第 70 步（差異表 8）：原版のカーソルは検索で見つけた位置にあり、それが「最後に置換した位置」になる（ptLast = GetCaret()）
			ptLastLogic = found.GetTo();
		}

		/* 置換後の位置を確認 */
		if (bSelectedArea && bReplaced) rangeEnd.Replaced(ptOld, ptNew, d.lines.GetLineCount() - lineCnt, linOldLen);

		/* 次を検索 */
		// 第 70 步（差異表 6）：行の残りを一括置換した後も、原版と同じく置換した文字列の後ろから探す。
		// 改行を置換して次の行とつながったときは、つながった部分（もとの次の行）も探す（以前は次の行へ飛ばしたので \r\n の置換が 1 行おきになった）。
		// 文書の最後での長さ０の一致の繰り返しはループの始めで止める
		CLogicPoint ptNext = ptNew;
		ptPrevEnd = ptNew;
		if (pRange) pRange->bReplaced = true;
		cur = SearchView{ FromLogic(ptNext), std::nullopt };
		bFound = d.lines.GetLine(ptNext.GetY2()) != nullptr && findNext();
	}
	// 性能第 9 步：レイアウトを通さずに置き換えていたら、ここで全体のレイアウトを作り直す
	g_lastReplaceAllFastCount = d.bulkReplaceCount;
	d.EndBulkNoLayout(bulkScope.pProgress);
	d.bulkTrack = false;
	EndEdit();
	if (pRange) {
		pRange->ptLast = ptLastLogic;
		pRange->linDif = rangeEnd.linDif;
		pRange->colDif = rangeEnd.colDif;
		return r;
	}

	/* カーソル・選択範囲復元 */
	const bool bStopped = r.canceled || r.timedOut;
	if (bStopped && r.count == 0) {
		r.view = view;	// 何も置換しないうちにキャンセル：キャレット・選択はそのまま
	} else if (!bSelectedArea || bStopped) {	// キャンセルされたときも（原版）
		// 最後に置換した文字列の右へ
		r.view = SearchView{ d.NormalizePosition(ptLastLogic), std::nullopt };
	} else {
		Position to = d.NormalizePosition(CLogicPoint(std::max(rangeEnd.Column(), 0), std::max(rangeEnd.Row(), 0)));
		if (EndPosition() < to) to = EndPosition();
		r.view.caret = to;
		r.view.selection = (view.selection->from < to) ? std::optional<Range>(Range{ view.selection->from, to }) : std::nullopt;
	}
	return r;
}

// ---------------------------------------------------------------------------
// 第 87 步：レイアウト位置での置換（原版 Command_REPLACE・Command_REPLACE_ALL の bFastMode でない処理）

namespace {

/*!
	原版 CEditView の置換に使う部分をレイアウト位置でまねる：キャレット（CCaret のレイアウト位置とロジック位置）、
	選択（m_sSelect）、Command_SEARCH_NEXT、Command_INSTEXT、Command_PASTEBOX、ReplaceData_CEditView、InsertData_CEditView
*/
template <class ImplT>
struct LayoutView {
	ImplT& d;
	Document& doc;
	const CSearchStringPattern& pattern;
	CLayoutPoint caretL;		//!< GetCaretLayoutPos
	CLogicPoint caretP;			//!< GetCaretLogicPos
	CLayoutRange sel;			//!< m_sSelect
	bool selValid = false;		//!< IsTextSelected

	LayoutView(ImplT& impl, Document& document, const CSearchStringPattern& pat) : d(impl), doc(document), pattern(pat) {}

	CLayoutMgr& L() { return d.layout; }
	CLayoutPoint ToLayout(const CLogicPoint& p) { CLayoutPoint r; L().LogicToLayout(p, &r); return r; }
	CLogicPoint ToLogicPt(const CLayoutPoint& p) { CLogicPoint r; L().LayoutToLogic(p, &r); return r; }
	void AppendOpe(COpe* pOpe)
	{
		if (d.pOpeBlk) {
			d.pOpeBlk->AppendOpe(pOpe);
		} else {
			delete pOpe;
		}
	}

	//! CCaret::GetAdjustCursorPos
	void AdjustCursorPos(CLayoutPoint* pPos)
	{
		const CLayoutInt nLayoutLineCount = L().GetLineCount();
		if (pPos->y < nLayoutLineCount) return;
		if (0 < nLayoutLineCount) {
			pPos->y = nLayoutLineCount - 1;
			const CLayout* pcLayout = L().SearchLineByLayoutY(pPos->GetY2());
			if (pcLayout->GetLayoutEol().IsNone()) {
				pPos->x = LineIndexToColumn(L(), pcLayout, CLogicInt(pcLayout->GetLengthWithEOL()));
			} else {
				pPos->y++;	// EOFだけの行
				pPos->x = CLayoutInt(0);
			}
		} else {
			pPos->Set(CLayoutInt(0), CLayoutInt(0));	// 空のファイル
		}
	}

	//! CCaret::MoveCursor
	void MoveCursor(CLayoutPoint pt)
	{
		AdjustCursorPos(&pt);
		caretP = ToLogicPt(pt);
		caretL = pt;
	}

	//! そのレイアウト行の改行の始まりの桁より右（改行の中・後ろ）か。右なら始まりの桁を pnEolX に
	bool IsPastEolStart(const CLayoutPoint& pt, const CLayout* pcLayout, CLayoutInt* pnEolX)
	{
		if (!pcLayout || pcLayout->GetLayoutEol().IsNone()) return false;
		*pnEolX = LineIndexToColumn(L(), pcLayout, CLogicInt(pcLayout->GetLengthWithoutEOL()));
		return *pnEolX < pt.x;
	}

	/*!
		普通の検索・貼り付け（正規表現の置換でない）の一致が CRLF の片方だけなら、改行全体にする（Impl::WholeEol と同じ。1.0.2、卡死测试）。
		片方だけのときは行末より右と見なして、置き換えずに空白で埋めて挿入するので、同じ改行が何度も見つかって終わらなかった
	*/
	void SnapToWholeEol(CLayoutRange* pRange)
	{
		CLayoutInt nEolX;
		const CLayout* pcLayout = L().SearchLineByLayoutY(pRange->GetFrom().GetY2());
		if (IsPastEolStart(pRange->GetFrom(), pcLayout, &nEolX)) pRange->SetFromX(nEolX);
		pcLayout = L().SearchLineByLayoutY(pRange->GetTo().GetY2());
		if (IsPastEolStart(pRange->GetTo(), pcLayout, &nEolX)) {
			pRange->SetTo(ToLayout(CLogicPoint(pcLayout->GetDocLineRef()->GetLengthWithEOL(), pcLayout->GetLogicLineNo())));
		}
	}

	/*!
		選択終点挿入で挿入する位置：一致の後ろ。改行の後ろは次の行の行頭（1.0.2、卡死测试：前は行末より右と見なして
		改行の前に空白で埋めて挿入したので、同じ改行が何度も見つかって終わらなかった）
	*/
	CLayoutPoint AfterMatch()
	{
		CLayoutInt nEolX;
		const CLayoutPoint pt = sel.GetTo();
		return IsPastEolStart(pt, L().SearchLineByLayoutY(pt.GetY2()), &nEolX) ? CLayoutPoint(CLayoutInt(0), pt.GetY2() + 1) : pt;
	}

	/*!
		Command_SEARCH_NEXT（選択状態のロックなし・レイアウト単位）。
		@param bReplaceAll すべて置換の実行中（先頭から再検索しない）
		@param bWholeEol 普通の検索・貼り付け：一致が CRLF の片方なら改行全体にする（SnapToWholeEol）
	*/
	SearchStatus SearchNext(bool bReplaceAll, bool searchAll, bool bWholeEol)
	{
		bool b0Match = false;
		bool bDisableSelect = false;
		if (selValid) {
			caretL = sel.GetTo();	// SetCaretLayoutPos：ロジック位置はそのまま
			b0Match = sel.GetFrom() == sel.GetTo();
			selValid = false;
			bDisableSelect = true;
		}
		CLayoutInt nLineNum = caretL.y;
		CLogicInt nLineLen(0);
		const CLayout* pcLayout = nullptr;
		const WCHAR* pLine = L().GetLineStr(nLineNum, &nLineLen, &pcLayout);
		CLogicInt nIdx = pcLayout ? LineColumnToIndex(L(), pcLayout, caretL.x) : CLogicInt(0);
		if (b0Match) {
			// 現在、長さ０でマッチしている場合は物理行で１文字進める(無限マッチ対策)
			if (nIdx < nLineLen) {
				nIdx += CLogicInt(CharSizeAt(pLine, nLineLen, nIdx));
			} else {
				++nIdx;
			}
		}
		// 1.0.2（卡死测试）：改行の後ろからなら、CRLF の残りの \n は探さない（レイアウト行の長さは改行を 1 文字と数えるので、
		// 改行の後ろが CRLF の途中になる。通り過ぎた改行がまた見つかって、置換が終わらなかった）
		if (bWholeEol && pcLayout && !pcLayout->GetLayoutEol().IsNone() && pcLayout->GetLengthWithoutEOL() < nIdx) {
			nIdx = std::max(nIdx, pcLayout->GetLengthWithoutEOL() + CLogicInt(pcLayout->GetLayoutEol().GetLen()));
		}
		const CLayoutInt nLineNumOld = nLineNum;
		const CLogicInt nIdxOld = nIdx;
		const CRegexTimeLimit limit;	// 1.0.2（卡死测试）
		CLayoutRange sRangeA;
		bool bFound = L().SearchWord(nLineNum, nIdx, SEARCH_FORWARD, &sRangeA, pattern) != 0;
		bool bWrapped = false;
		if (!bFound && searchAll && !bReplaceAll) {
			// 先頭から再検索
			bFound = L().SearchWord(CLayoutInt(0), CLogicInt(0), SEARCH_FORWARD, &sRangeA, pattern) != 0;
			bWrapped = bFound && (0 < nLineNumOld || 0 < nIdxOld);
		}
		if (bFound) {
			if (bWholeEol) SnapToWholeEol(&sRangeA);
			sel = sRangeA;
			selValid = true;
			MoveCursor(sRangeA.GetFrom());
			return bWrapped ? SearchStatus::Wrapped : SearchStatus::Found;
		}
		if (bDisableSelect) {
			caretP = ToLogicPt(caretL);	// 2011.12.21 ロジックカーソル位置の修正
		}
		return limit.IsTimedOut() ? SearchStatus::TimedOut : SearchStatus::NotFound;
	}

	//! ReplaceData_CEditView（bFastMode でない）：範囲を置き換えて、キャレットを挿入した文字列の後ろへ
	void ReplaceData(const CLayoutRange& range, const WCHAR* pData, int nDataLen)
	{
		CLayoutRange sDelRange = range;
		// 行の後ろが選択されていたときの不具合を回避するため，選択領域から行末以降の部分を取り除く
		CLogicInt len;
		const CLayout* pcLayout = nullptr;
		if (L().GetLineStr(sDelRange.GetFrom().GetY2(), &len, &pcLayout)) {
			const CLogicInt pos = LineColumnToIndex(L(), pcLayout, sDelRange.GetFrom().GetX2());
			if (sDelRange.GetFrom().y < L().GetLineCount() - 1 && pos >= len) {
				if (sDelRange.GetFrom().y == sDelRange.GetTo().y) {
					CLayoutPoint tmp = sDelRange.GetFrom();
					tmp.y++;
					tmp.x = CLayoutInt(0);
					sDelRange.Set(tmp);
				} else {
					sDelRange.GetFromPointer()->y++;
					sDelRange.SetFromX(CLayoutInt(0));
				}
			}
		}
		if (L().GetLineStr(sDelRange.GetTo().GetY2(), &len, &pcLayout)) {
			const CLayoutInt p = LineIndexToColumn(L(), pcLayout, len);
			if (sDelRange.GetTo().x > p) sDelRange.SetToX(p);
		}
		const CLogicRange sDelRangeLogic(ToLogicPt(sDelRange.GetFrom()), ToLogicPt(sDelRange.GetTo()));
		if (sDelRangeLogic.GetFrom() != caretP) {
			AppendOpe(new CMoveCaretOpe(caretP));
		}
		selValid = false;	// DisableSelectArea
		const CLogicPoint ptNew = d.ReplaceWithUndo(sDelRangeLogic, pData, nDataLen);
		MoveCursor(ToLayout(ptNew));
	}

	//! InsertData_CEditView：レイアウト位置に挿入（行末より右は空白で埋める）。挿入した部分の次の位置を返す
	CLayoutPoint InsertData(const CLayoutPoint& pt, const Text& text)
	{
		CLayoutPoint at = pt;
		if (selValid) {
			DeleteData();
			at = caretL;
		}
		CLogicInt nLineLen;
		const CLayout* pcLayout = nullptr;
		const bool beyond = [&] {
			if (!L().GetLineStr(at.GetY2(), &nLineLen, &pcLayout)) return 0 < at.x;
			CLayoutInt nLineAllColLen;
			LineColumnToIndex2(L(), pcLayout, at.GetX2(), &nLineAllColLen);
			return nLineAllColLen > 0;
		}();
		if (text.empty() && !beyond) {
			// 空の文字列も挿入の操作を記録する（原版 InsertData_CEditView は空でも CInsertOpe を足す）
			const CLogicPoint ptInsert = ToLogicPt(at);
			doc.InsertEmpty(FromLogic(ptInsert));
			return ToLayout(ptInsert);
		}
		const LayoutPosition ptNew = doc.InsertAtLayout(LayoutPosition{ static_cast<std::int32_t>(at.y), static_cast<std::int32_t>(at.x) }, text);
		return CLayoutPoint(CLayoutInt(ptNew.x), CLayoutInt(ptNew.line));
	}

	//! DeleteData（普通の選択）：選択範囲を削除
	void DeleteData()
	{
		AppendOpe(new CMoveCaretOpe(caretP));
		ReplaceData(sel, nullptr, 0);
	}

	//! Command_INSTEXT（矩形選択でない）
	void InsText(const Text& text, bool bLinePaste)
	{
		if (selValid) {
			// 同一行の行末以降のみが選択されている場合には選択無しと見なす
			bool bAfterEOLSelect = false;
			CLogicInt len;
			const CLayout* pcLayout = nullptr;
			const WCHAR* line = L().GetLineStr(sel.GetFrom().GetY2(), &len, &pcLayout);
			const CLogicInt pos = line ? LineColumnToIndex(L(), pcLayout, sel.GetFrom().GetX2()) : CLogicInt(0);
			if (pos >= len && sel.IsLineOne()) {
				caretL = CLayoutPoint(sel.GetFrom().x, caretL.y);	// SetCaretLayoutPos
				selValid = false;
				bAfterEOLSelect = true;
			}
			if (!bAfterEOLSelect) {
				// 行コピーの貼り付けでは選択範囲は削除（後で行頭に貼り付ける）
				if (bLinePaste) {
					ReplaceData(sel, nullptr, 0);
				} else {
					ReplaceData(sel, text.data(), static_cast<int>(text.size()));
					return;
				}
			}
		}
		CLogicInt nPosX_PHY_Delta(0);
		if (bLinePaste) {
			// 挿入ポイント（折り返し単位行頭）にカーソルを移動
			const CLogicPoint ptCaretBefore = caretP;
			const CLayout* pcLayout = L().SearchLineByLayoutY(caretL.GetY2());
			MoveCursor(CLayoutPoint(pcLayout ? pcLayout->GetIndent() : CLayoutInt(0), caretL.y));	// Command_GOLINETOP( false, 1 )
			const CLogicPoint ptCaretAfter = caretP;
			nPosX_PHY_Delta = ptCaretBefore.x - ptCaretAfter.x;
			AppendOpe(new CMoveCaretOpe(ptCaretBefore, ptCaretAfter));
		}
		MoveCursor(InsertData(caretL, text));
		if (bLinePaste) {
			// 元の位置へカーソルを移動
			const CLogicPoint ptCaretBefore = caretP;
			MoveCursor(ToLayout(CLogicPoint(ptCaretBefore.x + nPosX_PHY_Delta, ptCaretBefore.y)));
			AppendOpe(new CMoveCaretOpe(ptCaretBefore, caretP));
		}
	}

	//! Command_PASTEBOX：選択範囲を削除して、キャレットの位置から矩形貼り付け。キャレットは貼り付けた先頭
	void PasteBox(const Text& text)
	{
		if (selValid) {
			DeleteData();
		}
		const CLayoutPoint ptCurOld = caretL;
		doc.PasteBox(LayoutPosition{ static_cast<std::int32_t>(ptCurOld.y), static_cast<std::int32_t>(ptCurOld.x) }, text);
		MoveCursor(ptCurOld);
		AppendOpe(new CMoveCaretOpe(caretP));
	}

	ReplaceLayoutView Result() const
	{
		ReplaceLayoutView v;
		v.caret = LayoutPosition{ static_cast<std::int32_t>(caretL.y), static_cast<std::int32_t>(caretL.x) };
		v.caretLogic = FromLogic(caretP);
		v.selected = selValid;
		v.selectFrom = LayoutPosition{ static_cast<std::int32_t>(sel.GetFrom().y), static_cast<std::int32_t>(sel.GetFrom().x) };
		v.selectTo = LayoutPosition{ static_cast<std::int32_t>(sel.GetTo().y), static_cast<std::int32_t>(sel.GetTo().x) };
		return v;
	}
};

CLayoutPoint ToCLayout(const LayoutPosition& p) { return CLayoutPoint(CLayoutInt(p.x), CLayoutInt(p.line)); }

} // namespace

/*!
	貼り付ける文字列（原版 Command_REPLACE_ALL：行コピーで末尾が改行でなければ改行を足す、
	「改行コードを変換して貼り付ける」なら変換する（貼り付けでなくても））
*/
static Text ReplaceKeyFor(const Document& doc, const Text& replacement, bool bLineSelect, const CEol& newLine)
{
	Text key = replacement;
	if (bLineSelect && !key.empty() && !WCODE::IsLineDelimiter(key.back(), ExtEolEnabled())) {
		key.append(newLine.GetValue2(), newLine.GetLen());
	}
	if (doc.GetEditSettings().convertEolOnPaste) key = doc.ConvertEolToNewLine(key);
	return key;
}

ReplaceLayoutResult Document::ReplaceAllLayout(const Text& key, const Text& replacement, const ReplaceOptions& options,
											   const ReplaceLayoutView& viewIn, ClipboardKind clip)
{
	auto& d = *m_impl;
	const SuppressUndoCaret suppressUndoCaret(d);
	ReplaceLayoutResult r;
	r.view = viewIn;
	if (key.empty()) return r;
	PreparedPattern prepared(key, options.search);
	if (!prepared.ok) {
		r.status = SearchStatus::InvalidPattern;
		r.error = prepared.error;
		return r;
	}
	const bool bRegularExp = options.search.regularExpression;
	const ReplaceTarget target = options.target;
	const bool nPaste = options.paste && target != ReplaceTarget::DeleteLine;
	const bool bConsecutiveAll = options.consecutiveAll;
	const bool bColumnSelect = nPaste && clip == ClipboardKind::Box;
	const bool bLineSelect = nPaste && clip == ClipboardKind::Line;
	const bool bWholeEol = (nPaste || !bRegularExp) && CanMatchEol(key, bRegularExp);	// 一致が改行にかかったら、改行全体にする
	bool bSelectedArea = options.selectedArea;
	bool bBeginBoxSelect = false;
	if (viewIn.selected) {
		bBeginBoxSelect = viewIn.box;
	} else {
		bSelectedArea = false;
	}

	const Text szREPLACEKEY = ReplaceKeyFor(*this, replacement, bLineSelect, d.newLineEol);
	CBregexp cRegexp;
	if (bRegularExp && !nPaste) {
		if (!InitRegexp(nullptr, cRegexp, false)) {
			r.status = SearchStatus::InvalidPattern;
			r.error = u"regular expression library is not available";
			return r;
		}
		int nFlag = options.search.matchCase ? CBregexp::optCaseSensitive : CBregexp::optNothing;
		nFlag |= bConsecutiveAll ? CBregexp::optNothing : CBregexp::optGlobal;
		const Text rep2 = RegexReplacementFor(szREPLACEKEY, target);
		if (!cRegexp.Compile(key.c_str(), rep2.c_str(), nFlag)) {
			r.status = SearchStatus::InvalidPattern;
			r.error = Text(cRegexp.GetLastMessage());
			return r;
		}
	}
	r.status = SearchStatus::Found;

	LayoutView<Impl> v(d, *this, prepared.pattern);
	v.caretL = ToCLayout(viewIn.caret);
	v.caretP = ToLogic(viewIn.caretLogic);	// ロジック位置は呼ぶ側が持っている値（原版では前の命令の値が残っていることがある）
	v.sel = CLayoutRange(ToCLayout(viewIn.selectFrom), ToCLayout(viewIn.selectTo));
	v.selValid = viewIn.selected;

	CLayoutMgr& rLayoutMgr = d.layout;
	CDocLineMgr& rDocLineMgr = d.lines;
	CLayoutRange sRangeA;	// 選択範囲
	CLogicPoint ptColLineP;
	if (bSelectedArea) {
		sRangeA = v.sel;
		// 矩形の選択は左上～右下になるよう桁を入れ換える
		if (bBeginBoxSelect && sRangeA.GetTo().x < sRangeA.GetFrom().x) {
			std::swap(sRangeA.GetFromPointer()->x, sRangeA.GetToPointer()->x);
		}
		rLayoutMgr.LayoutToLogic(sRangeA.GetTo(), &ptColLineP);
		v.MoveCursor(sRangeA.GetFrom());	// 選択範囲開始位置へ移動
	} else {
		v.MoveCursor(CLayoutPoint(CLayoutInt(0), CLayoutInt(0)));	// ファイルの先頭に移動
	}
	CLayoutPoint ptLast = v.caretL;
	v.selValid = false;	// DisableSelectArea

	BeginEdit();
	const auto findNext = [&] {
		if (v.SearchNext(true, false, bWholeEol) == SearchStatus::TimedOut) r.timedOut = true;	// 1.0.2：それまでに置換した分は残してやめる
	};

	CLayoutPoint ptOld(CLayoutInt(0), CLayoutInt(-1));	// 検索後の選択範囲(xはいつもLogic。yは矩形はLayout,通常はLogic)
	int lineCnt = 0;		// 置換前の行数
	int linDif = 0;			// 置換後の行調整
	int colDif = 0;			// 置換後の桁調整
	CLogicPoint boxRight;	// 矩形選択の現在の行の右端
	int linOldLen = 0;		// 検査後の行の長さ
	std::optional<CLogicPoint> ptPrevEnd;	// 前回の置換の後ろ（長さ０の一致の無限置換を止めるため）
	bool bPrevEmpty = false;				// 前回の一致は長さ０

	// 1.0.2（卡死测试）：検索文字列を含む矩形を貼り付けると、いつまでも終わらなかった（原版も止まらない）。
	// 1 行目がまた一致しないように、次は貼り付けた 1 行目の右から探す。2 行目からが下の行で一致することもあるので、始めにあった一致の数までにする
	std::int32_t nBoxPastes = 0;	// 始めにあった一致の数
	const int nBoxFirstRow = static_cast<int>(std::find_if(szREPLACEKEY.begin(), szREPLACEKEY.end(),
		[bExtEol = ExtEolEnabled()](WCHAR c) { return WCODE::IsLineDelimiter(c, bExtEol); }) - szREPLACEKEY.begin());	// 1 行目の長さ
	CLayoutPoint ptBoxRight;		// 貼り付けた 1 行目の右
	if (bColumnSelect) {
		const auto isInRange = [&](const CLogicRange& match) { return !bSelectedArea || FromLogic(match.GetTo()) <= FromLogic(ptColLineP); };
		SearchView cur{ FromLogic(v.caretP), std::nullopt };
		for (CLogicRange match; IsFound(SearchNextLogic(rDocLineMgr, prepared.pattern, cur, false, true, &match)) && isInRange(match); ++nBoxPastes) {
			const Range found{ FromLogic(match.GetFrom()), FromLogic(match.GetTo()) };
			cur = SearchView{ found.to, found };
			if (options.progress && !options.progress(0, found.to.line, static_cast<std::int32_t>(rDocLineMgr.GetLineCount()))) {	// 数えている間も中止できる
				r.canceled = true;
				break;
			}
		}
	}

	// 1.0.2（卡死测试）：普通の選択範囲と、貼り付け（矩形・行モードのテキストでない）は、行のデータだけ書き換える速い処理（ReplaceAll）に任せる。
	// 1 つずつレイアウトも直すと、行がとても長いときや、たくさんの行をつないで 1 行にするときに、長さの 2 乗の時間がかかった
	// （8 万文字の 1 行で約 20 秒）。レイアウト位置で考えないと同じ結果にならない一致があったら、そこから先は下の処理で続ける
	RangeReplace range;
	if (g_replaceAllPath != ReplaceAllPath::Slow && target == ReplaceTarget::Selection && !bColumnSelect && !bLineSelect
		&& (!bSelectedArea || (!bBeginBoxSelect && FromLogic(v.caretP) < FromLogic(ptColLineP)))) {
		ReplaceOptions rangeOptions = options;
		rangeOptions.selectedArea = bSelectedArea;
		const SearchView rangeView{ FromLogic(v.caretP), Range{ FromLogic(v.caretP), FromLogic(ptColLineP) } };
		const ReplaceResult done = ReplaceAll(key, replacement, rangeOptions, rangeView, &range);
		r.count = done.count;
		r.canceled = done.canceled;
		r.timedOut = done.timedOut;
		linDif = range.linDif;
		colDif = range.colDif;
		if (range.bReplaced) {
			v.MoveCursor(v.ToLayout(range.ptLast));
			ptLast = v.caretL;
			ptPrevEnd = v.caretP;
		}
		if (range.bStopped) findNext();
	} else if (!r.canceled) {
		findNext();
	}

	std::optional<CLayoutPoint> ptSkipped;	// 矩形の範囲の外だったので、置換しなかった一致
	while (v.selValid) {
		if (bColumnSelect && nBoxPastes <= r.count) break;
		// 文書の末尾で長さ０の一致を置換した直後に、また同じ位置で一致したら止める（原版は止まらない）
		const bool bEmpty = v.sel.GetFrom() == v.sel.GetTo();
		if (bEmpty && ptPrevEnd && *ptPrevEnd == v.caretP) {
			if (d.NormalizePosition(v.caretP) == EndPosition()) break;
			if (nPaste && bPrevEmpty) {
				// 1.0.2（卡死测试）：「$」等を貼り付けで置換すると、貼り付けた後ろがまた一致して終わらなかった（原版も止まらない）。
				// 長さ０の選択からの検索は 1 文字進めて探す
				ptPrevEnd.reset();
				findNext();
				continue;
			}
		}
		bPrevEmpty = bEmpty;
		if (options.progress && !options.progress(r.count, static_cast<std::int32_t>(v.sel.GetFrom().y),
												  static_cast<std::int32_t>(rLayoutMgr.GetLineCount()))) {
			r.canceled = true;
			break;
		}
		/* 検索後の位置を確認 */
		if (bSelectedArea) {
			if (bBeginBoxSelect) {
				// 矩形選択：レイアウト座標をチェックしながら置換する
				lineCnt = static_cast<int>(rLayoutMgr.GetLineCount());
				CLayoutPoint ptNew = v.sel.GetTo();
				const CLayoutPoint ptNewFrom = v.sel.GetFrom();
				const CLayoutInt ptNewX = ptNew.x;
				{
					CLogicPoint logicNew;
					rLayoutMgr.LayoutToLogic(ptNew, &logicNew);
					ptNew.x = CLayoutInt(static_cast<int>(logicNew.x));	// 矩形でもxは必ずLogic
				}
				if (ptNew.y != ptOld.y) {
					colDif = 0;
					rLayoutMgr.LayoutToLogic(CLayoutPoint(sRangeA.GetTo().x, ptNew.y), &boxRight);
				}
				// 矩形範囲を通り過ぎた？
				if (sRangeA.GetTo().y + linDif < ptNew.y) {
					break;	// 下へ抜けた。
				}
				if (sRangeA.GetTo().y + linDif == ptNew.y) {
					if (boxRight.x + colDif < static_cast<int>(ptNew.x)) {
						break;	// 最終行の右へ抜けた。
					}
				}
				const CLayoutInt raggedLeftDiff = ptNew == ptOld ? ptNewFrom.x - sRangeA.GetFrom().x : CLayoutInt(0);
				bool out = false;
				const CLayoutInt firstLeft = ptNewFrom.x - raggedLeftDiff;
				if (ptNewFrom.y == ptNew.y) {
					const int lastRight = static_cast<int>(ptNew.x) - colDif;
					out = firstLeft < sRangeA.GetFrom().x || boxRight.x < lastRight;
				} else {
					for (CLayoutInt ll = ptNewFrom.y; ll <= ptNew.y; ++ll) {
						const CLayout* pLayout = rLayoutMgr.SearchLineByLayoutY(ll);
						const CLayoutInt left = ll == ptNewFrom.y ? firstLeft : pLayout ? pLayout->GetIndent() : CLayoutInt(0);
						const CLayoutInt right = ll == ptNew.y ? ptNewX : pLayout ? pLayout->CalcLayoutWidth(rLayoutMgr) : CLayoutInt(0);
						out = left < right && (left < sRangeA.GetFrom().x || sRangeA.GetTo().x < right);
						if (out) break;
					}
				}
				ptOld = ptNew;
				if (out) {
					// 次の検索開始位置へシフト
					if (ptSkipped != ptNewFrom) {
						ptSkipped = ptNewFrom;
						v.selValid = false;
						v.caretL = CLayoutPoint(sRangeA.GetFrom().x, ptNewFrom.y + CLayoutInt(firstLeft < sRangeA.GetFrom().x ? 0 : 1));
					} else if (!bEmpty) {
						// 1.0.2（卡死测试）：単語単位の検索は、単語の途中から探してもその単語を見つける。折り返しをまたぐ単語等では、シフトした位置から
						// また同じ一致が見つかって、いつまでも終わらなかった（原版も止まらない）。その一致の後ろから探す
						v.selValid = false;
						v.caretL = v.sel.GetTo();
					}
					findNext();	// 長さ０の一致が続いたときは、選択したまま探すと 1 文字進む
					continue;
				}
				ptSkipped.reset();
			} else {
				// 普通の選択：物理座標をチェックしながら置換する
				lineCnt = rDocLineMgr.GetLineCount();
				CLogicPoint ptOldTmp;
				rLayoutMgr.LayoutToLogic(v.sel.GetTo(), &ptOldTmp);
				ptOld.x = CLayoutInt(static_cast<int>(ptOldTmp.x));
				ptOld.y = CLayoutInt(static_cast<int>(ptOldTmp.y));
				// 置換前の行の長さ(改行は１文字と数える)
				linOldLen = rDocLineMgr.GetLine(ptOldTmp.GetY2())->GetLengthWithoutEOL() + 1;
				// 行は範囲内？ 選択終点が行頭なら、その行は範囲に含まない
				if ((ptColLineP.y + linDif == static_cast<int>(ptOld.y) && (ptColLineP.x + colDif < static_cast<int>(ptOld.x) || ptColLineP.x == 0))
					|| ptColLineP.y + linDif < static_cast<int>(ptOld.y)) {
					break;
				}
			}
		}

		CLayoutPoint ptTmp(CLayoutInt(0), CLayoutInt(0));
		if (nPaste || !bRegularExp) {
			// 正規表現時は 後方参照($&)で実現するので、正規表現は除外
			if (target == ReplaceTarget::InsertBefore) {
				ptTmp.x = v.sel.GetTo().x - v.sel.GetFrom().x;
				ptTmp.y = v.sel.GetTo().y - v.sel.GetFrom().y;
				v.selValid = false;	// GetSelect().Clear(-1)
			} else if (target == ReplaceTarget::InsertAfter) {
				v.MoveCursor(v.AfterMatch());
				v.selValid = false;
			}
		}
		// 行削除 選択範囲を行全体に拡大。カーソル位置を行頭へ(正規表現でも実行)
		if (target == ReplaceTarget::DeleteLine) {
			CLogicPoint lineHome;
			rLayoutMgr.LayoutToLogic(v.sel.GetFrom(), &lineHome);
			lineHome.x = CLogicXInt(0);
			CLayoutRange selectFix;
			rLayoutMgr.LogicToLayout(lineHome, selectFix.GetFromPointer());
			lineHome.y++;
			rLayoutMgr.LogicToLayout(lineHome, selectFix.GetToPointer());
			v.AdjustCursorPos(selectFix.GetToPointer());
			v.sel = selectFix;
			v.selValid = true;
			v.MoveCursor(selectFix.GetFrom());
		}

		/* コマンドコードによる処理振り分け */
		if (nPaste) {
			if (!bColumnSelect) {
				v.InsText(szREPLACEKEY, bLineSelect);
			} else {
				v.PasteBox(szREPLACEKEY);
				ptBoxRight = v.ToLayout(CLogicPoint(v.caretP.x + nBoxFirstRow, v.caretP.y));
			}
			++r.count;
		} else if (target == ReplaceTarget::DeleteLine) {
			v.InsText(Text(), false);
			++r.count;
		} else if (bRegularExp) {
			// 物理行、物理行長、物理行での検索マッチ位置
			const CLayout* pcLayout = rLayoutMgr.SearchLineByLayoutY(v.sel.GetFrom().GetY2());
			const CDocLine* pcDocLine = pcLayout->GetDocLineRef();
			const WCHAR* pLine = pcDocLine->GetPtr();
			const CLogicInt nLogicLineNum = pcLayout->GetLogicLineNo();
			const CLogicInt nIdx = LineColumnToIndex(rLayoutMgr, pcLayout, v.sel.GetFrom().GetX2()) + pcLayout->GetLogicOffset();
			CLogicInt nLen = pcDocLine->GetLengthWithEOL();
			if (!bConsecutiveAll) {	// 一括置換
				// 選択範囲置換の場合は行内の選択範囲末尾まで置換範囲を縮める
				if (bSelectedArea) {
					if (bBeginBoxSelect) {
						const CLogicInt len = std::min(CLogicInt(boxRight.x + colDif), CLogicInt(static_cast<int>(ptOld.x)));
						if (nLen - pcDocLine->GetEol().GetLen() > len) {
							nLen = len;
						}
					} else {
						if (ptColLineP.y + linDif == static_cast<int>(ptOld.y)) {
							if (nLen - pcDocLine->GetEol().GetLen() > ptColLineP.x + colDif) {
								nLen = ptColLineP.GetX2() + CLogicInt(colDif);
							}
						}
					}
				}
			}
			const CRegexTimeLimit limit;	// 1.0.2（卡死测试）
			const int nReplace = cRegexp.Replace(pLine, nLen, nIdx);
			if (limit.IsTimedOut()) {
				r.timedOut = true;
				break;
			}
			if (nReplace) {
				r.count += nReplace;
				CLogicInt exTail(0);	// 置換せずに残す部分の長さ
				if (!bConsecutiveAll) {
					// 行単位での置換処理：選択範囲を物理行末までのばす
					rLayoutMgr.LogicToLayout(CLogicPoint(nLen, nLogicLineNum), v.sel.GetToPointer());
				} else {
					CLogicInt nIdxTo = nIdx + cRegexp.GetMatchLen();	// 検索文字列の末尾
					if (nIdx == nIdxTo) {
						// ０文字マッチの時：無限置換にならないように１文字進める
						if (nIdxTo < nLen) {
							nIdxTo += CLogicInt(CharSizeAt(pLine, nLen, nIdxTo));
						}
					}
					// \rを置換するとその後ろの\nが消えてしまう問題の対応：改行にかかっていたら、行全体を置換する
					if (nLen < nIdxTo + pcDocLine->GetEol().GetLen()) {
						nIdxTo = nLen;
					}
					exTail = nLen - nIdxTo;
					if (nIdxTo != nIdx + cRegexp.GetMatchLen()) {
						rLayoutMgr.LogicToLayout(CLogicPoint(nIdxTo, nLogicLineNum), v.sel.GetToPointer());
					}
				}
				if (bBeginBoxSelect) {
					ptOld = v.sel.GetTo();
					ptOld.x = CLayoutInt(static_cast<int>(nLen - exTail));
				} else {
					ptOld.x = CLayoutInt(static_cast<int>(nLen - exTail));
				}
				// 置換後文字列への書き換え(行末から検索文字列末尾までの文字を除く)
				const Text replaced(cRegexp.GetString(), cRegexp.GetStringLen() - exTail);
				v.InsText(replaced, false);
			}
		} else {
			v.InsText(szREPLACEKEY, false);
			++r.count;
		}

		// 挿入後の位置調整
		if (target == ReplaceTarget::InsertBefore) {
			v.caretL = v.caretL + ptTmp;	// SetCaretLayoutPos
			if (!bBeginBoxSelect) {
				v.caretP = v.ToLogicPt(v.caretL);	// SetCaretLogicPos
			}
		}
		// 最後に置換した位置を記憶
		ptLast = v.caretL;

		/* 置換後の位置を確認 */
		if (bSelectedArea) {
			// 検索→置換の行補正値取得
			if (bBeginBoxSelect) {
				colDif += v.caretP.x - static_cast<int>(ptOld.x);	// 矩形でもLogic
				linDif += static_cast<int>(rLayoutMgr.GetLineCount()) - lineCnt;
			} else {
				const CLogicPoint ptTmp2 = v.caretP;	// 置換後のカーソル位置
				const int linDif_thistime = rDocLineMgr.GetLineCount() - lineCnt;	// 今回置換での行数変化
				linDif += linDif_thistime;
				if (ptColLineP.y + linDif == ptTmp2.y) {
					// 最終行で置換した時、又は、置換の結果、選択エリア最終行まで到達した時
					colDif += ptTmp2.GetX2() - static_cast<int>(ptOld.x);
					// 行連結や改行の置換で、置換前後で行が異なってしまうときは行の長さで補正する
					if (linDif_thistime < 0 || ptTmp2.y != static_cast<int>(ptOld.y)) {
						colDif += linOldLen;
					}
				}
			}
		}

		/* 次を検索 */
		if (bColumnSelect) v.MoveCursor(ptBoxRight + ptTmp);	// 矩形を貼り付けた後のキャレットは、貼り付けた先頭にある
		ptPrevEnd = v.caretP;
		findNext();
	}
	EndEdit();

	/* テキスト選択解除 */
	v.selValid = false;
	/* カーソル・選択範囲復元 */
	const bool bStopped = r.canceled || r.timedOut;
	if (!bSelectedArea || bStopped) {
		// 最後に置換した文字列の右へ
		v.MoveCursor(ptLast);
	} else {
		if (bBeginBoxSelect) {
			sRangeA.GetToPointer()->y += linDif;
			if (sRangeA.GetTo().y < 0) sRangeA.SetToY(CLayoutInt(0));
		} else {
			ptColLineP.x += colDif;
			if (ptColLineP.x < 0) ptColLineP.x = 0;
			ptColLineP.y += linDif;
			if (ptColLineP.y < 0) ptColLineP.y = 0;
			rLayoutMgr.LogicToLayout(ptColLineP, sRangeA.GetToPointer());
		}
		if (sRangeA.GetFrom().y < sRangeA.GetTo().y || sRangeA.GetFrom().x < sRangeA.GetTo().x) {
			v.sel = sRangeA;
			v.selValid = true;
		}
		v.MoveCursor(sRangeA.GetTo());
	}
	r.view = v.Result();
	r.view.box = bBeginBoxSelect && v.selValid && bSelectedArea && !bStopped;
	return r;
}

ReplaceLayoutResult Document::ReplaceNextLayout(const Text& key, const Text& replacement, const ReplaceOptions& options,
												const ReplaceLayoutView& viewIn, ClipboardKind clip)
{
	auto& d = *m_impl;
	// 原版 Command_REPLACE は検索でキャレットを一致の位置へ動かしてから置き換えるので、取り消すと置換した位置に戻る
	const SuppressUndoCaret suppressUndoCaret(d);
	ReplaceLayoutResult r;
	r.view = viewIn;
	if (key.empty()) return r;
	PreparedPattern prepared(key, options.search);
	if (!prepared.ok) {
		r.status = SearchStatus::InvalidPattern;
		r.error = prepared.error;
		return r;
	}
	const bool bRegularExp = options.search.regularExpression;
	const ReplaceTarget target = options.target;
	const bool nPaste = options.paste && target != ReplaceTarget::DeleteLine;

	LayoutView<Impl> v(d, *this, prepared.pattern);
	v.caretL = ToCLayout(viewIn.caret);
	v.caretP = ToLogic(viewIn.caretLogic);	// ロジック位置は呼ぶ側が持っている値（原版では前の命令の値が残っていることがある）
	v.sel = CLayoutRange(ToCLayout(viewIn.selectFrom), ToCLayout(viewIn.selectTo));
	v.selValid = viewIn.selected;

	// 選択エリアがあれば、その先頭にカーソルを移す
	if (v.selValid) {
		if (viewIn.box) {
			v.MoveCursor(v.sel.GetFrom());
		} else {
			// Command_LEFT( false, false )：選択の始め（原版 Command_LEFT の選択解除）
			v.MoveCursor(v.sel.GetFrom());
		}
	}
	v.selValid = false;	// DisableSelectArea

	r.searchedFrom = FromLogic(v.ToLogicPt(v.caretL));
	r.status = v.SearchNext(false, options.searchAll, nPaste || !bRegularExp);
	if (!IsFound(r.status)) {
		r.view = v.Result();
		return r;
	}

	BeginEdit();
	CLayoutPoint ptTmp(CLayoutInt(0), CLayoutInt(0));
	if (nPaste || !bRegularExp) {
		if (target == ReplaceTarget::InsertBefore) {
			ptTmp = CLayoutPoint(v.sel.GetTo().x - v.sel.GetFrom().x, v.sel.GetTo().y - v.sel.GetFrom().y);
			v.selValid = false;
		} else if (target == ReplaceTarget::InsertAfter) {
			v.MoveCursor(v.AfterMatch());
			v.selValid = false;
		}
	}
	// 行削除 選択範囲を行全体に拡大。カーソル位置を行頭へ(正規表現でも実行)
	if (target == ReplaceTarget::DeleteLine) {
		CLogicPoint lineHome;
		d.layout.LayoutToLogic(v.sel.GetFrom(), &lineHome);
		lineHome.x = CLogicXInt(0);
		CLayoutRange selectFix;
		d.layout.LogicToLayout(lineHome, selectFix.GetFromPointer());
		lineHome.y++;
		d.layout.LogicToLayout(lineHome, selectFix.GetToPointer());
		v.AdjustCursorPos(selectFix.GetToPointer());
		v.sel = selectFix;
		v.selValid = true;
		v.MoveCursor(selectFix.GetFrom());
	}
	bool bReplaced = true;
	if (nPaste) {
		// Command_PASTE：矩形コピーは矩形貼り付け、行コピーはラインモード貼り付け
		const Text text = ReplaceKeyFor(*this, replacement, clip == ClipboardKind::Line, d.newLineEol);
		if (clip == ClipboardKind::Box) {
			v.PasteBox(text);
		} else {
			v.InsText(text, clip == ClipboardKind::Line);
		}
	} else if (target == ReplaceTarget::DeleteLine) {
		v.InsText(Text(), false);
	} else if (bRegularExp) {
		CBregexp cRegexp;
		if (!InitRegexp(nullptr, cRegexp, false)) {
			EndEdit();
			r.status = SearchStatus::InvalidPattern;
			r.error = u"regular expression library is not available";
			return r;
		}
		const CLayout* pcLayout = d.layout.SearchLineByLayoutY(v.sel.GetFrom().GetY2());
		const WCHAR* pLine = pcLayout->GetDocLineRef()->GetPtr();
		const CLogicInt nIdx = LineColumnToIndex(d.layout, pcLayout, v.sel.GetFrom().GetX2()) + pcLayout->GetLogicOffset();
		const CLogicInt nLen = pcLayout->GetDocLineRef()->GetLengthWithEOL();
		const Text rep2 = RegexReplacementFor(replacement, target);
		const int nFlag = options.search.matchCase ? CBregexp::optCaseSensitive : CBregexp::optNothing;
		cRegexp.Compile(key.c_str(), rep2.c_str(), nFlag);
		const CRegexTimeLimit limit;	// 1.0.2（卡死测试）
		if (cRegexp.Replace(pLine, nLen, nIdx)) {
			const CLogicInt matchLen = cRegexp.GetMatchLen();
			CLogicInt nIdxTo = nIdx + matchLen;
			if (matchLen == 0) {
				// ０文字マッチの時(無限置換にならないように１文字進める)
				if (nIdxTo < nLen) {
					nIdxTo += CLogicInt(CharSizeAt(pLine, nLen, nIdxTo));
				}
				d.layout.LogicToLayout(CLogicPoint(nIdxTo, pcLayout->GetLogicLineNo()), v.sel.GetToPointer());
			}
			CLogicInt colDiff = nLen - nIdxTo;
			// \rを置換するとその後ろの\nが消えてしまう問題の対応
			if (colDiff < pcLayout->GetDocLineRef()->GetEol().GetLen()) {
				colDiff = CLogicInt(0);
				d.layout.LogicToLayout(CLogicPoint(nLen, pcLayout->GetLogicLineNo()), v.sel.GetToPointer());
			}
			const Text replaced(cRegexp.GetString(), cRegexp.GetStringLen() - colDiff);
			v.InsText(replaced, false);
		} else if (limit.IsTimedOut()) {
			EndEdit();
			r.status = SearchStatus::TimedOut;
			r.view = v.Result();
			return r;
		} else {
			bReplaced = false;
		}
	} else {
		v.InsText(replacement, false);
	}
	if (bReplaced) r.count = 1;
	// 挿入後の検索開始位置を調整（レイアウト位置だけ。ロジック位置はそのまま）
	if (target == ReplaceTarget::InsertBefore) {
		v.caretL = v.caretL + ptTmp;
	}
	EndEdit();

	/* 次を検索 */
	r.searchedAgainFrom = FromLogic(v.ToLogicPt(v.caretL));
	r.next = v.SearchNext(false, options.searchAll, nPaste || !bRegularExp);
	r.view = v.Result();
	return r;
}

std::optional<Position> Document::JumpPosition(const JumpOptions& options) const
{
	const auto& d = *m_impl;
	if (d.layout.GetLineCount() == 0) return std::nullopt;	// ErrorBeep

	int nLineNum = options.lineNumber;
	if (!options.plsql) {
		if (nLineNum <= 0) nLineNum = 1;
		if (options.lineNumIsCRLF) {
			// 改行単位：その論理行の先頭
			if (d.lines.GetLineCount() <= nLineNum - 1) return EndPosition();
			return Position{ nLineNum - 1, 0 };
		}
		// 折り返し単位：そのレイアウト行の先頭
		if (nLineNum > d.layout.GetLineCount()) nLineNum = static_cast<int>(d.layout.GetLineCount());
		CLogicPoint pt;
		d.layout.LayoutToLogic(CLayoutPoint(CLayoutInt(0), CLayoutInt(nLineNum - 1)), &pt);
		return d.NormalizePosition(pt);
	}

	// PL/SQLコンパイルエラー行を処理する：ブロックの１行目から、有効な行（空行とコメントだけの行以外）を数える
	int nMode = 0;
	int nCurrentLine = 0;			// m_nPLSQL_E2 - 1（原版は常に 1）
	int nCommentBegin = 0;
	int nLineCount = options.plsqlBlockFirstLine - 1;
	if (!d.typeConfig.m_bLineNumIsCRLF) {
		// 行番号がレイアウト単位のとき：レイアウト位置→物理位置
		CLogicPoint ptPosXY;
		d.layout.LayoutToLogic(CLayoutPoint(CLayoutInt(0), CLayoutInt(nLineCount)), &ptPosXY);
		nLineCount = ptPosXY.y;
	}
	const bool bExtEol = ExtEolEnabled();
	for (; nLineCount < d.lines.GetLineCount(); ++nLineCount) {
		CLogicInt nLineLen;
		const WCHAR* pLine = d.lines.GetLine(CLogicInt(nLineCount))->GetDocLineStrWithEOL(&nLineLen);
		bool bValidLine = false;
		int i;
		for (i = 0; i < nLineLen; ++i) {
			if (L' ' != pLine[i] && WCODE::TAB != pLine[i]) break;
		}
		const int nBgn = i;
		for (i = nBgn; i < nLineLen; ++i) {
			if (20 == nMode) {			// シングルクォーテーション文字列読み込み中
				bValidLine = true;
				if (L'\'' == pLine[i] && !(i > 0 && L'\\' == pLine[i - 1])) {
					nMode = 0;
					continue;
				}
			} else if (21 == nMode) {	// ダブルクォーテーション文字列読み込み中
				bValidLine = true;
				if (L'"' == pLine[i] && !(i > 0 && L'\\' == pLine[i - 1])) {
					nMode = 0;
					continue;
				}
			} else if (8 == nMode) {	// コメント読み込み中
				if (i < nLineLen - 1 && L'*' == pLine[i] && L'/' == pLine[i + 1]) {
					if (nCommentBegin != 0) bValidLine = true;
					++i;
					nMode = 0;
					continue;
				}
			} else if (0 == nMode) {	// ノーマルモード
				if (L'\t' == pLine[i] || L' ' == pLine[i] || WCODE::IsLineDelimiter(pLine[i], bExtEol)) {
					continue;
				} else if (i < nLineLen - 1 && L'-' == pLine[i] && L'-' == pLine[i + 1]) {
					bValidLine = true;
					break;
				} else if (i < nLineLen - 1 && L'/' == pLine[i] && L'*' == pLine[i + 1]) {
					++i;
					nMode = 8;
					nCommentBegin = nLineCount;
					continue;
				} else if (L'\'' == pLine[i]) {
					nMode = 20;
					continue;
				} else if (L'"' == pLine[i]) {
					nMode = 21;
					continue;
				} else {
					bValidLine = true;
				}
			}
		}
		if (8 == nMode) {
			if (nCommentBegin != 0) bValidLine = true;
			// コメントブロック内の改行だけの行
			if (nBgn < nLineLen && WCODE::IsLineDelimiter(pLine[nBgn], bExtEol)) bValidLine = false;
		}
		if (bValidLine) {
			++nCurrentLine;
			if (nCurrentLine >= nLineNum) break;
		}
	}
	if (d.lines.GetLineCount() <= nLineCount) return EndPosition();
	return Position{ nLineCount, 0 };
}

namespace {

/*!
	単語単位で探すとき、一致した単語が検索語の何番目の単語か（原版 CEditView::IsSearchString。最初は 1）
*/
int WordIndexInKey(const Text& key, const WCHAR* pWord, int wordLength, bool bLoHiCase)
{
	const bool bExtEol = ExtEolEnabled();
	const auto fcmp = [bLoHiCase](const WCHAR* a, const WCHAR* b, size_t n) {
		return bLoHiCase ? wcsncmp(a, b, n) : _wcsnicmp(a, b, n);
	};
	int wordIndex = 0;
	const WCHAR* const searchKeyEnd = key.data() + key.size();
	for (const WCHAR* p = key.data(); p < searchKeyEnd;) {
		CLogicInt begin, end;
		if (CWordParse::WhereCurrentWord_2(p, CLogicInt(searchKeyEnd - p), CLogicInt(0), bExtEol, &begin, &end, nullptr, nullptr)
			&& begin == 0 && begin < end) {
			if (!WCODE::IsWordDelimiter(*p)) {
				++wordIndex;
				if (wordLength == end && 0 == fcmp(p, pWord, wordLength)) {
					return wordIndex;
				}
			}
			p += end;
		} else {
			p += CNativeW::GetSizeOfChar(p, searchKeyEnd - p, 0);
		}
	}
	return 1;
}

} // namespace

std::vector<SyntaxColorRun> Document::SyntaxColors(std::int32_t line)
{
	return SyntaxColors(line, -1, nullptr);
}

std::vector<SyntaxColorRun> Document::SyntaxColors(std::int32_t line, std::int32_t limit, std::int32_t* pScannedTo)
{
	auto& d = *m_impl;
	std::vector<SyntaxColorRun> result;
	if (pScannedTo) *pScannedTo = 0;
	const CDocLine* pDocLine = d.lines.GetLine(CLogicInt(line));
	if (!pDocLine) return result;

	d.ActivateColors();
	CColorStrategyPool* pool = CColorStrategyPool::getInstance();
	// 色分けしない设置时全部是テキスト（CEditView::GetColorIndex 的 IsSkipBeforeLayout）
	if (pScannedTo) *pScannedTo = pDocLine->GetLengthWithoutEOL();	// 下面提前返回时：整行都没有颜色
	if (pool->IsSkipBeforeLayout()) return result;

	// 逻辑行的第一个排版行：排版时记下的行首颜色（CEditView::GetColorIndex 的 pcLayoutLineFirst）
	CLayoutPoint ptLayout;
	d.layout.LogicToLayout(CLogicPoint(CLogicInt(0), CLogicInt(line)), &ptLayout);
	const CLayout* pcLayout = d.layout.SearchLineByLayoutY(ptLayout.GetY2());
	if (!pcLayout || pcLayout->GetDocLineRef() != pDocLine) return result;
	while (pcLayout->GetLogicOffset() != 0 && pcLayout->GetPrevLayout()) {
		pcLayout = pcLayout->GetPrevLayout();
	}

	const CStringRef cLineStr(pDocLine->GetPtr(), pDocLine->GetLengthWithEOL());
	const int nLenNoEol = pDocLine->GetLengthWithoutEOL();
	pool->NotifyOnStartScanLogic();
	CColorStrategy* pStrategy = pool->GetStrategyByColor(pcLayout->GetColorTypePrev());
	if (pStrategy) {
		pStrategy->InitStrategyStatus();
		pStrategy->SetStrategyColorInfo(pcLayout->GetColorInfo());
	}

	// SColorStrategyInfo::CheckChangeColor の「色終了」「色開始」と同じ順序で 1 文字ずつ調べる
	const int nStrategies = pool->GetStrategyCount();
	int nPos = 0;
	const int nStop = (limit < 0 || limit > nLenNoEol) ? nLenNoEol : limit;	// 性能第 5 步：只算到这里
	if (pScannedTo) *pScannedTo = nStop;
	while (nPos < nStop) {
		if (pStrategy && pStrategy->EndColor(cLineStr, nPos)) {
			pStrategy = nullptr;
		}
		if (!pStrategy) {
			for (int i = 0; i < nStrategies; ++i) {
				if (pool->GetStrategy(i)->BeginColor(cLineStr, nPos)) {
					pStrategy = pool->GetStrategy(i);
					break;
				}
			}
		}
		const int nNext = nPos + std::max<int>(1, CNativeW::GetSizeOfChar(cLineStr.GetPtr(), cLineStr.GetLength(), nPos));
		const int nColor = ToColorInfoArrIndex(CColorStrategy::GetStrategyColorSafe(pStrategy));
		if (nColor != COLORIDX_TEXT) {
			const auto color = static_cast<std::uint8_t>(nColor);
			if (!result.empty() && result.back().to == nPos && result.back().color == color) {
				result.back().to = std::min(nNext, nLenNoEol);
			} else {
				result.push_back(SyntaxColorRun{ nPos, std::min(nNext, nLenNoEol), color });
			}
		}
		nPos = nNext;
	}
	if (pScannedTo) *pScannedTo = std::min(nPos, nLenNoEol);
	return result;
}

void Document::Impl::RestartColorTime(const sakura_regex_budget& time)
{
	if (regexKeyword) regexKeyword->RestartTime(time);
	if (searchMarkCache && !searchMarkCache->time.timed_out) searchMarkCache->time = time;
}

void Document::BeginColoring()
{
	m_impl->RestartColorTime(RegexPaintBudget());
}

bool Document::HasSlowRegexKeyword() const
{
	const auto& d = *m_impl;
	return d.regexKeyword && d.regexKeyword->HasTimedOutKeyword();
}

std::vector<SearchMark> Document::SearchMarks(std::int32_t line, const Text& key, const SearchOptions& options)
{
	auto& d = *m_impl;
	std::vector<SearchMark> result;
	const CDocLine* pDocLine = d.lines.GetLine(CLogicInt(line));
	if (!pDocLine || key.empty()) return result;

	// チェックが付いている検索文字列色（CColor_Found::OnStartScanLogic）
	std::vector<std::uint8_t> colors;
	for (int color = COLORIDX_SEARCH; color <= COLORIDX_SEARCHTAIL; ++color) {
		if (d.typeConfig.m_ColorInfoArr[color].m_bDisp) colors.push_back(static_cast<std::uint8_t>(color));
	}
	if (colors.empty()) return result;

	auto& cache = d.searchMarkCache;
	if (!cache || cache->key != key || cache->options.regularExpression != options.regularExpression
		|| cache->options.matchCase != options.matchCase || cache->options.wholeWord != options.wholeWord) {
		cache = std::make_shared<SearchMarkCache>();
		cache->key = key;
		cache->options = options;
		cache->prepared = std::make_unique<PreparedPattern>(key, options);
	}
	if (!cache->prepared->ok || cache->time.timed_out) return result;

	const CRegexTimeScope timeScope(cache->time);	// 1.0.2（卡死测试）：画面を描くたびに探すので、時間のかかる式は色を付けるのをやめる
	const CLineMatchFinder finder(cache->prepared->pattern, cache->prepared->pattern.GetRegexp());
	const WCHAR* pLine = pDocLine->GetPtr();
	const int nLen = pDocLine->GetLengthWithEOL();
	const bool bWordOnly = options.wholeWord && !options.regularExpression;
	int nStart = 0;
	while (nStart < nLen) {
		const auto m = finder.Find(pLine, nLen, nStart);
		if (!m) break;
		if (0 < m->nLength) {
			const int n = bWordOnly ? WordIndexInKey(key, pLine + m->nIndex, m->nLength, options.matchCase) : 1;
			result.push_back(SearchMark{ m->nIndex, m->nIndex + m->nLength, colors[(n - 1) % colors.size()] });
		}
		nStart = CLineMatchFinder::GetNextStart(pLine, nLen, *m);
	}
	return result;
}

std::optional<Range> Document::WordRangeAt(const Position& position) const
{
	const auto& d = *m_impl;
	if (!d.IsValidPosition(position) || d.lines.GetLineCount() <= position.line) return std::nullopt;
	CLogicInt nFrom, nTo;
	if (!CSearchAgent(const_cast<CDocLineMgr*>(&d.lines)).WhereCurrentWord(
			CLogicInt(position.line), CLogicInt(position.column), &nFrom, &nTo, nullptr, nullptr)) {
		return std::nullopt;
	}
	return Range{ Position{ position.line, nFrom }, Position{ position.line, nTo } };
}

std::optional<Range> Document::UrlRangeAt(const Position& position, Text* pOpen)
{
	auto& d = *m_impl;
	if (!d.IsValidPosition(position)) return std::nullopt;
	const CDocLine* pDocLine = d.lines.GetLine(CLogicInt(position.line));
	if (!pDocLine) return std::nullopt;
	d.ActivateColors();	// 正規表現キーワードの準備
	const auto& type = d.typeConfig;
	const bool bDispUrl = type.m_ColorInfoArr[COLORIDX_URL].m_bDisp;
	bool bUseRegexKeyword = false;	// URL色指定の正規表現キーワードがある
	if (type.m_bUseRegexKeyword && d.regexKeyword) {
		const WCHAR* pKeyword = type.m_RegexKeywordList;
		for (int i = 0; i < MAX_REGEX_KEYWORD && *pKeyword; i++) {
			if (type.m_RegexKeywordArr[i].m_nColorIndex == COLORIDX_URL) bUseRegexKeyword = true;
			pKeyword += wcslen(pKeyword) + 1;
		}
	}
	if (!bDispUrl && !bUseRegexKeyword) return std::nullopt;
	if (bUseRegexKeyword) d.regexKeyword->RegexKeyLineStart();

	const WCHAR* pLine = pDocLine->GetPtr();
	const int nLineLen = pDocLine->GetLengthWithEOL();
	int nUrlLen = 0;
	for (int i = std::max(0, position.column - _MAX_PATH); i <= position.column && i < nLineLen; ) {
		int nMatchColor = 0;
		bool bMatch = bUseRegexKeyword
			&& d.regexKeyword->RegexIsKeyword(CStringRef(pLine, nLineLen), i, &nUrlLen, &nMatchColor)
			&& nMatchColor == COLORIDX_URL;
		if (!bMatch) {
			bMatch = bDispUrl && (i == 0 || !IS_KEYWORD_CHAR(pLine[i - 1]))
				&& IsURL(&pLine[i], static_cast<size_t>(nLineLen - i), &nUrlLen);
		}
		if (!bMatch || nUrlLen <= 0) {
			++i;
			continue;
		}
		if (i + nUrlLen <= position.column) {
			i += nUrlLen;
			continue;
		}
		if (pOpen) {
			const Text url(&pLine[i], nUrlLen);
			const auto startsWith = [&](const WCHAR* prefix, size_t length) {
				return url.length() >= length && _wcsnicmp(url.c_str(), prefix, length) == 0;
			};
			if (IsMailAddress(url.c_str(), url.length(), nullptr)) *pOpen = u"mailto:" + url;
			else if (startsWith(LTEXT("ttp://"), 6)) *pOpen = u"h" + url;	//抑止URL
			else if (startsWith(LTEXT("tp://"), 5)) *pOpen = u"ht" + url;	//抑止URL
			else *pOpen = url;
		}
		return Range{ Position{ position.line, i }, Position{ position.line, i + nUrlLen } };
	}
	return std::nullopt;
}

} // namespace sakura::core
