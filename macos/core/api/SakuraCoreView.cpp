/*! @file
	@brief Mac 版核心库的对外接口の実装：カーソル移動の目標・モード・アウトライン解析・対括弧・ブックマーク・インクリメンタルサーチ・DIFF差分表示・入力補完・マクロ・印刷

	第 110 步（代码整理第 4 轮）で SakuraCore.cpp から分けた。内容はそのまま、場所だけ移した。
	全体の説明は SakuraCore.cpp の先頭、共通で使うものは SakuraCoreImpl.h。
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "StdAfx.h"
#include "SakuraCoreImpl.h"

namespace sakura::core {

// ---------------------------------------------------------------------------
// 光标移动的目标（第 34 步）
// ---------------------------------------------------------------------------

std::optional<Position> Document::WordMoveTarget(const Position& position, bool left) const
{
	const auto& d = *m_impl;
	if (!d.IsValidPosition(position) || d.lines.GetLineCount() <= position.line) return std::nullopt;
	CLogicInt nNew;
	if (!CSearchAgent(const_cast<CDocLineMgr*>(&d.lines)).PrevOrNextWord(CLogicInt(position.line), CLogicInt(position.column),
			&nNew, left ? TRUE : FALSE, GetDllShareData().m_Common.m_sGeneral.m_bStopsBothEndsWhenSearchWord ? TRUE : FALSE)) {
		return std::nullopt;
	}
	return Position{ position.line, nNew };
}

std::optional<std::int32_t> Document::ParagraphTarget(std::int32_t line, bool next) const
{
	const auto& d = *m_impl;
	const bool bStopsBothEnds = GetDllShareData().m_Common.m_sGeneral.m_bStopsBothEndsWhenSearchParagraph;
	auto getLine = [&d](std::int32_t y) -> const CDocLine* { return 0 <= y ? d.lines.GetLine(CLogicInt(y)) : nullptr; };
	const CDocLine* pcDocLine;
	if (next) {
		// 原版 Command_GONEXTPARAGRAPH
		int nCaretPointer = 0;
		bool bFirstEmpty = false;
		if ((pcDocLine = getLine(line + nCaretPointer)) != nullptr) {
			bFirstEmpty = pcDocLine->IsEmptyLine();
			nCaretPointer++;
		} else {
			return std::nullopt;	// EOF 行
		}
		while ((pcDocLine = getLine(line + nCaretPointer)) != nullptr && pcDocLine->IsEmptyLine() == bFirstEmpty) {
			nCaretPointer++;
		}
		if (!bFirstEmpty && !bStopsBothEnds) {
			while ((pcDocLine = getLine(line + nCaretPointer)) != nullptr && pcDocLine->IsEmptyLine()) {
				nCaretPointer++;
			}
		}
		return line + nCaretPointer;
	}
	// 原版 Command_GOPREVPARAGRAPH
	int nCaretPointer = -1;
	bool bFirstEmpty;
	if ((pcDocLine = getLine(line + nCaretPointer)) != nullptr) {
		bFirstEmpty = pcDocLine->IsEmptyLine();
	} else {
		bFirstEmpty = true;
	}
	nCaretPointer--;
	while ((pcDocLine = getLine(line + nCaretPointer)) != nullptr && pcDocLine->IsEmptyLine() == bFirstEmpty) {
		nCaretPointer--;
	}
	if (bFirstEmpty) {
		if (!bStopsBothEnds) {
			while ((pcDocLine = getLine(line + nCaretPointer)) != nullptr && !pcDocLine->IsEmptyLine()) {
				nCaretPointer--;
			}
		}
		nCaretPointer++;	// 空行の最上行（段落の末端の次の行）で止まる
	} else {
		nCaretPointer++;
	}
	if (line + nCaretPointer < 0) return std::nullopt;
	return line + nCaretPointer;
}

std::optional<Document::ModifiedLineJump> Document::ModifiedLineTarget(const Position& position, bool next) const
{
	const auto& d = *m_impl;
	const int nSaveSeq = d.opeBuf.GetNoModifiedSeq();
	const bool bSearchAll = GetDllShareData().m_Common.m_sSearch.m_bSearchAll;
	auto isModified = [nSaveSeq](const CDocLine* p) { return CModifyVisitor().IsLineModified(p, nSaveSeq); };
	const int nLineCount = d.lines.GetLineCount();
	const CLogicPoint ptCaret(position.column, position.line);
	auto at = [](CLogicInt x, CLogicInt y, bool wrapped) { return ModifiedLineJump{ Position{ y, x }, wrapped }; };

	if (next) {
		// 原版 Command_MODIFYLINE_NEXT
		const CLogicInt nYOld = CLogicInt(position.line);
		CLogicPoint ptXY(0, nYOld);
		const CDocLine* pcDocLine = d.lines.GetLine(ptXY.GetY2());
		bool bModified = false;
		if (nLineCount == 0) return std::nullopt;
		if (pcDocLine) {
			bModified = isModified(pcDocLine);
			ptXY.y++;
			pcDocLine = pcDocLine->GetNextLine();
		}
		for (int n = 0; n < 2; n++) {
			while (pcDocLine) {
				if (isModified(pcDocLine) != bModified || (0 == ptXY.y && isModified(pcDocLine))) {
					return at(ptXY.x, ptXY.y, nYOld >= ptXY.GetY2());
				}
				ptXY.y++;
				pcDocLine = pcDocLine->GetNextLine();
			}
			if (n == 0 && bModified) {
				const CDocLine* pcDocLineLast = d.lines.GetDocLineBottom();
				bool bSkip = false;
				CLogicPoint pos;
				if (pcDocLineLast != nullptr) {
					if (pcDocLineLast->GetEol().IsNone()) {
						// ぶら下がり[EOF]
						pos.x = pcDocLineLast->GetLengthWithoutEOL();
						pos.y = CLogicInt(nLineCount - 1);
						if (ptCaret == pos) bSkip = true;
					} else {
						pos = ptXY;	// 単独[EOF]
					}
				} else {
					bSkip = true;
				}
				if (!bSkip) return at(pos.x, pos.y, false);
			}
			if (n == 0) {
				ptXY.y = CLogicInt(0);
				pcDocLine = d.lines.GetLine(ptXY.GetY2());
				bModified = false;
			}
			if (!bSearchAll) break;
		}
		return std::nullopt;
	}

	// 原版 Command_MODIFYLINE_PREV
	CLogicPoint ptXY(0, CLogicInt(position.line));
	CLogicInt nYOld2 = ptXY.y;
	const CDocLine* pcDocLine = d.lines.GetLine(ptXY.GetY2());
	bool bModified = false;
	bool bLast = false;
	if (pcDocLine == nullptr) {
		// [EOF]
		const CDocLine* pcDocLineLast = d.lines.GetLine(ptXY.GetY2() - 1);
		if (nullptr == pcDocLineLast) return std::nullopt;	// 1行もない
		ptXY.y--;
		pcDocLine = pcDocLineLast;
		bLast = true;
	}
	if (!bLast) {
		const CDocLine* pcDocLineLast = d.lines.GetDocLineBottom();
		if (pcDocLineLast != nullptr && pcDocLineLast->GetEol().IsNone()) {
			CLogicPoint pos;
			pos.x = pcDocLine->GetLengthWithoutEOL();
			pos.y = CLogicInt(nLineCount - 1);
			if (ptCaret == pos) bLast = true;	// ぶら下がり[EOF]の位置だった
		}
	}
	bModified = isModified(pcDocLine);
	nYOld2 = ptXY.y;
	ptXY.y--;
	pcDocLine = pcDocLine->GetPrevLine();
	if (pcDocLine && !bLast) {
		bModified = isModified(pcDocLine);
		nYOld2 = ptXY.y;
		ptXY.y--;
		pcDocLine = pcDocLine->GetPrevLine();
	}
	for (int n = 0; n < 2; n++) {
		while (pcDocLine) {
			if (isModified(pcDocLine) != bModified) {
				// 検出された位置の1行後ろ(MODIFYLINE_NEXTと同じ位置)に止まる
				return at(CLogicInt(0), nYOld2, n == 1);
			}
			nYOld2 = ptXY.y;
			ptXY.y--;
			pcDocLine = pcDocLine->GetPrevLine();
		}
		if (n == 0) {
			// 先頭行チェック
			const CDocLine* pcDocLineTemp = d.lines.GetDocLineTop();
			if (pcDocLineTemp && isModified(pcDocLineTemp) && ptCaret != CLogicPoint(0, 0)) {
				return at(CLogicInt(0), CLogicInt(0), false);
			}
			ptXY.y = CLogicInt(nLineCount - 1);
			nYOld2 = ptXY.y;
			pcDocLine = d.lines.GetLine(ptXY.GetY2());
			bModified = false;
		}
		if (!bSearchAll) break;
		if (n == 0) {
			const CDocLine* pcDocLineTemp = d.lines.GetDocLineBottom();
			if (pcDocLineTemp && isModified(pcDocLineTemp)) {
				// 最終行が変更行の場合は、[EOF]に止まる
				CLogicPoint pos;
				if (pcDocLineTemp->GetEol().IsValid()) {
					pos.x = CLogicInt(0);
					pos.y = CLogicInt(nLineCount);
				} else {
					pos.x = pcDocLineTemp->GetLengthWithoutEOL();
					pos.y = CLogicInt(nLineCount - 1);
				}
				if (ptCaret != pos) return at(pos.x, pos.y, true);
			}
		}
	}
	return std::nullopt;
}

std::int32_t Document::IndentEnd(std::int32_t line, std::int32_t from, std::int32_t to) const
{
	const auto& d = *m_impl;
	const CDocLine* pDocLine = (0 <= line) ? d.lines.GetLine(CLogicInt(line)) : nullptr;
	if (pDocLine == nullptr) return from;
	const WCHAR* pLine = pDocLine->GetPtr();
	const int nLen = std::min<int>(to, pDocLine->GetLengthWithEOL());
	const bool bZenSpace = d.typeConfig.m_bAutoIndent_ZENSPACE;
	const bool bExtEol = GetDllShareData().m_Common.m_sEdit.m_bEnableExtEol;
	// 原版 Command_GOLINETOP：空白或TAB以外的第一个字。只有空白和换行时是行头
	for (int i = std::max(0, from); i < nLen; ++i) {
		if (WCODE::IsIndentChar(pLine[i], bZenSpace)) continue;
		if (WCODE::IsLineDelimiter(pLine[i], bExtEol)) return from;
		return i;
	}
	return from;
}

// ----- 模式（第 34 步） -----

bool Document::IsInsertMode() const { return m_impl->insertMode; }
void Document::SetInsertMode(bool insert) { m_impl->insertMode = insert; }

Result Document::OverwriteText(const Position& at, const Text& text, Position* pNewCaret)
{
	auto& d = *m_impl;
	if (!d.IsValidPosition(at)) return Result::InvalidArgument;
	const auto& sEdit = GetDllShareData().m_Common.m_sEdit;
	const bool bExtEol = sEdit.m_bEnableExtEol;
	Position caret = at;
	Result result = Result::Ok;
	BeginEdit();
	for (size_t i = 0; i < text.size() && result == Result::Ok; ) {
		size_t n = CNativeW::GetSizeOfChar(text.data(), text.size(), i);
		if (n == 0) n = 1;
		const Text input = text.substr(i, n);
		i += n;
		// 改行は上書き削除しない（原版 Command_WCHAR：改行のときは DelCharForOverwrite を通らない）
		if (!WCODE::IsLineDelimiter(input[0], bExtEol)) {
			// 原版 DelCharForOverwrite
			bool bEol = false;
			bool bDelete = true;
			int nDelLen = 0;
			int nKetaDiff = 0;
			int nKetaAfterIns = 0;
			CLayoutPoint ptLayout;
			d.layout.LogicToLayout(ToLogic(caret), &ptLayout);
			const CLayout* pcLayout = d.layout.SearchLineByLayoutY(ptLayout.GetY2());
			const CDocLine* pcDocLine = d.lines.GetLine(CLogicInt(caret.line));
			if (pcLayout != nullptr && pcDocLine != nullptr) {
				// 指定された桁に対応する行のデータ内の位置
				const int nIdxTo = caret.column - static_cast<int>(pcLayout->GetLogicOffset());
				if (nIdxTo >= static_cast<int>(pcLayout->GetLengthWithoutEOL())) {
					bEol = true;	// 現在位置は改行または折り返し以後
					if (pcLayout->GetLayoutEol().IsValid() && sEdit.m_bNotOverWriteCRLF) {
						bDelete = false;	// 改行は上書きしない
					}
				} else if (sEdit.m_bOverWriteFixMode) {
					// 文字幅に合わせてスペースを詰める
					const CStringRef line = pcDocLine->GetStringRefWithEOL();
					size_t nPos = caret.column;
					if (line.At(nPos) != WCODE::TAB) {
						const int nKetaBefore = static_cast<int>((Int)CNativeW::GetKetaOfChar(line, nPos));
						const int nKetaAfter = static_cast<int>((Int)CNativeW::GetKetaOfChar(input.data(), input.size(), 0));
						nKetaDiff = nKetaBefore - nKetaAfter;
						nPos += CNativeW::GetSizeOfChar(line.GetPtr(), line.GetLength(), nPos);
						nDelLen = 1;
						if (nKetaDiff < 0 && nPos < static_cast<size_t>(line.GetLength())) {
							const WCHAR c = line.At(nPos);
							if (c != WCODE::TAB && !WCODE::IsLineDelimiter(c, bExtEol)) {
								nDelLen = 2;
								const int nKetaBefore2 = static_cast<int>((Int)CNativeW::GetKetaOfChar(line, nPos));
								nKetaAfterIns = nKetaBefore + nKetaBefore2 - nKetaAfter;
							}
						}
					}
				}
			}
			if (bDelete && pcDocLine != nullptr) {
				// 上書きモードなので、現在位置の文字を１文字消去（行末では改行を消す。Command_DELETE と同じ）
				const CStringRef line = pcDocLine->GetStringRefWithEOL();
				const size_t nLength = static_cast<size_t>(line.GetLength());
				size_t nEnd = caret.column;
				const int nCount = bEol ? 1 : std::max(1, nDelLen);
				for (int k = 0; k < nCount && nEnd < nLength; ++k) {
					nEnd += std::max<size_t>(1, CNativeW::GetSizeOfChar(line.GetPtr(), line.GetLength(), nEnd));
				}
				Range range{ caret, caret };
				if (static_cast<size_t>(pcDocLine->GetLengthWithoutEOL()) < nEnd) {
					range.to = Position{ caret.line + 1, 0 };	// 改行を削除
				} else {
					range.to = Position{ caret.line, static_cast<std::int32_t>(nEnd) };
				}
				if (range.from.line != range.to.line || range.from.column != range.to.column) {
					result = Delete(range);
				}
				// 削った幅の分の空白（入力した文字の後ろに残る）
				const int nSpaces = std::max(0, nKetaDiff) + std::max(0, nKetaAfterIns);
				if (result == Result::Ok && 0 < nSpaces) {
					result = Insert(caret, Text(static_cast<size_t>(nSpaces), u' '));
				}
			}
		}
		if (result == Result::Ok) result = Insert(caret, input, &caret);
	}
	EndEdit();
	if (pNewCaret) *pNewCaret = caret;
	return result;
}

Document::WrapAction Document::WrapWindowWidthAction(std::int32_t width) const
{
	// 原版 CEditView::GetWrapMode。現在の幅に合わせるのを最優先に．
	//	基本動作： 設定値→ウィンドウ幅
	//		→(ウィンドウ幅と合っていなければ)→ウィンドウ幅→上へ戻る
	//		→(ウィンドウ幅と合っていたら)→最大値→設定値
	//		ただし，最大値==設定値の場合には最大値→設定値の遷移が省略されて上に戻る
	const auto& d = *m_impl;
	const std::int32_t nCurrent = static_cast<std::int32_t>((Int)d.layout.GetMaxLineKetas());
	const std::int32_t nType = static_cast<std::int32_t>((Int)d.typeConfig.m_nMaxLineKetas);
	const std::int32_t nWindow = WrapColumnsForWidth(width);
	if (nCurrent == nWindow) {
		return { WrapAction::Full, MAXLINEKETAS };	// 1) 現在の折り返し幅==ウィンドウ幅 : 最大値
	}
	// 2) 現在の折り返し幅!=ウィンドウ幅
	// 原版は MINLINEKETAS > m_nViewColNum - GetWrapOverhang()（ぶら下げ余白を引いた幅が MINLINEKETAS 桁に足りない）。
	// WrapColumnsForWidth は MINLINEKETAS で切り上げるので、1 桁広い幅でも MINLINEKETAS なら足りない
	if (nWindow == MINLINEKETAS && WrapColumnsForWidth(width + CharWidth()) == MINLINEKETAS) {
		// 3) ウィンドウ幅が極端に狭い場合
		if (nCurrent != MAXLINEKETAS) return { WrapAction::Full, MAXLINEKETAS };	// 4) 折り返し幅!=最大値 : 最大値
		if (nType == MAXLINEKETAS) return { WrapAction::None, nCurrent };		// 6) 最大値==設定値 : 変更不能
		return { WrapAction::Setting, nType };				// 7) 最大値!=設定値 : 設定値
	}
	// 8) ウィンドウ幅が十分にある
	if (nCurrent == MAXLINEKETAS && nType != MAXLINEKETAS) {
		return { WrapAction::Setting, nType };	// 9) a) 最大値!=設定値 : 設定値
	}
	return { WrapAction::Window, nWindow };	// b) c) ウィンドウ幅
}

std::optional<std::int32_t> Document::WrapWindowWidthColumns(std::int32_t width) const
{
	const auto action = WrapWindowWidthAction(width);
	if (action.kind == WrapAction::None) return std::nullopt;
	return action.columns;
}

// ----- アウトライン解析（第 42 步） -----

OutlineResult Document::AnalyzeOutline(OutlineType requested)
{
	auto& d = *m_impl;
	const Text& path = d.info.path;
	CFuncInfoArr cFuncInfoArr;
	sakura::wstring sTitleOverride;	// ルールファイルによるダイアログタイトル上書き

	// 以下与 Command_FUNCLIST 相同
	EOutlineType nOutlineType = EOutlineType(ResolveOutlineType(requested));
	COutlineDocRef docRef{ d.lines, d.layout, { d.typeConfig }, { path.c_str() }, { d.newLineEol } };
	CDocOutline cDocOutline(&docRef);
	int nListType = nOutlineType;
	switch (nOutlineType) {
	case OUTLINE_C:			// C/C++ は MakeFuncList_C
	case OUTLINE_C_CPP:
	case OUTLINE_CPP:
		cDocOutline.MakeFuncList_C(&cFuncInfoArr, nOutlineType, path.c_str());
		nListType = nOutlineType; // 変更された可能性あり
		break;
	case OUTLINE_PLSQL:		cDocOutline.MakeFuncList_PLSQL(&cFuncInfoArr); break;
	case OUTLINE_JAVA:		cDocOutline.MakeFuncList_Java(&cFuncInfoArr); break;
	case OUTLINE_COBOL:		cDocOutline.MakeTopicList_cobol(&cFuncInfoArr); break;
	case OUTLINE_ASM:		cDocOutline.MakeTopicList_asm(&cFuncInfoArr); break;
	case OUTLINE_PERL:		cDocOutline.MakeFuncList_Perl(&cFuncInfoArr); break;
	case OUTLINE_VB:		cDocOutline.MakeFuncList_VisualBasic(&cFuncInfoArr); break;
	case OUTLINE_WZTXT:		cDocOutline.MakeTopicList_wztxt(&cFuncInfoArr); break;
	case OUTLINE_HTML:		cDocOutline.MakeTopicList_html(&cFuncInfoArr, false); break;
	case OUTLINE_TEX:		cDocOutline.MakeTopicList_tex(&cFuncInfoArr); break;
	case OUTLINE_BOOKMARK:	cDocOutline.MakeFuncList_BookMark(&cFuncInfoArr); break;
	case OUTLINE_FILE:
		// ルールファイルが Shift_JIS としても読めない（BOM のない UTF-8 等）と原版は CError_TextEncoding を投げたまま
		// （捕まえる所がない）。Mac 版はルールファイルが読めないときと同じに項目なしにする
		try {
			cDocOutline.MakeFuncList_RuleFile(&cFuncInfoArr, sTitleOverride);
		} catch (...) {
			cFuncInfoArr.Empty();
			sTitleOverride.clear();
		}
		break;
	case OUTLINE_PYTHON:	cDocOutline.MakeFuncList_python(&cFuncInfoArr); break;
	case OUTLINE_ERLANG:	cDocOutline.MakeFuncList_Erlang(&cFuncInfoArr); break;
	case OUTLINE_XML:		cDocOutline.MakeTopicList_html(&cFuncInfoArr, true); break;
	case OUTLINE_FILETREE:	/* 特に何もしない */ break;
	case OUTLINE_TEXT:
	default:
		// プラグインのアウトライン解析は Mac 版にはない（DLL プラグインは偏离项 9）
		cDocOutline.MakeTopicList_txt(&cFuncInfoArr);
		break;
	}
	/* 解析対象ファイル名 */
	cFuncInfoArr.m_szFilePath = path.c_str();

	// 関数リストマーク（CDlgFuncList::SetDocLineFuncList）
	if (nOutlineType != OUTLINE_BOOKMARK && nOutlineType != OUTLINE_FILETREE) {
		CFuncListManager().ResetAllFucListMark(&d.lines, false);
		for (const CFuncInfo* pcFuncInfo : cFuncInfoArr) {
			if (0 < pcFuncInfo->m_nFuncLineCRLF) {
				if (CDocLine* pcDocLine = d.lines.GetLine(pcFuncInfo->m_nFuncLineCRLF - 1)) {
					CFuncListManager().SetLineFuncList(pcDocLine, true);
				}
			}
		}
	}

	// ソートの設定は共通設定の今のタイプ別設定（CDlgFuncList の m_type）
	auto type = std::make_unique<STypeConfig>();
	if (!CDocTypeManager().GetTypeConfig(CTypeConfig(d.info.typeIndex), *type)) {
		*type = d.typeConfig;
	}
	return BuildOutlineView(cFuncInfoArr, nOutlineType, nListType, Text(sTitleOverride.c_str()),
		d.typeConfig.m_bLineNumIsCRLF, type->m_nOutlineSortType, type->m_nOutlineSortCol, type->m_bOutlineSortDesc);
}

OutlineType Document::ResolveOutlineType(OutlineType requested) const
{
	EOutlineType nOutlineType = EOutlineType(requested);
	if (nOutlineType == OUTLINE_DEFAULT) {
		/* タイプ別に設定されたアウトライン解析方法 */
		nOutlineType = m_impl->typeConfig.m_eDefaultOutline;
		// C/C++はファイル名(拡張子)により追加判定する
		if (nOutlineType == OUTLINE_C_CPP) {
			nOutlineType = GetCLangOutlineType(m_impl->info.path.c_str());
		}
	}
	return OutlineType(nOutlineType);
}

std::int32_t Document::FindFuncListMark(std::int32_t line, bool forward, bool searchAll, bool* pWrapped) const
{
	// 原版 Command_FUNCLIST_NEXT / Command_FUNCLIST_PREV
	const auto& d = *m_impl;
	const int nYOld = line;
	CLogicInt y(line);
	for (int n = 0; n < 2; n++) {
		CLogicInt found(0);
		if (CFuncListManager().SearchFuncListMark(&d.lines, y, forward ? SEARCH_FORWARD : SEARCH_BACKWARD, &found)) {
			if (pWrapped) *pWrapped = forward ? (nYOld >= found) : (nYOld <= found);
			return found;
		}
		if (!searchAll) {
			break;
		}
		y = forward ? CLogicInt(-1) : d.lines.GetLineCount();
	}
	if (pWrapped) *pWrapped = false;
	return -1;
}

bool Document::HasFuncListMark(std::int32_t line) const
{
	const CDocLine* pcDocLine = m_impl->lines.GetLine(CLogicInt(line));
	return pcDocLine && CFuncListManager().GetLineFuncList(pcDocLine);
}

// ----- 対括弧（第 44 步。原版 view/CEditView_Paint_Bracket.cpp） -----

namespace {

//! 対括弧の対応表（原版 g_aKakkos）
struct KakkoPair { WCHAR open; WCHAR close; };
constexpr KakkoPair kKakkos[] = {
	// 半角
	{ u'(', u')' }, { u'[', u']' }, { u'{', u'}' }, { u'<', u'>' }, { u'｢', u'｣' },
	// 全角
	{ u'【', u'】' }, { u'『', u'』' }, { u'「', u'」' }, { u'＜', u'＞' }, { u'≪', u'≫' }, { u'《', u'》' },
	{ u'（', u'）' }, { u'〈', u'〉' }, { u'｛', u'｝' }, { u'〔', u'〕' }, { u'［', u'］' }, { u'“', u'”' }, { u'〝', u'〟' },
};

} // namespace

bool IsBracketChar(char16_t ch)
{
	// 原版 CEditView::IsBracket
	for (const auto& k : kKakkos) {
		if (ch == static_cast<char16_t>(k.open) || ch == static_cast<char16_t>(k.close)) return true;
	}
	return false;
}

std::optional<Document::BracketMatch> Document::FindBracketPair(const Position& caret, bool checkPrev,
																 std::optional<BracketSearchArea> area) const
{
	// 原版 CEditView::SearchBracket・SearchBracketForward・SearchBracketBackward。
	// area が無いのは mode の bit0（表示領域外を調べる）が 1 のとき
	auto& d = *m_impl;
	CLogicPoint ptPos = ToLogic(caret);
	const CDocLine* pLine = d.lines.GetLine(ptPos.GetY2());
	CLogicInt len;
	const WCHAR* cline = CDocLine::GetDocLineStrWithEOL_Safe(pLine, &len);
	if (cline == nullptr) return std::nullopt;	// 最後の行に本文がない場合
	if (ptPos.x > len) return std::nullopt;

	auto forward = [&](CLogicPoint pt, WCHAR upChar, WCHAR dnChar) -> std::optional<Position> {
		CLayoutPoint ptColLine;
		d.layout.LogicToLayout(pt, &ptColLine);
		std::int64_t nSearchNum = area ? std::int64_t(area->bottom) - ptColLine.GetY2() : 0;
		const CDocLine* ci = d.lines.GetLine(pt.GetY2());
		CLogicInt l;
		const WCHAR* line = ci->GetDocLineStrWithEOL(&l);
		const WCHAR* lineend = line + l;
		const WCHAR* cPos = line + pt.x;
		int level = 0;
		for (;;) {
			while (cPos < lineend) {
				const WCHAR* nPos = CNativeW::GetCharNext(line, l, cPos);
				if (nPos - cPos > 1) { cPos = nPos; continue; }
				if (upChar == *cPos) ++level;
				else if (dnChar == *cPos) --level;
				if (level == 0) {
					pt.x = CLogicInt(int(cPos - line));
					return FromLogic(pt);
				}
				cPos = nPos;
			}
			nSearchNum--;
			if (nSearchNum < 0 && area) break;	// 表示領域の終端
			pt.y++;
			ci = ci->GetNextLine();
			if (ci == nullptr) break;
			line = ci->GetDocLineStrWithEOL(&l);
			cPos = line;
			lineend = line + l;
		}
		return std::nullopt;
	};
	auto backward = [&](CLogicPoint pt, WCHAR dnChar, WCHAR upChar) -> std::optional<Position> {
		CLayoutPoint ptColLine;
		d.layout.LogicToLayout(pt, &ptColLine);
		std::int64_t nSearchNum = area ? std::int64_t(ptColLine.GetY2()) - area->top : 0;
		const CDocLine* ci = d.lines.GetLine(pt.GetY2());
		CLogicInt l;
		const WCHAR* line = ci->GetDocLineStrWithEOL(&l);
		const WCHAR* cPos = line + pt.x;
		int level = 1;
		for (;;) {
			while (cPos > line) {
				const WCHAR* pPos = CNativeW::GetCharPrev(line, l, cPos);
				if (cPos - pPos > 1) { cPos = pPos; continue; }
				if (upChar == *pPos) ++level;
				else if (dnChar == *pPos) --level;
				if (level == 0) {
					pt.x = CLogicInt(int(pPos - line));
					return FromLogic(pt);
				}
				cPos = pPos;
			}
			nSearchNum--;
			if (nSearchNum < 0 && area) break;	// 表示領域の先頭
			pt.y--;
			ci = ci->GetPrevLine();
			if (ci == nullptr) break;
			line = ci->GetDocLineStrWithEOL(&l);
			cPos = line + l;
		}
		return std::nullopt;
	};
	auto search = [&](CLogicPoint pt) -> std::optional<std::optional<Position>> {
		for (const auto& k : kKakkos) {
			if (k.open == cline[pt.x]) return forward(pt, k.open, k.close);
			if (k.close == cline[pt.x]) return backward(pt, k.open, k.close);
		}
		return std::nullopt;	// 括弧ではない
	};

	if (ptPos.x < len) {
		if (auto r = search(ptPos)) {
			if (!*r) return std::nullopt;
			return BracketMatch{ **r, FromLogic(ptPos) };
		}
	}
	if (!checkPrev) return std::nullopt;	// カーソルの前方を調べない場合
	// 括弧が見つからなかったら，カーソルの直前の文字を調べる
	if (ptPos.x <= 0) return std::nullopt;
	const WCHAR* bPos = CNativeW::GetCharPrev(cline, ptPos.x, cline + ptPos.x);
	if (cline + ptPos.x - bPos != 1) return std::nullopt;
	ptPos.x = CLogicInt(int(bPos - cline));
	if (auto r = search(ptPos)) {
		if (!*r) return std::nullopt;
		return BracketMatch{ **r, FromLogic(ptPos) };
	}
	return std::nullopt;
}

// ----- ブックマーク（第 44 步。原版 cmd/CViewCommander_Bookmark.cpp、docplus/CBookmarkManager.cpp） -----

bool Document::IsBookmarked(std::int32_t line) const
{
	const CDocLine* pLine = m_impl->lines.GetLine(CLogicInt(line));
	return pLine && CBookmarkGetter(pLine).IsBookmarked();
}

void Document::SetBookmark(std::int32_t line, bool on)
{
	if (CDocLine* pLine = m_impl->lines.GetLine(CLogicInt(line))) CBookmarkSetter(pLine).SetBookmark(on);
}

void Document::ToggleBookmarks(std::int32_t fromLine, std::int32_t toLine)
{
	// 原版 Command_BOOKMARK_SET：各行のブックマークを反転
	for (std::int32_t y = fromLine; y <= toLine; ++y) {
		if (CDocLine* pLine = m_impl->lines.GetLine(CLogicInt(y))) {
			CBookmarkSetter cBookmark(pLine);
			cBookmark.SetBookmark(!cBookmark.IsBookmarked());
		}
	}
}

std::int32_t Document::FindBookmark(std::int32_t line, bool forward, bool searchAll, bool* pWrapped) const
{
	// 原版 Command_BOOKMARK_NEXT / Command_BOOKMARK_PREV
	auto& d = *m_impl;
	const int nYOld = line;
	CLogicInt y(line);
	for (int n = 0; n < 2; n++) {
		CLogicInt found(0);
		if (CBookmarkManager(&d.lines).SearchBookMark(y, forward ? SEARCH_FORWARD : SEARCH_BACKWARD, &found)) {
			if (pWrapped) *pWrapped = forward ? (nYOld >= found) : (nYOld <= found);
			return found;
		}
		if (!searchAll) break;
		y = forward ? CLogicInt(-1) : d.lines.GetLineCount();
	}
	if (pWrapped) *pWrapped = false;
	return -1;
}

void Document::ResetBookmarks() { CBookmarkManager(&m_impl->lines).ResetAllBookMark(); }

bool Document::MarkPattern(const Text& key, const SearchOptions& options)
{
	// 原版 Command_BOOKMARK_PATTERN → CBookmarkManager::MarkSearchWord
	auto& d = *m_impl;
	d.lastSearchError.clear();
	PreparedPattern prepared(key, options);
	if (!prepared.ok) {
		d.lastSearchError = prepared.error;
		return false;
	}
	CBookmarkManager(&d.lines).MarkSearchWord(prepared.pattern);
	return true;
}

Text Document::GetBookmarkList() const { return Text(CBookmarkManager(&m_impl->lines).GetBookMarks()); }

void Document::SetBookmarkList(const Text& marks)
{
	std::vector<WCHAR> buf(marks.begin(), marks.end());
	buf.push_back(0);
	CBookmarkManager(&m_impl->lines).SetBookMarks(buf.data());
}

// ----- インクリメンタルサーチ（第 44 步。原版 view/CEditView_Cmdisrch.cpp） -----

MigemoStatus PrepareMigemo()
{
	// 原版 ISearchEnter の SEARCH_MIGEMO：DLL を初期化し、辞書を読む（読めていれば読み直さない）
	if (!g_migemo) g_migemo = std::make_unique<CMigemo>();
	// Mac 版は C/Migemo を組み込み：共通設定の DLL 名（使わない）にかかわらず migemo.dll として読む
	if (!g_migemo->IsAvailable() && DLL_SUCCESS != g_migemo->InitDll(LTEXT("migemo.dll"))) return MigemoStatus::NoLibrary;
	g_migemo->migemo_load_all();
	return g_migemo->migemo_is_enable() ? MigemoStatus::Ready : MigemoStatus::NoDictionary;
}

void ResetMigemo() { g_migemo.reset(); }

Text MigemoQuery(const Text& key)
{
	if (PrepareMigemo() != MigemoStatus::Ready) return key;
	return Text(g_migemo->migemo_query_w(key));
}

std::optional<Range> Document::ISearchFind(const Text& key, const Position& from, SearchDirection direction,
										   const SearchOptions& options, bool migemo)
{
	// 原版 ISearchWordMake + CLayoutMgr::SearchWord（開始位置はそのまま CSearchAgent::SearchWord に渡す）
	auto& d = *m_impl;
	d.lastSearchError.clear();
	if (from.line < 0 || from.line >= d.lines.GetLineCount() || from.column < 0) return std::nullopt;
	const Text pattern = migemo ? MigemoQuery(key) : key;
	PreparedPattern prepared(pattern, options);
	if (!prepared.ok) {
		d.lastSearchError = prepared.error;
		return std::nullopt;
	}
	CLogicRange match;
	const ESearchDirection eDir = (direction == SearchDirection::Forward) ? SEARCH_FORWARD : SEARCH_BACKWARD;
	if (!CSearchAgent(&d.lines).SearchWord(ToLogic(from), eDir, &match, prepared.pattern)) return std::nullopt;
	return Range{ d.NormalizePosition(match.GetFrom()), d.NormalizePosition(match.GetTo()) };
}

Position Document::ISearchWrapBackwardStart() const
{
	// 原版 ISearchExec(bNext) の後方の再検索：最後の行の GetLengthWithEOL() - 1
	const auto& d = *m_impl;
	const CLogicInt nLineP = d.lines.GetLineCount() - CLogicInt(1);
	const CDocLine* pDocLine = d.lines.GetLine(nLineP);
	if (!pDocLine) return Position{};
	return Position{ static_cast<std::int32_t>(nLineP), std::max(0, static_cast<int>(pDocLine->GetLengthWithEOL()) - 1) };
}

// ----- DIFF差分表示（第 44 步。原版 view/CEditView_Diff.cpp、cmd/CViewCommander_Diff.cpp、docplus/CDiffManager.cpp） -----

namespace {

//! 差分情報を行範囲指定で登録する（原版 CDiffLineMgr::SetDiffMarkRange）
void SetDiffMarkRange(CDocLineMgr& lines, EDiffMark nMode, int nStartLine, int nEndLine)
{
	if (nStartLine < 0) nStartLine = 0;
	// 最終行より後に削除行あり
	const int nLines = lines.GetLineCount();
	if (nLines <= nEndLine) {
		nEndLine = nLines - 1;
		if (CDocLine* pCDocLine = lines.GetLine(CLogicInt(nEndLine))) CDiffLineSetter(pCDocLine).SetLineDiffMark(MARK_DIFF_DEL_EX);
	}
	for (int i = nStartLine; i <= nEndLine; i++) {
		if (CDocLine* pCDocLine = lines.GetLine(CLogicInt(i))) CDiffLineSetter(pCDocLine).SetLineDiffMark(nMode);
	}
}

} // namespace

Document::DiffResult Document::ApplyDiff(const Text& otherText, const DiffOptions& options, bool thisIsOld)
{
	auto& d = *m_impl;
	if (d.diffUse) ResetDiffMarks();
	const Text thisText = GetText();
	// diff はバイナリファイル（NUL を含む）を比べない（原版 COutputAdapterDiff::OutputA の「Binary files 」）
	if (thisText.find(u'\0') != Text::npos || otherText.find(u'\0') != Text::npos) return DiffResult::Binary;
	const auto mine = SplitDiffLines(thisText);
	const auto other = SplitDiffLines(otherText);
	// 原版：旧ファイルを先に diff に渡す（nFlgFile12 = 0 のとき編集中のファイルが旧）
	const auto hunks = thisIsOld ? ComputeDiff(mine, other, options) : ComputeDiff(other, mine, options);
	for (const auto& h : hunks) {
		// 原版 AnalyzeDiffInfo
		d.diffUse = true;
		const int s1 = h.oldFrom, e1 = h.oldTo, s2 = h.newFrom, e2 = h.newTo;
		if (thisIsOld) {
			if (h.mode == 'a') SetDiffMarkRange(d.lines, MARK_DIFF_DELETE, s1, e1);
			else if (h.mode == 'c') SetDiffMarkRange(d.lines, MARK_DIFF_CHANGE, s1 - 1, e1 - 1);
			else SetDiffMarkRange(d.lines, MARK_DIFF_APPEND, s1 - 1, e1 - 1);
		} else {
			if (h.mode == 'a') SetDiffMarkRange(d.lines, MARK_DIFF_APPEND, s2 - 1, e2 - 1);
			else if (h.mode == 'c') SetDiffMarkRange(d.lines, MARK_DIFF_CHANGE, s2 - 1, e2 - 1);
			else SetDiffMarkRange(d.lines, MARK_DIFF_DELETE, s2, e2);
		}
	}
	return d.diffUse ? DiffResult::Marked : DiffResult::NoDiff;
}

Document::CompareResult Document::CompareWith(const Document& theirs, const Position& from, const Position& theirsFrom) const
{
	// 原版 Commander_COMPARE_core（相手の行は共有メモリで少しずつ受け取る。Mac 版は同じプロセスなので行全体）
	CompareResult r;
	r.different = true;
	CLogicPoint poSrc = ToLogic(from), poDes = ToLogic(theirsFrom);
	auto done = [&]() {
		r.mine = FromLogic(poSrc);
		r.theirs = FromLogic(poDes);
		return r;
	};
	for (;;) {
		CLogicInt nLineLenSrc(0), nLineLenDes(0);
		const WCHAR* pLineSrc = CDocLine::GetDocLineStrWithEOL_Safe(m_impl->lines.GetLine(poSrc.GetY2()), &nLineLenSrc);
		const WCHAR* pLineDes = CDocLine::GetDocLineStrWithEOL_Safe(theirs.m_impl->lines.GetLine(poDes.GetY2()), &nLineLenDes);
		if (!pLineDes) nLineLenDes = CLogicInt(0);
		if (pLineSrc == nullptr && 0 == nLineLenDes) {
			r.different = false;
			return done();
		}
		if (pLineSrc == nullptr || 0 == nLineLenDes) return done();
		while (poDes.x < nLineLenDes) {
			if (nLineLenSrc <= poSrc.x) return done();
			if (pLineSrc[poSrc.x] != pLineDes[poDes.x]) return done();
			poSrc.x++;
			poDes.x++;
		}
		if (poSrc.x < nLineLenSrc) return done();
		poSrc.x = CLogicInt(0);
		poSrc.y++;
		poDes.x = CLogicInt(0);
		poDes.y++;
	}
}

DiffMark Document::GetDiffMark(std::int32_t line) const
{
	const CDocLine* pLine = m_impl->lines.GetLine(CLogicInt(line));
	return pLine ? static_cast<DiffMark>(CDiffLineGetter(pLine).GetLineDiffMark()) : DiffMark::None;
}

void Document::ResetDiffMarks()
{
	// 原版 CDiffLineMgr::ResetAllDiffMark
	for (CDocLine* pDocLine = m_impl->lines.GetDocLineTop(); pDocLine; pDocLine = pDocLine->GetNextLine()) {
		pDocLine->m_sMark.m_cDiffmarked = MARK_DIFF_NONE;
	}
	m_impl->diffUse = false;
}

bool Document::IsDiffUsed() const { return m_impl->diffUse; }

std::int32_t Document::FindDiffMark(std::int32_t line, bool forward, bool searchAll, bool* pWrapped) const
{
	// 原版 Command_Diff_Next / Command_Diff_Prev → CDiffLineMgr::SearchDiffMark
	auto& d = *m_impl;
	const int nYOld = line;
	CLogicInt y(line);
	for (int n = 0; n < 2; n++) {
		CLogicInt found(0);
		if (CDiffLineMgr(&d.lines).SearchDiffMark(y, forward ? SEARCH_FORWARD : SEARCH_BACKWARD, &found)) {
			if (pWrapped) *pWrapped = forward ? (nYOld >= found) : (nYOld <= found);
			return found;
		}
		if (!searchAll) break;
		y = forward ? CLogicInt(-1) : d.lines.GetLineCount();
	}
	if (pWrapped) *pWrapped = false;
	return -1;
}

// ----- ウィンドウ一覧の文字（第 44 步） -----

Text WindowListLabel(const WindowListEntry& entry, std::int32_t index)
{
	EditInfo fi;
	if (entry.path.size() < _MAX_PATH) {
		fi.m_szPath = entry.path.c_str();
	} else {
		// 第 8 次全面测试（C15）：EditInfo に入らない長いパス（_MAX_PATH 以上）は「(無題)」にせず、ファイル名（それも長ければ後ろの方）にする
		Text name = entry.path.substr(entry.path.find_last_of(LCHAR('/')) + 1);
		if (_MAX_PATH <= name.size()) name = name.substr(name.size() - (_MAX_PATH - 1));
		fi.m_szPath = name.c_str();
	}
	fi.m_bIsModified = entry.modified;
	fi.m_nCharCode = static_cast<ECodeType>(entry.encoding);
	fi.m_bIsGrep = entry.grep;
	fi.m_szGrepKey = entry.grepKey.substr(0, 1023).c_str();
	WCHAR szName[512] = {};
	CFileNameManager::getInstance()->GetMenuFullLabel_WinListNoEscape(szName, int(std::size(szName)), &fi, entry.untitledId, index, nullptr);
	return Text(szName);
}

std::int32_t FileMatchScore(const Text& file1, const Text& file2) { return FileMatchScoreSepExt(file1.c_str(), file2.c_str()); }

std::int32_t HelpContextID(FunctionCode code)
{
	// 原版 MyWinHelp(HELP_CONTEXT) に渡す番号。-1（該当なし）も 0 にする
	return std::max(0, FuncID_To_HelpContextID(static_cast<EFunctionCode>(code)));
}

// ----- 入力補完・キーワードヘルプ（第 44 步。原版 view/CEditView_CmdHokan.cpp、env/CHokanMgr.cpp、view/CEditView_Search.cpp） -----

Text Document::LeftWord(const Position& caret) const
{
	// 原版 CViewParser::GetLeftWord。行頭（折り返した行の頭も同じ論理位置）ならば前の行の末尾を見るが、
	// 前の論理行は改行で終わるので単語はない
	auto& d = *m_impl;
	CLogicInt nLineLen(0);
	const WCHAR* pLine = CDocLine::GetDocLineStrWithEOL_Safe(d.lines.GetLine(CLogicInt(caret.line)), &nLineLen);
	const int nIdxTo = caret.column;
	if (pLine == nullptr || nIdxTo <= 0 || nIdxTo > nLineLen) return Text();
	const int nCharChars = int(&pLine[nIdxTo] - CNativeW::GetCharPrev(pLine, nLineLen, &pLine[nIdxTo]));
	if (nCharChars == 0) return Text();
	const int nIdx = nIdxTo - nCharChars;
	if (nCharChars == 1 && WCODE::IsWordDelimiter(pLine[nIdx])) return Text();
	// 現在位置の単語の範囲を調べる
	CLogicInt nFrom(0), nTo(0);
	CNativeW cmemWord, cmemWordLeft;
	if (!CSearchAgent(const_cast<CDocLineMgr*>(&d.lines)).WhereCurrentWord(CLogicInt(caret.line), CLogicInt(nIdx), &nFrom, &nTo,
																			 &cmemWord, &cmemWordLeft)) {
		return Text();
	}
	cmemWordLeft.AppendString(&pLine[nIdx], nCharChars);
	return Text(cmemWordLeft.GetStringPtr(), cmemWordLeft.GetStringLength());
}

/*!
	行のどこかにキーの文字の並びがあるか。単語の区切りは見ない：なければ、この行から補完の候補は出ない。
	ほとんどの行はこれで飛ばせる（単語に切り分けるのは、文字の並びを探すよりずっと時間がかかる）
*/
static bool LineHasKey(const WCHAR* pLine, int nLineLen, const WCHAR* pszKey, int nKeyLen, bool bLoHiCase)
{
	const WCHAR c = pszKey[0];
	const bool bAscii = c < 0x80;
	const WCHAR lower = bAscii && 'A' <= c && c <= 'Z' ? WCHAR(c + 0x20) : c;
	const WCHAR upper = bAscii && 'a' <= c && c <= 'z' ? WCHAR(c - 0x20) : c;
	for (int i = 0; i + nKeyLen <= nLineLen; ++i) {
		// 1 文字目で絞る（大文字小文字を区別しない非 ASCII は wmemicmp に任せる）
		if (!bLoHiCase ? pLine[i] != c : (bAscii && pLine[i] < 0x80 && pLine[i] != lower && pLine[i] != upper)) continue;
		if (0 == (bLoHiCase ? wmemicmp(pszKey, &pLine[i], nKeyLen) : wmemcmp(pszKey, &pLine[i], nKeyLen))) return true;
	}
	return false;
}

std::vector<Text> Document::HokanCandidates(const Text& key, const Position& caret) const
{
	const auto& d = *m_impl;
	const STypeConfig& type = d.typeConfig;
	const bool bHokanLoHiCase = type.m_bHokanLoHiCase;
	vector_ex<sakura::wstring> vKouho;
	// 補完ファイル（CDicMgr::HokanSearch）
	CDicMgr::HokanSearch(key.c_str(), bHokanLoHiCase, vKouho, 0, type.m_szHokanFile);
	// 編集中データから（原版 CEditView::HokanSearchByFile）
	if (type.m_bUseHokanByFile) {
		const WCHAR* pszKey = key.c_str();
		const int nKeyLen = int(key.size());
		const size_t nMaxKouho = 1024;
		const int nLines = d.lines.GetLineCount();
		const bool bKeyStartWithMark = wcschr(LTEXT("$@#\\"), pszKey[0]) != nullptr;
		bool full = false;
		for (CLogicInt i(0); i < nLines && !full; i++) {
			int nLineLen = 0;
			const WCHAR* pszLine = d.lines.GetLineStrWithoutEOL(i, nLineLen);
			if (0 < nKeyLen && !LineHasKey(pszLine, nLineLen, pszKey, nKeyLen, bHokanLoHiCase)) continue;
			int nCharSize = 1;
			for (int j = 0; j < nLineLen; j += nCharSize) {
				nCharSize = CNativeW::GetSizeOfChar(pszLine, nLineLen, j);
				// 半角記号は候補に含めない
				if (pszLine[j] < 0x00C0 && !IS_KEYWORD_CHAR(pszLine[j])) continue;
				// キーの先頭が記号以外の場合、記号で始まる単語は候補からはずす
				if (!bKeyStartWithMark && wcschr(LTEXT("$@#\\"), pszLine[j]) != nullptr) continue;
				// 文字種類取得
				ECharKind kindPre = CWordParse::WhatKindOfChar(pszLine, nLineLen, j);
				// 全角記号は候補に含めない
				if (kindPre == CK_ZEN_SPACE || kindPre == CK_ZEN_NOBASU || kindPre == CK_ZEN_DAKU ||
					kindPre == CK_ZEN_KIGO || kindPre == CK_ZEN_SKIGO) continue;
				const bool bWordStartWithMark = wcschr(LTEXT("$@#\\"), pszLine[j]) != nullptr;
				const int nWordBegin = j;
				int nWordLen = nCharSize;
				int nWordLenStop = -1;	// 送り仮名無視用単語の終わり。-1は無効
				for (j += nCharSize; j < nLineLen; j += nCharSize) {
					nCharSize = CNativeW::GetSizeOfChar(pszLine, nLineLen, j);
					if (pszLine[j] < 0x00C0 && !IS_KEYWORD_CHAR(pszLine[j])) break;
					ECharKind kindCur = CWordParse::WhatKindOfChar(pszLine, nLineLen, j);
					if (kindCur == CK_ZEN_SPACE || kindCur == CK_ZEN_KIGO || kindCur == CK_ZEN_SKIGO) break;
					ECharKind kindMerge = CWordParse::WhatKindOfTwoChars(kindPre, kindCur);
					if (kindMerge == CK_NULL) {	// kindPreとkindCurが別種
						if (kindCur == CK_HIRA) {
							kindMerge = kindCur;		// ひらがななら続行
							if (kindPre != CK_ZEN_ETC) nWordLenStop = nWordLen;	// 漢字のみ送り仮名を候補に含める
						} else if (bKeyStartWithMark && bWordStartWithMark && kindPre == CK_UDEF) {
							kindMerge = kindCur;		// 記号で始まる単語は制限を緩める
						} else {
							j -= nCharSize;
							break;						// それ以外は単語の切れ目
						}
					}
					kindPre = kindMerge;
					nWordLen += nCharSize;
				}
				if (0 < nWordLenStop) nWordLen = nWordLenStop;
				if (nWordLen > 1020) continue;	// CDicMgr等の制限により長すぎる単語は無視する
				if (nKeyLen > nWordLen) continue;
				const WCHAR* word = pszLine + nWordBegin;
				const int nRet = bHokanLoHiCase ? wmemicmp(pszKey, word, nKeyLen) : wmemcmp(pszKey, word, nKeyLen);
				if (nRet != 0) continue;
				// カーソル位置の単語は候補からはずす
				if (caret.line == i && nWordBegin <= caret.column && caret.column <= nWordBegin + nWordLen) continue;
				vKouho.push_back_unique(sakura::wstring(word, nWordLen));
				if (nMaxKouho <= vKouho.size()) {
					full = true;
					break;
				}
			}
		}
	}
	// 強調キーワードから（原版 CHokanMgr::HokanSearchByKeyword）
	if (type.m_bUseHokanByKeyword) {
		CKeyWordSetMgr& keywordMgr = GetDllShareData().m_Common.m_sSpecialKeyword.m_CKeyWordSetMgr;
		const int nKeyLen = int(key.size());
		for (int n = 0; n < MAX_KEYWORDSET_PER_TYPE; n++) {
			const int kwdset = type.m_nKeyWordSetIdx[n];
			if (kwdset == -1) continue;
			const int keyCount = keywordMgr.GetKeyWordNum(kwdset);
			for (int i = 0; i < keyCount; i++) {
				const WCHAR* word = keywordMgr.GetKeyWord(kwdset, i);
				const int nRet = bHokanLoHiCase ? wmemicmp(key.c_str(), word, nKeyLen) : wmemcmp(key.c_str(), word, nKeyLen);
				if (nRet != 0) continue;
				vKouho.push_back_unique(sakura::wstring(word));
			}
		}
	}
	std::vector<Text> result;
	for (const auto& w : vKouho) result.emplace_back(w.c_str(), w.size());
	return result;
}

std::vector<Text> Document::SupportFilePaths() const
{
	// 原版 CTextInputStream_AbsIni の _Resolve（bOrExedir = true）
	const STypeConfig& type = m_impl->typeConfig;
	std::vector<Text> paths;
	auto add = [&](const WCHAR* fname) {
		if (!fname || !fname[0]) return;
		if (_IS_REL_PATH(fname)) {
			WCHAR path[_MAX_PATH] = {};
			GetInidirOrExedir(path, fname);
			paths.emplace_back(path);
		} else {
			paths.emplace_back(fname);
		}
	};
	add(type.m_szHokanFile);
	for (int i = 0; i < type.m_nKeyHelpNum; i++) {
		if (type.m_KeyHelpArr[i].m_bUse) add(type.m_KeyHelpArr[i].m_szPath);
	}
	return paths;
}

bool Document::UsesKeywordHelp() const { return m_impl->typeConfig.m_bUseKeyWordHelp; }
std::int32_t Document::KeyHelpRMenuType() const { return static_cast<std::int32_t>(m_impl->typeConfig.m_eKeyHelpRMenuShowType); }

Document::KeywordHelp Document::LookupKeywordHelp(const Text& key) const
{
	// 原版 CEditView::KeySearchCore
	const STypeConfig& type = m_impl->typeConfig;
	KeywordHelp r;
	CNativeW info;
	if (type.m_bUseKeyHelpKeyDisp) {	// キーワードも表示する
		info.AppendString(LTEXT("[ "));
		info.AppendString(key.c_str());
		info.AppendString(LTEXT(" ]"));
	}
	const int nCmpLen = type.m_bUseKeyHelpPrefix ? int(key.size()) : 100;	// 途中まで一致を使う場合
	auto unescape = [](CNativeW& cInfo) {	// 原版 UnEscapeInfoText
		cInfo.Replace(LTEXT("\\n"), LTEXT("\n"));
		cInfo.Replace(LTEXT("\\x5C"), LTEXT("\\"));
		return cInfo.GetStringPtr();
	};
	CDicMgr dicMgr;
	for (int i = 0; i < type.m_nKeyHelpNum; i++) {
		if (!type.m_KeyHelpArr[i].m_bUse) continue;
		CNativeW* pcmemRefKey = nullptr;
		CNativeW* pcmemRefText = nullptr;
		int nLine = 0;
		if (!dicMgr.Search(key.c_str(), nCmpLen, &pcmemRefKey, &pcmemRefText, type.m_KeyHelpArr[i].m_szPath, &nLine)) continue;
		std::unique_ptr<CNativeW> refKey(pcmemRefKey), refText(pcmemRefText);
		if (type.m_bUseKeyHelpAllSearch) {	// ヒットした次の辞書も検索
			info.AppendString(info.GetStringLength() != 0 ? LS(STR_ERR_DLGEDITVW5) : LS(STR_ERR_DLGEDITVW6));
			// 表示するのはファイル名(拡張子なし)のみ
			WCHAR szFile[_MAX_PATH] = {};
			_wsplitpath_s(type.m_KeyHelpArr[i].m_szPath, nullptr, 0, nullptr, 0, szFile, std::size(szFile), nullptr, 0);
			info.AppendString(szFile);
			info.AppendString(LTEXT("\n"));
			if (type.m_bUseKeyHelpPrefix) {
				info.AppendString(refKey->GetStringPtr());
				info.AppendString(LTEXT(" >>\n"));
			}
			info.AppendString(unescape(*refText));
			if (!r.hit) {
				r.dictionary = i;
				r.dictionaryPath = Text(type.m_KeyHelpArr[i].m_szPath);
				r.line = nLine;
				r.hit = true;
			}
		} else {	// 最初のヒット項目のみ返す場合
			if (info.GetStringLength() != 0) info.AppendString(LTEXT("\n--------------------\n"));
			if (type.m_bUseKeyHelpPrefix) {
				info.AppendString(refKey->GetStringPtr());
				info.AppendString(LTEXT(" >>\n"));
			}
			info.AppendString(unescape(*refText));
			r.dictionary = i;
			r.dictionaryPath = Text(type.m_KeyHelpArr[i].m_szPath);
			r.line = nLine;
			r.hit = true;
			break;
		}
	}
	r.info = Text(info.GetStringPtr(), info.GetStringLength());
	return r;
}

// ----- フォントサイズ（第 34 步） -----

std::optional<FontZoom> ZoomFontSize(double basePointSize, double zoom, std::int32_t steps, double unit)
{
	// 原版 Command_SETFONTSIZE 的倍率表和上下限（1/10 点单位）
	constexpr std::array<double, 72> aZoomFactors = {
		0.01, 0.011, 0.0125, 0.015, 0.0175, 0.02, 0.0225, 0.025, 0.0275, 0.03, 0.035, 0.04, 0.045, 0.05, 0.06, 0.07, 0.08, 0.09,
		0.1, 0.11, 0.125, 0.15, 0.175, 0.2, 0.225, 0.25, 0.275, 0.3, 0.35, 0.4, 0.45, 0.5, 0.6, 0.7, 0.8, 0.9,
		1.0, 1.1, 1.25, 1.5, 1.75, 2.0, 2.25, 2.5, 2.75, 3.0, 3.5, 4.0, 4.5, 5.0, 6.0, 7.0, 8.0, 9.0,
		10.0, 11.0, 12.5, 15.0, 17.5, 20.0, 22.5, 25.0, 27.5, 30.0, 35.0, 40.0, 45.0, 50.0, 60.0, 70.0, 80.0, 90.0
	};
	constexpr double nPointSizeMin = 10;
	constexpr double nPointSizeMax = 720;
	const ZoomSetting zoomSetting(aZoomFactors.begin(), aZoomFactors.end(), nPointSizeMin, nPointSizeMax, std::max(0.0, unit) * 10.0);
	double nPointSize = 0;
	double nNewZoom = zoom;
	if (!GetZoomedValue(zoomSetting, basePointSize * 10.0, zoom, steps, &nPointSize, &nNewZoom)) {
		return std::nullopt;
	}
	return FontZoom{ nPointSize / 10.0, nNewZoom };
}

// ----- マクロ（第 45 步） -----

namespace {

//! 条件分岐の読み飛ばし（原版 CSakuraEnvironment::_ExParam_SkipCond）
const WCHAR* ExParamSkipCond(const WCHAR* pszSource, int part)
{
	if (part == 0) return pszSource;
	int nest = 0;	// 入れ子のレベル
	bool next = true;	// 継続フラグ
	const WCHAR* p;
	for (p = pszSource; next && *p != LCHAR('\0'); ++p) {
		if (*p == LCHAR('$') && p[1] != LCHAR('\0')) { // $が末尾なら無視
			switch (*(++p)) {
			case LCHAR('{'):	// 入れ子の開始
				++nest;
				break;
			case LCHAR('}'):
				if (nest == 0) next = false;	//	終了ポイントに達した
				else --nest;
				break;
			case LCHAR(':'):
				if (nest == 0 && --part == 0) next = false;	// 入れ子でない場合のみ
				break;
			default:
				break;
			}
		}
	}
	return p;
}

Text SysStringText(const SysString& s)
{
	return s.Data ? Text(s.Data, SysStringLen(s.Data)) : Text();
}

} // namespace

Text Document::ExpandParameter(const Text& source, const ExpandParameterView& view) const
{
	// 原版 CSakuraEnvironment::ExpandParameter（文書は CEditDoc::GetInstance(0)、画面は GetMainWindow()->GetActiveView()）。
	// Mac 版はパスの区切りが「/」
	const auto& d = *m_impl;
	const Text NO_TITLE(LS(STR_NO_TITLE1));		// (無題)
	const Text PRINT_PREVIEW_ONLY(LS(STR_PREVIEW_ONLY));	// (印刷プレビューでのみ使用できます)
	const Text NOT_SAVED(LS(STR_NOT_SAVED));	// (保存されていません)
	const Text& path = d.info.path;
	const bool validPath = !path.empty();
	const auto fileNameStart = path.rfind(u'/') == Text::npos ? 0 : path.rfind(u'/') + 1;
	const Text fileName = path.substr(fileNameStart);

	auto evaluate = [&](WCHAR c) -> int {
		// 原版 _ExParam_Evaluate
		switch (c) {
		case LCHAR('R'): return view.viewMode ? 0 : view.readOnly ? 1 : 2;	// ビューモード、上書き禁止、上記以外
		case LCHAR('w'): return view.grepMode ? 0 : view.outputMode ? 1 : 2;	// Grepモード/Output Mode
		case LCHAR('M'): return view.recordingKeyMacro ? 0 : 1;	// キーボードマクロの記録中
		case LCHAR('U'): return d.modified ? 0 : 1;	// 更新
		case LCHAR('N'): return validPath ? 1 : 0;	// 新規/(無題)
		case LCHAR('I'): return view.minimized ? 0 : 1;	// アイコン化されているか
		default: return 0;
		}
	};
	auto transform = [](const Text& p) {
		WCHAR szText[1024] = {};
		CFileNameManager::getInstance()->TransformFileName_MakeCache();
		CFileNameManager::getInstance()->GetTransformFileNameFast(p.c_str(), szText, 1023, nullptr, true);
		return Text(szText);
	};

	Text q;
	const WCHAR* p = source.c_str();
	while (*p != LCHAR('\0')) {
		if (*p != LCHAR('$')) {
			q += *p++;
			continue;
		}
		switch (*(++p)) {
		case LCHAR('$'):	//	 $$ -> $
			q += *p++;
			break;
		case LCHAR('A'):	//アプリ名
			q += view.appName;
			++p;
			break;
		case LCHAR('F'):	//	開いているファイルの名前（フルパス）
		case LCHAR('/'):	//	開いているファイルの名前（フルパス。パスの区切りが/）
			q += validPath ? path : NO_TITLE;
			++p;
			break;
		case LCHAR('f'):	//	開いているファイルの名前（ファイル名+拡張子のみ）
			q += validPath ? fileName : NO_TITLE;
			++p;
			break;
		case LCHAR('g'):	//	開いているファイルの名前（拡張子を除くファイル名のみ）
			if (!validPath) {
				q += NO_TITLE;
			}
			else {
				//	後ろから.を探す。先頭まで行ってしまった⇔.が無かった
				const auto dot = fileName.rfind(u'.');
				q += (dot == Text::npos || dot == 0) ? fileName : fileName.substr(0, dot);
			}
			++p;
			break;
		case LCHAR('N'):	//	開いているファイルの名前(簡易表示)
			q += validPath ? transform(path) : NO_TITLE;
			++p;
			break;
		case LCHAR('n'):	// 無題の通し番号
			if (!validPath && !view.grepMode && !view.outputMode && 0 < view.untitledNumber) {
				WCHAR b[16] = {};
				_itow(view.untitledNumber, b, 10);
				q += b;
			}
			++p;
			break;
		case LCHAR('E'):	// 開いているファイルのあるフォルダーの名前(簡易表示)
			q += validPath ? transform(path.substr(0, fileNameStart)) : NO_TITLE;
			++p;
			break;
		case LCHAR('e'):	// 開いているファイルのあるフォルダーの名前
			q += validPath ? path.substr(0, fileNameStart) : NO_TITLE;
			++p;
			break;
		case LCHAR('B'):	// タイプ別設定の名前（基本は表示しない）
			if (d.typeConfig.m_nIdx > 0) q += Text(d.typeConfig.m_szTypeName.c_str());
			++p;
			break;
		case LCHAR('b'):	// 開いているファイルの拡張子
			if (validPath) {
				const auto dot = fileName.rfind(u'.');
				if (dot != Text::npos) q += fileName.substr(dot + 1);
			}
			++p;
			break;
		case LCHAR('Q'):	// 印刷ページ設定の名前
			{
				int idx = d.typeConfig.m_nCurrentPrintSetting;
				if (idx < 0 || int(std::size(GetDllShareData().m_PrintSettingArr)) <= idx) idx = 0;
				q += Text(GetDllShareData().m_PrintSettingArr[idx].m_szPrintSettingName);
				++p;
			}
			break;
		case LCHAR('C'):	//	現在選択中のテキスト
			q += view.selectedText;
			++p;
			break;
		case LCHAR('x'):	//	現在の物理桁位置(先頭からのバイト数1開始)
			q += [&] { WCHAR b[16] = {}; _itow(view.caret.column + 1, b, 10); return Text(b); }();
			++p;
			break;
		case LCHAR('y'):	//	現在の物理行位置(1開始)
			q += [&] { WCHAR b[16] = {}; _itow(view.caret.line + 1, b, 10); return Text(b); }();
			++p;
			break;
		case LCHAR('d'):	//	共通設定の日付書式
			q += view.date;
			++p;
			break;
		case LCHAR('t'):	//	共通設定の時刻書式
			q += view.time;
			++p;
			break;
		case LCHAR('p'):	//	現在のページ（第 47 步：印刷・印刷プレビューのヘッダー・フッター）
			if (0 < view.printPage) {
				WCHAR b[16] = {};
				_itow(view.printPage, b, 10);
				q += b;
			} else {
				q += PRINT_PREVIEW_ONLY;
			}
			++p;
			break;
		case LCHAR('P'):	//	総ページ
			if (0 < view.printPage) {
				WCHAR b[16] = {};
				_itow(view.printPageCount, b, 10);
				q += b;
			} else {
				q += PRINT_PREVIEW_ONLY;
			}
			++p;
			break;
		case LCHAR('D'):	//	タイムスタンプ
			q += view.fileDate.empty() ? NOT_SAVED : view.fileDate;
			++p;
			break;
		case LCHAR('T'):	//	タイムスタンプ
			q += view.fileTime.empty() ? NOT_SAVED : view.fileTime;
			++p;
			break;
		case LCHAR('V'):	// バージョン
			q += view.version;
			++p;
			break;
		case LCHAR('h'):	//	Grep Key文字列 MAX 32文字
			{
				CNativeW cmemDes;
				LimitStringLengthW(view.grepKey.c_str(), view.grepKey.size(), 32, cmemDes);
				if (int(view.grepKey.size()) > cmemDes.GetStringLength()) cmemDes.AppendString(LTEXT("..."));
				q.append(cmemDes.GetStringPtr(), cmemDes.GetStringLength());
				++p;
			}
			break;
		case LCHAR('S'):	//	サクラエディタのフルパス
			q += view.appPath;
			++p;
			break;
		case LCHAR('I'):	//	iniファイルのフルパス
			q += SettingsFilePath();
			++p;
			break;
		case LCHAR('M'):	//	現在実行しているマクロファイルパス
			q += view.macroPath;
			++p;
			break;
		case LCHAR('{'):	// 条件分岐 ${cond?string1$:string2$:string3$}
			{
				const int cond = evaluate(p[1]);
				while (*p != LCHAR('?') && *p != LCHAR('\0')) ++p;
				if (*p == LCHAR('\0')) break;
				p = ExParamSkipCond(p + 1, cond);
			}
			break;
		case LCHAR(':'):	// 条件分岐の中間：末尾までSKIP
			p = ExParamSkipCond(p + 1, -1);
			break;
		case LCHAR('}'):	// 条件分岐の末尾
			++p;
			break;
		case LCHAR('<'):	// $<LongName>：profile（第 63 步：起動したプロファイルの名前。原版 ExParam_LongName）
			{
				const WCHAR* pBegin = ++p;
				while (*p != LCHAR('>') && *p != LCHAR('\0')) ++p;
				if (*p == LCHAR('\0')) break;
				if (p - pBegin == 7 && 0 == wmemicmp(LTEXT("profile"), pBegin, 7)) {
					q += ::GetProfileName();
				}
				++p; // skip '>'
			}
			break;
		case LCHAR('\0'):	// 末尾の $（原版：'$' と終端を書いて抜ける）
			q += LCHAR('$');
			break;
		default:
			q += LCHAR('$');
			q += *p++;
			break;
		}
	}
	return q;
}

Text Document::GetCookie(const Text& scope, const Text& name) const
{
	return SysStringText(m_impl->cookie.GetCookie(scope.c_str(), name.c_str()));
}

Text Document::GetCookieDefault(const Text& scope, const Text& name, const Text& defaultValue) const
{
	return SysStringText(m_impl->cookie.GetCookieDefault(scope.c_str(), name.c_str(), defaultValue.c_str(), int(defaultValue.size())));
}

std::int32_t Document::SetCookie(const Text& scope, const Text& name, const Text& value)
{
	return m_impl->cookie.SetCookie(scope.c_str(), name.c_str(), value.c_str(), int(value.size()));
}

std::int32_t Document::DeleteCookie(const Text& scope, const Text& name)
{
	return m_impl->cookie.DeleteCookie(scope.c_str(), name.c_str());
}

Text Document::GetCookieNames(const Text& scope) const
{
	return SysStringText(m_impl->cookie.GetCookieNames(scope.c_str()));
}

// ---------------------------------------------------------------------------
// 印刷（第 47 步。排版と描画は api/Print.cpp）
// ---------------------------------------------------------------------------

std::int32_t Document::PrintSettingIndex() const
{
	const int idx = m_impl->typeConfig.m_nCurrentPrintSetting;
	return (idx < 0 || PrintSettingCount <= idx) ? 0 : idx;
}

bool Document::SetPrintSettingIndex(std::int32_t index)
{
	// 原版 CEditWnd::OnPrintPageSetting：現在選択されているページ設定の番号が変更されたら、タイプ別設定に書く
	auto& d = *m_impl;
	if (index < 0 || PrintSettingCount <= index) return false;
	if (d.typeConfig.m_nCurrentPrintSetting == index) return false;
	const CTypeConfig type(d.info.typeIndex);
	auto config = std::make_unique<STypeConfig>();
	if (CDocTypeManager().GetTypeConfig(type, *config)) {
		config->m_nCurrentPrintSetting = index;
		CDocTypeManager().SetTypeConfig(type, *config);
	}
	d.typeConfig.m_nCurrentPrintSetting = index;	// 今の設定にも反映
	return true;
}

std::unique_ptr<PrintLayout> Document::CreatePrintLayout(const PrintSetting& setting) const
{
	auto& d = *m_impl;
	PrintSourceMac source;
	source.doc = this;
	source.lines = &d.lines;
	source.type = &d.typeConfig;
	source.tabSpace = d.layout.GetTabSpaceKetas();
	source.tsvMode = d.layout.m_tsvInfo.m_nTsvMode;
	source.changeCount = &d.changeCount;
	Impl* impl = m_impl.get();
	source.activateColors = [impl] { impl->ActivateColors(); };
	return CreatePrintLayoutMac(source, setting);
}

// ---------------------------------------------------------------------------
// 宏用的小命令（第 55 步）
// ---------------------------------------------------------------------------

Result Document::PutFile(const Text& path, Encoding encoding, const std::optional<Text>& selection) const
{
	// 原版 CViewCommander::Command_PUTFILE
	const auto& d = *m_impl;
	if (path.empty()) return Result::InvalidArgument;
	ECodeType nSaveCharCode = static_cast<ECodeType>(encoding);
	if (nSaveCharCode == CODE_AUTODETECT) nSaveCharCode = static_cast<ECodeType>(d.info.encoding);
	if (!IsValidCodeOrCPType(nSaveCharCode)) return Result::InvalidArgument;
	std::unique_ptr<CCodeBase> pcSaveCode(CCodeFactory::CreateCodeBase(nSaveCharCode, 0));
	bool bBom = false;
	if (CCodeTypeName(nSaveCharCode).UseBom()) {
		bBom = d.info.bom;
	}
	if (selection) {
		// 選択範囲を出力
		CNativeW cMem;
		if (bBom) {
			CNativeW cmemBom;
			CUnicode().GetBom(cmemBom._GetMemory());
			cMem.AppendNativeData(cmemBom);
		}
		cMem.AppendString(selection->c_str(), selection->size());
		CMemory cDst;
		const EConvertResult e = pcSaveCode->UnicodeToCode(cMem, &cDst);
		if (e == RESULT_FAILURE) return Result::Failed;
		try {
			if (0 < cDst.GetRawLength()) {
				CBinaryOutputStream out(path.c_str(), true);
				out.Write(cDst.GetRawPtr(), cDst.GetRawLength());
				out.Close();
			}
		}
		catch (const CError_FileOpen&) {
			return Result::Failed;
		}
		catch (const CError_FileWrite&) {
			return Result::Failed;
		}
		return FromConvertResult(e);
	}
	// ファイル全体を出力（CWriteManager::WriteFile_From_CDocLineMgr、改行コードは変換しない）
	EConvertResult nRetVal = RESULT_COMPLETE;
	try {
		CBinaryOutputStream out(path.c_str(), true);
		bool first = true;
		for (const CDocLine* pcDocLine = d.lines.GetDocLineTop(); first || pcDocLine; first = false) {
			CNativeW cstrSrc;
			if (first) {
				CMemory cstrBomCheck;
				pcSaveCode->GetBom(&cstrBomCheck);
				if (bBom && 0 < cstrBomCheck.GetRawLength()) CUnicode().GetBom(cstrSrc._GetMemory());
			}
			if (pcDocLine) cstrSrc.AppendNativeData(pcDocLine->_GetDocLineDataWithEOL());
			CMemory cmemOutputBuffer;
			const EConvertResult e = pcSaveCode->UnicodeToCode(cstrSrc, &cmemOutputBuffer);
			if (e == RESULT_LOSESOME) nRetVal = RESULT_LOSESOME;
			if (e == RESULT_FAILURE) throw CError_FileWrite();
			out.Write(cmemOutputBuffer.GetRawPtr(), cmemOutputBuffer.GetRawLength());
			if (pcDocLine) pcDocLine = pcDocLine->GetNextLine();
		}
		out.Close();
	}
	catch (const CError_FileOpen&) {
		return Result::Failed;
	}
	catch (const CError_FileWrite&) {
		return Result::Failed;
	}
	return FromConvertResult(nRetVal);
}

std::optional<Text> Document::ReadFileForInsert(const Text& path, Encoding encoding, Result* pResult) const
{
	// 原版 CViewCommander::Command_INSFILE の読み込み
	const auto& d = *m_impl;
	if (pResult) *pResult = Result::Failed;
	if (path.empty()) return std::nullopt;
	ECodeType nSaveCharCode = static_cast<ECodeType>(encoding);
	if (nSaveCharCode == CODE_AUTODETECT) {
		EditInfo fi;
		if (CMRUFile().GetEditInfo(path.c_str(), &fi)) {
			nSaveCharCode = fi.m_nCharCode;
		} else {
			nSaveCharCode = static_cast<ECodeType>(d.info.encoding);
		}
	}
	// ここまできて文字コードが決定しないならどこかおかしい
	if (!IsValidCodeOrCPType(nSaveCharCode)) nSaveCharCode = CODE_SJIS;
	EConvertResult eRet = RESULT_COMPLETE;
	Text result;
	try {
		CFileLoad cfl(d.typeConfig.m_encoding);
		{
			const ReadWholeFileScope readWhole;	// 挿入の途中でファイルが短くなっても、読んだ時の内容（S87）
			cfl.FileOpen(path.c_str(), true, nSaveCharCode, 0);
		}
		CNativeW cBuf;
		CEol cEol;
		EConvertResult eRead;
		while (RESULT_FAILURE != (eRead = cfl.ReadLine(&cBuf, &cEol))) {
			if (eRead == RESULT_LOSESOME) eRet = RESULT_LOSESOME;
			result.append(cBuf.GetStringPtr(), cBuf.GetStringLength());
		}
		cfl.FileClose();
	}
	catch (const CError_FileOpen&) {
		return std::nullopt;
	}
	catch (const CError_FileRead&) {
		return std::nullopt;
	}
	if (pResult) *pResult = FromConvertResult(eRet);
	return result;
}

std::optional<Document::LineAttributes> Document::GetLineAttributes(std::int32_t line) const
{
	// 原版 CMacro::HandleFunction の F_GETLINEATTRIBUTE
	const auto& d = *m_impl;
	if (line < 0) return std::nullopt;
	const CDocLine* pcDocLine = d.lines.GetLine(CLogicInt(line));
	if (pcDocLine == nullptr) return std::nullopt;
	LineAttributes a;
	a.modified = CModifyVisitor().IsLineModified(pcDocLine, d.opeBuf.GetNoModifiedSeq());
	a.modifiedSeq = pcDocLine->m_sMark.m_cModified.GetSeq();
	a.bookmarked = pcDocLine->m_sMark.m_cBookmarked;
	a.diff = static_cast<DiffMark>(static_cast<int>(pcDocLine->m_sMark.m_cDiffmarked));
	a.funcListMark = pcDocLine->m_sMark.m_cFuncList.GetFuncListMark();
	return a;
}

bool Document::InsertSpace() const
{
	return m_impl->typeConfig.m_bInsSpace;
}

void Document::SetInsertSpace(bool on)
{
	m_impl->typeConfig.m_bInsSpace = on;
}

std::int32_t Document::StrWidth(const Text& text, std::int32_t startColumn) const
{
	// 原版 CMacro::HandleFunction の F_GETSTRWIDTH
	const auto& d = *m_impl;
	const WCHAR* pLine = text.c_str();
	int nLen = static_cast<int>(text.size());
	if (2 <= nLen && pLine[nLen - 2] == WCODE::CR && pLine[nLen - 1] == WCODE::LF) {
		nLen--;
	}
	const int nTabWidth = std::max<int>(1, (Int)d.layout.GetTabSpaceKetas());
	int nPosX = startColumn - 1;
	for (int i = 0; i < nLen; ) {
		if (pLine[i] == WCODE::TAB) {
			nPosX += nTabWidth - (nPosX % nTabWidth);
		} else {
			nPosX += (Int)CNativeW::GetKetaOfChar(pLine, nLen, i);
		}
		i += std::max(1, (int)(Int)CNativeW::GetSizeOfChar(pLine, nLen, i));
	}
	nPosX -= startColumn - 1;
	return nPosX;
}

std::int32_t Document::StrLayoutLength(const Text& text, std::int32_t startColumn) const
{
	// 原版 CMacro::HandleFunction の F_GETSTRLAYOUTLENGTH
	const auto& d = *m_impl;
	CDocLine tmpDocLine;
	tmpDocLine.SetDocLineString(text.c_str(), static_cast<int>(text.size()), ExtEolEnabled());
	const int tmpLenWithEol1 = tmpDocLine.GetLengthWithoutEOL() + (0 < tmpDocLine.GetEol().GetLen() ? 1 : 0);
	const CLayoutInt offset(startColumn - 1);
	const CLayout tmpLayout(&tmpDocLine, CLogicPoint(0, 0), CLogicInt(tmpLenWithEol1), COLORIDX_TEXT, offset, nullptr);
	const CLayoutInt width = LineIndexToColumn(d.layout, &tmpLayout, tmpDocLine.GetLengthWithEOL()) - offset;
	return (Int)width;
}

Text Document::SelectionInfoMessage(bool hasSelection, const LayoutPosition& fromPos, const LayoutPosition& toPos,
	bool box, bool selectingLock, bool byByte) const
{
	// 原版 CViewSelect::PrintSelectionInfoMsg（差分だけ変換する最適化はしない。結果は同じ）
	const auto& d = *m_impl;
	const CLayoutInt nLineCount = d.layout.GetLineCount();
	if (!hasSelection || fromPos.line >= nLineCount) {
		if (box) return Text(u"box selecting");
		if (selectingLock) return Text(u"selecting");
		return {};
	}
	const CLayoutPoint from(CLayoutInt(fromPos.x), CLayoutInt(fromPos.line));
	const CLayoutPoint to(CLayoutInt(toPos.x), CLayoutInt(toPos.line));
	int select_line;
	if (to.y >= nLineCount) {	// 最終行が実在しない
		select_line = (Int)(nLineCount - from.y + 1);
	} else {
		select_line = (Int)(to.y - from.y + 1);
	}
	WCHAR msg[128];
	if (box) {
		// 矩形の場合は幅と高さだけでごまかす
		int select_col = std::abs((Int)(from.x - to.x));
		const int nLayoutXDefault = std::max<int>(1, (Int)d.layout.GetWidthPerKeta());
		auto_sprintf(msg, u"%d col (%dpx) * %d lines selected.", select_col / nLayoutXDefault, select_col, select_line);
		return Text(msg);
	}
	int select_sum = 0;
	const CLayout* pcLayout = d.layout.SearchLineByLayoutY(from.GetY2());
	if (pcLayout) {
		if (byByte) {
			// 最終行の処理
			pcLayout = d.layout.SearchLineByLayoutY(to.GetY2());
			if (pcLayout) {
				if (LineColumnToIndex(d.layout, pcLayout, to.GetX2()) == 0) --select_line;
			} else {
				--select_line;
			}
			// 選択範囲の文字（原版 GetSelectedDataSimple）を文書の文字コードに変換したバイト数
			CLogicPoint ptFrom, ptTo;
			d.layout.LayoutToLogic(from, &ptFrom);
			d.layout.LayoutToLogic(to, &ptTo);
			const Text sel = GetText(Range{ Position{ (Int)ptFrom.y, (Int)ptFrom.x }, Position{ (Int)ptTo.y, (Int)ptTo.x } });
			CNativeW cmemW(sel.c_str(), sel.size());
			CMemory cmemCode;
			std::unique_ptr<CCodeBase> pCode(CCodeFactory::CreateCodeBase(static_cast<ECodeType>(d.info.encoding), false));
			pCode->UnicodeToCode(cmemW, &cmemCode);
			select_sum = (int)cmemCode.GetRawLength();
		} else {
			// 文字数でカウント
			if (from.y == to.y) {
				select_sum = (Int)(LineColumnToIndex(d.layout, pcLayout, to.GetX2()) - LineColumnToIndex(d.layout, pcLayout, from.GetX2()));
			} else {
				select_sum = (Int)(pcLayout->GetLengthWithoutEOL() + pcLayout->GetLayoutEol().GetLen()
					- LineColumnToIndex(d.layout, pcLayout, from.GetX2()));
				CLayoutInt nLineNum = from.GetY2() + CLayoutInt(1);
				const CLayoutInt nLineTo = to.GetY2();
				pcLayout = d.layout.SearchLineByLayoutY(nLineNum);
				for (; nLineNum < nLineTo && pcLayout; ++nLineNum) {
					const CLogicInt eolLen = pcLayout->GetLayoutEol().GetLen();
					select_sum += (Int)(pcLayout->GetLengthWithEOL() - (eolLen ? 1 : 0) + eolLen);
					pcLayout = pcLayout->GetNextLayout();
				}
				// 最終行の処理
				pcLayout = d.layout.SearchLineByLayoutY(nLineNum);
				if (pcLayout) {
					const int last_line_chars = (Int)LineColumnToIndex(d.layout, pcLayout, to.GetX2());
					select_sum += last_line_chars;
					if (last_line_chars == 0) --select_line;
				} else {
					--select_line;
				}
			}
		}
	}
	auto_sprintf(msg, u"%d %s (%d lines) selected.", select_sum, (byByte ? u"bytes" : u"chars"), select_line);
	return Text(msg);
}

} // namespace sakura::core
