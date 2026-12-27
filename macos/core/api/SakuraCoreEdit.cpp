/*! @file
	@brief Mac 版核心库的对外接口の実装：編集コマンド

	第 110 步（代码整理第 4 轮）で SakuraCore.cpp から分けた。内容はそのまま、場所だけ移した。
	全体の説明は SakuraCore.cpp の先頭、共通で使うものは SakuraCoreImpl.h。
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "StdAfx.h"
#include "SakuraCoreImpl.h"

#include "sakura_mac_strings.h"
#include "util/MessageBoxF.h"

namespace sakura::core {

// ---------------------------------------------------------------------------
// 编辑命令（第 29 步）
//
// 与原版 view/CViewCalc.cpp、view/CEditView_Command_New.cpp、view/CEditView.cpp、
// cmd/CViewCommander_Clipboard.cpp、cmd/CViewCommander_Edit_advanced.cpp 的处理相同。
// 原版的光标、选择范围在 CEditView 里，这里由参数给出，结果作为返回值交给界面层。
// ---------------------------------------------------------------------------

//! CViewCalc::LineColumnToIndex：排版行里横向位置 nColumn 处的字符下标（跨在 nColumn 上的字符算在前面）
CLogicInt LineColumnToIndex(const CLayoutMgr& mgr, const CLayout* pcLayout, CLayoutInt nColumn)
{
	CMemoryIterator it = mgr.CreateCMemoryIterator(pcLayout);
	while (!it.end()) {
		it.scanNext();
		if (it.getColumn() + it.getColumnDelta() > nColumn) {
			break;
		}
		it.addDelta();
	}
	return it.getIndex();
}

//! CViewCalc::LineColumnToIndex2：nColumn 在行末（包括换行符）之后时，pnLineAllColLen 是整行的宽度，否则是 0
CLogicInt LineColumnToIndex2(const CLayoutMgr& mgr, const CLayout* pcLayout, CLayoutInt nColumn, CLayoutInt* pnLineAllColLen)
{
	*pnLineAllColLen = CLayoutInt(0);
	CMemoryIterator it = mgr.CreateCMemoryIterator(pcLayout);
	while (!it.end()) {
		it.scanNext();
		if (it.getColumn() + it.getColumnDelta() > nColumn) {
			break;
		}
		it.addDelta();
	}
	const CLogicInt i2 = it.getIndex();
	if (i2 >= pcLayout->GetLengthWithEOL()) {
		*pnLineAllColLen = it.getColumn();
	}
	return i2;
}

//! CViewCalc::LineIndexToColumn：排版行里字符下标 nIndex 的横向位置
CLayoutInt LineIndexToColumn(const CLayoutMgr& mgr, const CLayout* pcLayout, CLogicInt nIndex)
{
	CMemoryIterator it = mgr.CreateCMemoryIterator(pcLayout);
	while (!it.end()) {
		it.scanNext();
		if (it.getIndex() + it.getIndexDelta() > nIndex) {
			break;
		}
		it.addDelta();
	}
	return it.getColumn();
}

namespace {

//! 排版行里的下标 → 逻辑位置
CLogicPoint LayoutIndexToLogic(const CLayout* pcLayout, CLogicInt nIndex)
{
	return CLogicPoint(pcLayout->GetLogicOffset() + nIndex, pcLayout->GetLogicLineNo());
}

//! 排版位置 → 逻辑位置。行末之后的位置（原版的フリーカーソル）改成行末：界面层的光标不放在行末之后
Position LayoutToLogicInLine(const Document& doc, const LayoutPosition& position)
{
	Position p = doc.LayoutToLogic(position);
	const std::int32_t nLines = doc.LineCount();
	if (p.line >= nLines) return doc.EndPosition();
	p.column = std::min<std::int32_t>(p.column, static_cast<std::int32_t>(doc.GetLine(p.line).size()));
	return p;
}

//! Command_INDENT 里的 IsIndentCharSpaceTab
bool IsSpaceOrTab(WCHAR ch)
{
	return ch == WCODE::SPACE || ch == WCODE::TAB;
}

} // namespace

EditSettings Document::GetEditSettings() const
{
	const auto& sEdit = GetDllShareData().m_Common.m_sEdit;
	const STypeConfig& t = m_impl->typeConfig;
	EditSettings e;
	e.copyWithoutSelection = sEdit.m_bEnableNoSelectCopy;
	e.lineModePaste = sEdit.m_bEnableLineModePaste;
	e.clearSelectionAfterCopy = sEdit.m_bCopyAndDisablSelection;
	e.autoColumnPaste = sEdit.m_bAutoColumnPaste;
	e.convertEolOnPaste = sEdit.m_bConvertEOLPaste;
	e.addEolAtWrapOnCopy = sEdit.m_bAddCRLFWhenCopy;
	e.insertSpacesForTab = t.m_bInsSpace;
	e.autoIndent = t.m_bAutoIndent;
	e.boxSelectLock = sEdit.m_bBoxSelectLock;
	e.smartIndentCpp = t.m_eSmartIndent == SMARTINDENT_CPP;
	e.smartIndentUndoSeparate = t.m_bIndentCppUndoSep;
	e.rtrimPrevLine = t.m_bRTrimPrevLine;
	return e;
}

Text Document::GetCopyText(const Range& range) const
{
	// CEditView::GetSelectedData の通常選択（引用符、行番号なし、改行コードはそのまま）
	const auto& d = *m_impl;
	if (!d.IsValidPosition(range.from) || !d.IsValidPosition(range.to) || !(range.from < range.to)) return {};
	const LayoutPosition from = LogicToLayout(range.from);
	const LayoutPosition to = LogicToLayout(range.to);
	const bool bAddCRLFWhenCopy = GetDllShareData().m_Common.m_sEdit.m_bAddCRLFWhenCopy;
	Text buffer;
	for (std::int32_t nLineNum = from.line; nLineNum <= to.line; ++nLineNum) {
		CLogicInt nLineLen;
		const CLayout* pcLayout = nullptr;
		const WCHAR* pLine = d.layout.GetLineStr(CLayoutInt(nLineNum), &nLineLen, &pcLayout);
		if (!pLine) break;
		const CLogicInt nIdxFrom = (nLineNum == from.line) ? LineColumnToIndex(d.layout, pcLayout, CLayoutInt(from.x)) : CLogicInt(0);
		const CLogicInt nIdxTo = (nLineNum == to.line) ? LineColumnToIndex(d.layout, pcLayout, CLayoutInt(to.x)) : nLineLen;
		if (nIdxTo - nIdxFrom == 0) continue;
		if (pcLayout->GetLayoutEol().IsValid()) {
			if (nIdxTo >= nLineLen) {
				buffer.append(&pLine[nIdxFrom], nLineLen - 1 - nIdxFrom);
				const CEol& eol = pcLayout->GetLayoutEol();
				buffer.append(eol.GetValue2(), eol.GetLen());
			} else {
				buffer.append(&pLine[nIdxFrom], nIdxTo - nIdxFrom);
			}
		} else {
			buffer.append(&pLine[nIdxFrom], nIdxTo - nIdxFrom);
			if (nIdxTo >= nLineLen && bAddCRLFWhenCopy) {	// 折り返し行に改行を付けてコピー
				buffer.append(d.newLineEol.GetValue2(), d.newLineEol.GetLen());
			}
		}
	}
	return buffer;
}

bool Document::CopyTextReaches(const Range& range, std::size_t limit) const
{
	const auto& d = *m_impl;
	if (!d.IsValidPosition(range.from) || !d.IsValidPosition(range.to) || !(range.from < range.to)) return false;
	// 两头的行可能只选了一部分，不数；CRLF 只算 1 个字符；代用字符一个算 2（两个一组是 4，落单的其实是 3）。都只会数少，不会数多
	const std::int32_t nFrom = LogicToLayout(range.from).line + 1;
	const std::int32_t nLines = LogicToLayout(range.to).line - nFrom;
	if (nLines <= 0) return false;
	const auto bytes = [](const CLayout* pLayout) {
		const WCHAR* p = pLayout->GetPtr();
		const int nLen = pLayout->GetLengthWithEOL();
		int n = nLen;
		for (int i = 0; i < nLen; ++i) n += (0x80 <= p[i]) + (0x800 <= p[i] && (p[i] & 0xF800) != 0xD800);
		return static_cast<std::size_t>(n);
	};

	// 先看几行：离 limit 还远时不用全部数
	constexpr std::int32_t nSamples = 16;
	std::size_t sampled = 0;
	for (std::int32_t i = 0; i < nSamples; ++i) {
		const std::int64_t nOffset = std::int64_t{ nLines - 1 } * i / (nSamples - 1);
		const CLayout* pLayout = d.layout.SearchLineByLayoutY(CLayoutInt(nFrom + static_cast<std::int32_t>(nOffset)));
		if (pLayout) sampled += bytes(pLayout);
	}
	if (static_cast<double>(sampled) / nSamples * nLines < static_cast<double>(limit) * 0.75) return false;

	std::size_t n = 0;
	const CLayout* pLayout = d.layout.SearchLineByLayoutY(CLayoutInt(nFrom));
	for (std::int32_t i = 0; i < nLines && pLayout; ++i, pLayout = pLayout->GetNextLayout()) {
		n += bytes(pLayout);
		if (limit <= n) return true;
	}
	return false;
}

Text Document::GetBoxText(const BoxRange& box) const
{
	// CEditView::GetSelectedData の矩形選択：各行の末尾に CRLF
	const auto& d = *m_impl;
	const bool bExtEol = ExtEolEnabled();
	Text buffer;
	for (std::int32_t nLineNum = box.top; nLineNum <= box.bottom; ++nLineNum) {
		CLogicInt nLineLen;
		const CLayout* pcLayout = nullptr;
		const WCHAR* pLine = d.layout.GetLineStr(CLayoutInt(nLineNum), &nLineLen, &pcLayout);
		if (pLine) {
			const CLogicInt nIdxFrom = LineColumnToIndex(d.layout, pcLayout, CLayoutInt(box.left));
			const CLogicInt nIdxTo = LineColumnToIndex(d.layout, pcLayout, CLayoutInt(box.right));
			if (nIdxTo - nIdxFrom > 0) {
				if (WCODE::IsLineDelimiter(pLine[nIdxTo - 1], bExtEol)) {
					buffer.append(&pLine[nIdxFrom], nIdxTo - nIdxFrom - 1);
				} else {
					buffer.append(&pLine[nIdxFrom], nIdxTo - nIdxFrom);
				}
			}
		}
		buffer.append(WCODE::CRLF, 2);
	}
	return buffer;
}

Text Document::GetLayoutLineCopyText(std::int32_t layoutLine) const
{
	// CEditView::CopyCurLine（改行コードはそのまま）
	const auto& d = *m_impl;
	const CLayout* pcLayout = d.layout.SearchLineByLayoutY(CLayoutInt(layoutLine));
	if (layoutLine < 0 || !pcLayout) return {};
	Text buffer(pcLayout->GetPtr(), pcLayout->GetLengthWithoutEOL());
	if (pcLayout->GetLayoutEol().GetLen() != 0) {
		buffer.append(pcLayout->GetLayoutEol().GetValue2(), pcLayout->GetLayoutEol().GetLen());
	} else if (GetDllShareData().m_Common.m_sEdit.m_bAddCRLFWhenCopy) {
		buffer.append(WCODE::CRLF, 2);
	}
	return buffer;
}

// ----- 第 59 步：复制的各种方式（原版 CEditView::GetSelectedData・CopyCurLine・CopySelectedAllLines、Command_COPY_COLOR_HTML） -----

namespace {
//! CTextArea::DetectWidthOfLineNumberArea_calculate（bLayout = true：排版行数。USE_LOG10 なし）
int LineNumberAreaWidth(const CLayoutMgr& layout, const STypeConfig& type)
{
	const int nAllLines = static_cast<int>(layout.GetLineCount());
	if (0 < nAllLines) {
		int nWork = 100;	// power<10, LINENUMWIDTH_MIN>::value
		int i;
		for (i = LINENUMWIDTH_MIN; i < type.m_nLineNumWidth; ++i) {
			nWork *= 10;
		}
		for (; i < LINENUMWIDTH_MAX; ++i) {
			if (nWork > nAllLines) break;
			nWork *= 10;
		}
		return i + 1;
	}
	return type.m_nLineNumWidth + 1;
}
} // namespace

Text Document::GetCopyText(const Range& range, bool bAddCRLFWhenCopy, Eol neweol, bool hasQuote, const Text& quote,
						   bool bWithLineNumber) const
{
	// CEditView::GetSelectedData の通常選択
	const auto& d = *m_impl;
	if (!d.IsValidPosition(range.from) || !d.IsValidPosition(range.to) || !(range.from < range.to)) return {};
	const LayoutPosition from = LogicToLayout(range.from);
	const LayoutPosition to = LogicToLayout(range.to);
	const CEol appendEol(static_cast<EEolType>(neweol));
	int nLineNumCols = 0;
	const Text spaces(20, u' ');	// pszSpaces
	if (bWithLineNumber) {
		nLineNumCols = LineNumberAreaWidth(d.layout, d.typeConfig) + 1;
	}
	Text buffer;
	for (std::int32_t nLineNum = from.line; nLineNum <= to.line; ++nLineNum) {
		CLogicInt nLineLen;
		const CLayout* pcLayout = nullptr;
		const WCHAR* pLine = d.layout.GetLineStr(CLayoutInt(nLineNum), &nLineLen, &pcLayout);
		if (!pLine) break;
		const CLogicInt nIdxFrom = (nLineNum == from.line) ? LineColumnToIndex(d.layout, pcLayout, CLayoutInt(from.x)) : CLogicInt(0);
		const CLogicInt nIdxTo = (nLineNum == to.line) ? LineColumnToIndex(d.layout, pcLayout, CLayoutInt(to.x)) : nLineLen;
		if (nIdxTo - nIdxFrom == 0) continue;
		if (hasQuote && !quote.empty()) {	// 先頭に付ける引用符
			buffer += quote;
		}
		if (bWithLineNumber) {	// 行番号を付与する
			const std::string num = " " + std::to_string(nLineNum + 1) + ":";
			const int lineNumLen = static_cast<int>(num.size());
			if (nLineNumCols - lineNumLen > 0) buffer.append(spaces, 0, std::min<size_t>(20, nLineNumCols - lineNumLen));
			for (char c : num) buffer += static_cast<WCHAR>(c);
		}
		if (pcLayout->GetLayoutEol().IsValid()) {
			if (nIdxTo >= nLineLen) {
				buffer.append(&pLine[nIdxFrom], nLineLen - 1 - nIdxFrom);
				const CEol& eol = (neweol == Eol::None) ? pcLayout->GetLayoutEol() : appendEol;
				buffer.append(eol.GetValue2(), eol.GetLen());
			} else {
				buffer.append(&pLine[nIdxFrom], nIdxTo - nIdxFrom);
			}
		} else {
			buffer.append(&pLine[nIdxFrom], nIdxTo - nIdxFrom);
			if (nIdxTo >= nLineLen) {
				if (bAddCRLFWhenCopy || hasQuote || bWithLineNumber) {	// 折り返し行に改行を付けてコピー・引用符・行番号
					const CEol& eol = (neweol == Eol::None) ? d.newLineEol : appendEol;
					buffer.append(eol.GetValue2(), eol.GetLen());
				}
			}
		}
	}
	return buffer;
}

Text Document::GetLayoutLineCopyText(std::int32_t layoutLine, bool bAddCRLFWhenCopy, Eol neweol) const
{
	// CEditView::CopyCurLine
	const auto& d = *m_impl;
	const CLayout* pcLayout = layoutLine < 0 ? nullptr : d.layout.SearchLineByLayoutY(CLayoutInt(layoutLine));
	if (!pcLayout) return {};
	Text buffer(pcLayout->GetPtr(), pcLayout->GetLengthWithoutEOL());
	if (pcLayout->GetLayoutEol().GetLen() != 0) {
		const CEol eol = (neweol == Eol::None) ? pcLayout->GetLayoutEol() : CEol(static_cast<EEolType>(neweol));
		buffer.append(eol.GetValue2(), eol.GetLen());
	} else if (bAddCRLFWhenCopy) {
		if (neweol == Eol::None) {
			buffer.append(WCODE::CRLF, 2);
		} else {
			const CEol eol(static_cast<EEolType>(neweol));
			buffer.append(eol.GetValue2(), eol.GetLen());
		}
	}
	return buffer;
}

void Document::GetAllLinesSelection(const LayoutPosition& from, const LayoutPosition& to, bool box,
									LayoutPosition& newFrom, LayoutPosition& newTo) const
{
	// CEditView::CopySelectedAllLines の「選択範囲内の全行を選択状態にする」
	const auto& d = *m_impl;
	newFrom = from;
	newTo = to;
	const CLayout* pcLayout = d.layout.SearchLineByLayoutY(CLayoutInt(from.line));
	if (!pcLayout) return;
	newFrom.x = static_cast<std::int32_t>(pcLayout->GetIndent());
	pcLayout = d.layout.SearchLineByLayoutY(CLayoutInt(to.line));
	if (pcLayout && (box || to.x > pcLayout->GetIndent())) {
		// 選択範囲を次行頭まで拡大する
		newTo.line = to.line + 1;
		pcLayout = pcLayout->GetNextLayout();
	}
	newTo.x = pcLayout ? static_cast<std::int32_t>(pcLayout->GetIndent()) : 0;
	// CCaret::GetAdjustCursorPos：EOF行を超えていたら座標修正
	const std::int32_t nLayoutLineCount = static_cast<std::int32_t>(d.layout.GetLineCount());
	if (newTo.line >= nLayoutLineCount) {
		if (0 < nLayoutLineCount) {
			newTo.line = nLayoutLineCount - 1;
			const CLayout* pcLast = d.layout.SearchLineByLayoutY(CLayoutInt(newTo.line));
			if (pcLast->GetLayoutEol().IsNone()) {
				newTo.x = static_cast<std::int32_t>(LineIndexToColumn(d.layout, pcLast, CLogicInt(pcLast->GetLengthWithEOL())));
			} else {
				newTo.line++;	// EOFだけの行
				newTo.x = 0;
			}
		} else {
			newTo = LayoutPosition{};	// 空のファイル
		}
	}
}

namespace {
//! (GetRValue(c) << 16) + (GetGValue(c) << 8) + GetBValue(c)：COLORREF（0x00BBGGRR）→ 0xRRGGBB
unsigned HtmlRgb(COLORREF c)
{
	const unsigned v = static_cast<unsigned>(c);
	return ((v & 0xFF) << 16) + (((v >> 8) & 0xFF) << 8) + ((v >> 16) & 0xFF);
}

//! Command_COPY_COLOR_HTML の AppendHTMLColor
bool AppendHTMLColor(const SColorAttr& sColorAttrLast, SColorAttr& sColorAttrLast2,
					 const SFontAttr& sFontAttrLast, SFontAttr& sFontAttrLast2,
					 const WCHAR* pAppendStr, int nLen, Text& cmemClip)
{
	if (sFontAttrLast.m_bBoldFont != sFontAttrLast2.m_bBoldFont || sFontAttrLast.m_bUnderLine != sFontAttrLast2.m_bUnderLine
		|| sColorAttrLast.m_cTEXT != sColorAttrLast2.m_cTEXT || sColorAttrLast.m_cBACK != sColorAttrLast2.m_cBACK) {
		if (sFontAttrLast2.m_bBoldFont) {
			cmemClip += u"</b>";
		}
		if (sFontAttrLast2.m_bUnderLine) {
			if (sColorAttrLast.m_cTEXT != sColorAttrLast2.m_cTEXT || sColorAttrLast.m_cBACK != sColorAttrLast2.m_cBACK || sFontAttrLast.m_bUnderLine != sFontAttrLast2.m_bUnderLine) {
				cmemClip += u"</u>";
			}
		}
		if (sColorAttrLast.m_cTEXT != sColorAttrLast2.m_cTEXT || sColorAttrLast.m_cBACK != sColorAttrLast2.m_cBACK) {
			if (sColorAttrLast2.m_cTEXT != (COLORREF)-1) {
				cmemClip += u"</span>";
			}
			if (sColorAttrLast.m_cTEXT != (COLORREF)-1) {
				char szColor[80];
				const unsigned dwTEXTColor = HtmlRgb(sColorAttrLast.m_cTEXT);
				const unsigned dwBACKColor = HtmlRgb(sColorAttrLast.m_cBACK);
				std::snprintf(szColor, sizeof(szColor), "<span style=\"color:#%06x;background-color:#%06x\">", dwTEXTColor, dwBACKColor);
				for (const char* p = szColor; *p; ++p) cmemClip += static_cast<WCHAR>(*p);
			}
		}
		if (sFontAttrLast.m_bUnderLine) {
			if (sColorAttrLast.m_cTEXT != sColorAttrLast2.m_cTEXT || sColorAttrLast.m_cBACK != sColorAttrLast2.m_cBACK || sFontAttrLast.m_bUnderLine != sFontAttrLast2.m_bUnderLine) {
				cmemClip += u"<u>";
			}
		}
		if (sFontAttrLast.m_bBoldFont) {
			cmemClip += u"<b>";
		}
		sColorAttrLast2 = sColorAttrLast;
		sFontAttrLast2 = sFontAttrLast;
	}
	for (int i = 0; i < nLen; ++i) {
		switch (pAppendStr[i]) {
		case u'&': cmemClip += u"&amp;"; break;
		case u'<': cmemClip += u"&lt;"; break;
		case u'>': cmemClip += u"&gt;"; break;
		default: cmemClip += pAppendStr[i]; break;
		}
	}
	if (0 < nLen) {
		return WCODE::IsLineDelimiter(pAppendStr[nLen - 1], GetDllShareData().m_Common.m_sEdit.m_bEnableExtEol);
	}
	return false;
}

/*!
	CColor_Found の代わり（Mac 版の核心库には編集画面がない）：Document::SearchMarks の位置で開始・終了する。
	原版の BeginColor は nPos から始まる一致、EndColor は一致の終わり以降で真。
*/
struct FoundMarks {
	std::vector<SearchMark> marks;
	bool active = false;
	int end = 0;
	std::uint8_t color = 0;

	bool End(int nPos)
	{
		if (active && end <= nPos) { active = false; return true; }
		return false;
	}
	bool Begin(int nPos)
	{
		if (active) return false;
		for (const auto& m : marks) {
			if (m.from == nPos) { active = true; end = m.to; color = m.color; return true; }
		}
		return false;
	}
};
} // namespace

Text Document::GetColorHtml(const LayoutPosition& selFrom, const LayoutPosition& selTo, bool bBoxSelecting, bool bLineNumber,
							const Text& searchKey, const SearchOptions& searchOptions)
{
	// Command_COPY_COLOR_HTML
	auto& d = *m_impl;
	if (selFrom == selTo) return {};
	const STypeConfig& type = d.typeConfig;
	const bool bLineNumLayout = GetDllShareData().m_Common.m_sEdit.m_bAddCRLFWhenCopy || bBoxSelecting;
	CLayoutRect rcSel;
	TwoPointToRect(&rcSel, CLayoutPoint(CLayoutInt(selFrom.x), CLayoutInt(selFrom.line)),
				   CLayoutPoint(CLayoutInt(selTo.x), CLayoutInt(selTo.line)));
	auto lineColumnToIndex = [&](const CLayout* pcLayout, CLayoutInt x) { return LineColumnToIndex(d.layout, pcLayout, x); };

	CLogicRange sSelectLogic;
	sSelectLogic.Clear(-1);
	const CLayout* pcLayoutTop = nullptr;
	{
		const CLayout* pcLayout;
		{
			CLogicInt nLineLenTmp;
			d.layout.GetLineStr(rcSel.top, &nLineLenTmp, &pcLayout);
		}
		pcLayoutTop = pcLayout;
		CLayoutInt i = rcSel.top;
		for (; pcLayout != nullptr && i <= rcSel.bottom; i++, pcLayout = pcLayout->GetNextLayout()) {
			CLogicInt nIdxFrom;
			CLogicInt nIdxTo;
			if (bBoxSelecting) {
				nIdxFrom = lineColumnToIndex(pcLayout, rcSel.left);
				nIdxTo = lineColumnToIndex(pcLayout, rcSel.right);
				if (nIdxTo - nIdxFrom > 0) {
					const WCHAR* pLine = pcLayout->GetPtr();
					if (pLine[nIdxTo - 1] == LCHAR('\n') || pLine[nIdxTo - 1] == LCHAR('\r')) {
						--nIdxTo;
					}
				}
				if (i == rcSel.top) {
					sSelectLogic.SetFromY(pcLayout->GetLogicLineNo());
					sSelectLogic.SetFromX(nIdxFrom);
				}
				if (i == rcSel.bottom) {
					sSelectLogic.SetToY(pcLayout->GetLogicLineNo());
					sSelectLogic.SetToX(nIdxTo);
				}
			} else {
				if (i == rcSel.top) {
					nIdxFrom = lineColumnToIndex(pcLayout, rcSel.left);
					sSelectLogic.SetFromY(pcLayout->GetLogicLineNo());
					sSelectLogic.SetFromX(nIdxFrom);
				}
				if (i == rcSel.bottom) {
					nIdxTo = lineColumnToIndex(pcLayout, rcSel.right);
					sSelectLogic.SetToY(pcLayout->GetLogicLineNo());
					sSelectLogic.SetToX(nIdxTo);
				}
			}
		}
		if (sSelectLogic.GetTo().x == -1) {
			sSelectLogic.SetToY(d.lines.GetLineCount());
			sSelectLogic.SetToX(CLogicInt(0));
		}
	}
	if (!pcLayoutTop) return {};
	// 行番号の幅を計算
	Text szLineFormatPad;	// "%{i}d:" の桁
	int nLineNumberDigits = 0;
	Text cmemNullLine;
	if (bLineNumber) {
		int nLineNumberMax;
		if (type.m_bLineNumIsCRLF) {
			nLineNumberMax = sSelectLogic.GetTo().GetY();
		} else {
			nLineNumberMax = static_cast<int>(rcSel.bottom);
		}
		int nWork = 10;
		int i;
		cmemNullLine += u' ';
		for (i = 1; i < 12; ++i) {
			if (nWork > nLineNumberMax) break;
			nWork *= 10;
			cmemNullLine += u' ';
		}
		cmemNullLine += u':';
		nLineNumberDigits = i;
	}
	auto appendLineNumber = [&](Text& clip, int n) {
		std::string s = std::to_string(n);
		while (static_cast<int>(s.size()) < nLineNumberDigits) s.insert(s.begin(), ' ');
		for (char c : s) clip += static_cast<WCHAR>(c);
		clip += u':';
	};
	Text cmemClip;
	{
		const COLORREF cBACK = type.m_ColorInfoArr[COLORIDX_TEXT].m_sColorAttr.m_cBACK;
		const unsigned dwBACKColor = HtmlRgb(cBACK);
		char szBuf[64];
		std::snprintf(szBuf, sizeof(szBuf), "<pre style=\"background-color:#%06x\">", dwBACKColor);
		for (const char* p = szBuf; *p; ++p) cmemClip += static_cast<WCHAR>(*p);
	}
	CLayoutInt nLayoutLineNum = rcSel.top;
	const CLogicInt nLineNumLast = sSelectLogic.GetTo().y;
	const CDocLine* pcDocLine = pcLayoutTop->GetDocLineRef();
	const CLayout* pcLayout = pcLayoutTop;
	while (pcLayout && pcLayout->GetLogicOffset()) {
		pcLayout = pcLayout->GetPrevLayout();
	}
	SColorAttr sColorAttr = { (COLORREF)-1, (COLORREF)-1 };
	SColorAttr sColorAttrNext = { (COLORREF)-1, (COLORREF)-1 };
	SColorAttr sColorAttrLast = { (COLORREF)-1, (COLORREF)-1 };
	SColorAttr sColorAttrLast2 = { (COLORREF)-1, (COLORREF)-1 };
	SFontAttr sFontAttr = { false, false };
	SFontAttr sFontAttrNext = { false, false };
	SFontAttr sFontAttrLast = { false, false };
	SFontAttr sFontAttrLast2 = { false, false };
	d.ActivateColors();
	d.RestartColorTime(RegexOperationBudget());
	CColorStrategyPool* pool = CColorStrategyPool::getInstance();
	for (CLogicInt nLineNum = sSelectLogic.GetFrom().y; nLineNum <= nLineNumLast; nLineNum++, pcDocLine = pcDocLine->GetNextLine()) {
		if (pcDocLine == nullptr || pcLayout == nullptr) break;
		pool->NotifyOnStartScanLogic();
		FoundMarks found;
		if (!searchKey.empty()) found.marks = SearchMarks(nLineNum, searchKey, searchOptions);
		CColorStrategy* pStrategyNormal = nullptr;
		CColorStrategy* pStrategy = nullptr;
		const CStringRef cStringLine(pcDocLine->GetPtr(), pcDocLine->GetLengthWithEOL());
		{
			pStrategy = pStrategyNormal = pool->GetStrategyByColor(pcLayout->GetColorTypePrev());
			if (pStrategy) {
				pStrategy->InitStrategyStatus();
				pStrategy->SetStrategyColorInfo(pcLayout->GetColorInfo());
			}
			const int nColorIdx = ToColorInfoArrIndex(pcLayout->GetColorTypePrev());
			if (-1 != nColorIdx) {
				const ColorInfo& info = type.m_ColorInfoArr[nColorIdx];
				sFontAttr = info.m_sFontAttr;
				sColorAttr = info.m_sColorAttr;
			}
		}
		const WCHAR* pLine = pcDocLine->GetPtr();
		for (; pcLayout && pcLayout->GetLogicLineNo() == nLineNum; nLayoutLineNum++, pcLayout = pcLayout->GetNextLayout()) {
			CLogicInt nIdxFrom;
			CLogicInt nIdxTo;
			const int nLineLen = pcLayout->GetLengthWithoutEOL() + pcLayout->GetLayoutEol().GetLen();
			if (nLayoutLineNum < rcSel.top) {
				nIdxTo = nIdxFrom = CLogicInt(-1);
			} else {
				if (bBoxSelecting) {
					nIdxFrom = lineColumnToIndex(pcLayout, rcSel.left);
					nIdxTo = lineColumnToIndex(pcLayout, rcSel.right);
					if (nIdxTo - nIdxFrom > 0) {
						const WCHAR* pLine2 = pcLayout->GetPtr();
						if (pLine2[nIdxTo - 1] == LCHAR('\n') || pLine2[nIdxTo - 1] == LCHAR('\r')) {
							--nIdxTo;
						}
					}
				} else {
					nIdxFrom = (nLayoutLineNum == rcSel.top) ? sSelectLogic.GetFrom().x : CLogicInt(0);
					nIdxTo = (nLayoutLineNum == rcSel.bottom) ? sSelectLogic.GetTo().x : CLogicInt(nLineLen);
				}
			}
			// 最後の改行の次の行番号を表示しないように
			if (nIdxTo == 0 && nLayoutLineNum == rcSel.bottom) {
				break;
			}
			if (bLineNumber) {
				if (type.m_bLineNumIsCRLF) {
					if (pcLayout->GetLogicOffset() != 0) {
						if (bLineNumLayout) {
							cmemClip += cmemNullLine;
						}
					} else {
						appendLineNumber(cmemClip, nLineNum + 1);
					}
				} else {
					if (bLineNumLayout || pcLayout->GetLogicOffset() == 0) {
						appendLineNumber(cmemClip, static_cast<int>(nLayoutLineNum) + 1);
					}
				}
			}
			const int nLineStart = pcLayout->GetLogicOffset();
			int nBgnLogic = nIdxFrom + nLineStart;
			int iLogic = nLineStart;
			bool bAddCRLF = false;
			for (; iLogic < nLineStart + nLineLen; ++iLogic) {
				// GetColorStrategyHTML
				bool bChange = false;
				if (found.End(iLogic)) bChange = true;
				if (found.Begin(iLogic)) bChange = true;
				if (pStrategyNormal && pStrategyNormal->EndColor(cStringLine, iLogic)) {
					pStrategyNormal = nullptr;
					bChange = true;
				}
				if (!pStrategyNormal) {
					const int size = pool->GetStrategyCount();
					for (int i = 0; i < size; i++) {
						if (pool->GetStrategy(i)->BeginColor(cStringLine, iLogic)) {
							pStrategyNormal = pool->GetStrategy(i);
							bChange = true;
							break;
						}
					}
				}
				if (bChange) {
					const EColorIndexType color = found.active ? static_cast<EColorIndexType>(found.color)
															   : (pStrategyNormal ? pStrategyNormal->GetStrategyColor() : COLORIDX_TEXT);
					const int nColorIdx = ToColorInfoArrIndex(color);
					if (-1 != nColorIdx) {
						const ColorInfo& info = type.m_ColorInfoArr[nColorIdx];
						sColorAttrNext = info.m_sColorAttr;
						sFontAttrNext = info.m_sFontAttr;
					}
				}
				if (nIdxFrom != -1 && nIdxFrom + nLineStart <= iLogic && iLogic <= nIdxTo + nLineStart) {
					if (nIdxFrom + nLineStart == iLogic) {
						sColorAttrLast = sColorAttrNext;
						sFontAttrLast = sFontAttrNext;
					} else if (nIdxFrom + nLineStart < iLogic
							   && (sFontAttr.m_bBoldFont != sFontAttrNext.m_bBoldFont || sFontAttr.m_bUnderLine != sFontAttrNext.m_bUnderLine
								   || sColorAttr.m_cTEXT != sColorAttrNext.m_cTEXT || sColorAttr.m_cBACK != sColorAttrNext.m_cBACK)) {
						bAddCRLF = AppendHTMLColor(sColorAttrLast, sColorAttrLast2, sFontAttrLast, sFontAttrLast2,
												   pLine + nBgnLogic, iLogic - nBgnLogic, cmemClip);
						sColorAttrLast = sColorAttrNext;
						sFontAttrLast = sFontAttrNext;
						nBgnLogic = iLogic;
					} else if (nIdxTo + nLineStart == iLogic) {
						bAddCRLF = AppendHTMLColor(sColorAttrLast, sColorAttrLast2, sFontAttrLast, sFontAttrLast2,
												   pLine + nBgnLogic, iLogic - nBgnLogic, cmemClip);
						nBgnLogic = iLogic;
					}
				}
				sColorAttr = sColorAttrNext;
				sFontAttr = sFontAttrNext;
			}
			if (nIdxFrom != -1 && nIdxTo + nLineStart == iLogic) {
				bAddCRLF = AppendHTMLColor(sColorAttrLast, sColorAttrLast2, sFontAttrLast, sFontAttrLast2,
										   pLine + nBgnLogic, iLogic - nBgnLogic, cmemClip);
			}
			if (bLineNumber) {
				bool bAddLineNum = true;
				const CLayout* pcLayoutNext = pcLayout->GetNextLayout();
				if (pcLayoutNext) {
					bAddLineNum = type.m_bLineNumIsCRLF || bLineNumLayout || pcLayoutNext->GetLogicOffset() == 0;
				}
				if (bAddLineNum) {
					if (sFontAttrLast2.m_bBoldFont) cmemClip += u"</b>";
					if (sFontAttrLast2.m_bUnderLine) cmemClip += u"</u>";
					if (sColorAttrLast2.m_cTEXT != (COLORREF)-1) cmemClip += u"</span>";
					sFontAttrLast.m_bBoldFont = sFontAttrLast2.m_bBoldFont = false;
					sFontAttrLast.m_bUnderLine = sFontAttrLast2.m_bUnderLine = false;
					sColorAttrLast.m_cTEXT = sColorAttrLast2.m_cTEXT = (COLORREF)-1;
					sColorAttrLast.m_cBACK = sColorAttrLast2.m_cBACK = (COLORREF)-1;
				}
			}
			if (bLineNumLayout && !bAddCRLF) {
				cmemClip.append(WCODE::CRLF, 2);
			}
		}
		if (pcLayout && pcLayout->GetLogicLineNo() == nLineNum) break;	// 原版：最後の改行の次の行番号の break で while を抜ける
	}
	if (sFontAttrLast2.m_bBoldFont) cmemClip += u"</b>";
	if (sFontAttrLast2.m_bUnderLine) cmemClip += u"</u>";
	if (sColorAttrLast2.m_cTEXT != (COLORREF)-1) cmemClip += u"</span>";
	cmemClip += u"</pre>";
	return cmemClip;
}

std::optional<Text> Document::ClipboardDecode(const std::string& data, std::int32_t nMode, std::int32_t nEndMode) const
{
	// CClipboard::GetClipboardByFormat（nMode -1 以上）
	size_t nLength = GetLengthByMode(data, nMode, nEndMode);
	const BYTE* pData = reinterpret_cast<const BYTE*>(data.data());
	if (nMode == -1) {
		// バイナリモード。1byteをU+00-U+ffにマッピング
		Text text;
		for (size_t i = 0; i < nLength; i++) text += static_cast<WCHAR>(pData[i]);
		return text;
	}
	auto eMode = static_cast<ECodeType>(nMode);
	if (!IsValidCodeType(eMode)) {
		CCodeMediator mediator(m_impl->typeConfig.m_encoding);
		eMode = mediator.CheckKanjiCode(data.data(), nLength);
		if (!IsValidCodeType(eMode)) {
			eMode = CODE_DEFAULT;
		}
		if (-1 == nEndMode) {
			nLength = GetLengthByMode(data, eMode, nEndMode);
		}
	}
	if (eMode == CODE_UNICODE) {
		Text text(nLength / sizeof(WCHAR), u'\0');
		std::memcpy(text.data(), pData, text.size() * sizeof(WCHAR));
		return text;
	}
	CMemory cmem;
	cmem.SetRawData(pData, nLength);
	CNativeW mem;
	if (nullptr != cmem.GetRawPtr()) {
		std::unique_ptr<CCodeBase> pCode(CCodeFactory::CreateCodeBase(eMode, GetDllShareData().m_Common.m_sFile.GetAutoMIMEdecode()));
		if (RESULT_FAILURE == pCode->CodeToUnicode(cmem, &mem)) {
			return std::nullopt;
		}
	}
	return Text(mem.GetStringPtr(), mem.GetStringLength());
}

LayoutPosition Document::InsertAtLayout(const LayoutPosition& at, const Text& text)
{
	// CEditView::InsertData_CEditView：行末より右に挿入するときは空白を埋める
	auto& d = *m_impl;
	CLogicInt nLineLen;
	const CLayout* pcLayout = nullptr;
	const WCHAR* pLine = d.layout.GetLineStr(CLayoutInt(at.line), &nLineLen, &pcLayout);
	const int nSpWidth = std::max<int>(1, CharWidth());	// 原版 CalcTextWidth3(L" ", 1)
	Text data;
	CLogicPoint ptInsert;
	if (pLine) {
		CLayoutInt nLineAllColLen;
		LineColumnToIndex2(d.layout, pcLayout, CLayoutInt(at.x), &nLineAllColLen);
		if (nLineAllColLen > 0) {
			// 行終端より右に挿入しようとした：終端直前から挿入位置まで空白を埋める
			const int nGap = pcLayout->GetLayoutEol().IsValid() ? at.x - static_cast<int>(nLineAllColLen) + 1
															   : at.x - static_cast<int>(nLineAllColLen);
			for (int i = 0; i < nGap; i += nSpWidth) {
				data += u' ';
			}
			ptInsert = LayoutIndexToLogic(pcLayout, pcLayout->GetLengthWithoutEOL());
		} else {
			d.layout.LayoutToLogic(CLayoutPoint(CLayoutInt(at.x), CLayoutInt(at.line)), &ptInsert);
		}
	} else {
		// EOF より下：行頭から空白を埋める
		for (int i = 0; i < at.x; i += nSpWidth) {
			data += u' ';
		}
		const Position end = EndPosition();
		ptInsert = ToLogic(end);
	}
	data += text;
	if (data.empty()) {
		return LogicToLayout(FromLogic(ptInsert));
	}
	const CLogicPoint ptNew = d.ReplaceWithUndo(CLogicRange(ptInsert, ptInsert), data.data(), static_cast<int>(data.size()));
	return LogicToLayout(FromLogic(ptNew));
}

namespace {

//! 矩形の 1 行の文字（改行は含まない）
struct BoxRow {
	CLogicRange range;
	CLayoutInt column;	//!< range の始まりの桁
};

/*!
	矩形の行を下から順に処理する（原版の DeleteData・ConvSelectedArea の矩形選択）。文字のない行は飛ばす。
	行の範囲は、1 つ下の行を処理する前に調べておく：折り返した行では、下の行が縮むと次の文字が上の行の右端へ移ってくるので、
	処理した後で調べると、選んでいない文字まで矩形の桁に入る
*/
template <class Body> void ForEachBoxRowFromBottom(const CLayoutMgr& layout, const BoxRange& box, const Body& body)
{
	const bool bExtEol = ExtEolEnabled();
	std::optional<BoxRow> below;
	for (std::int32_t nLineNum = box.bottom; nLineNum >= box.top - 1; nLineNum--) {
		std::optional<BoxRow> row;
		CLogicInt nLineLen;
		const CLayout* pcLayout = nullptr;
		if (const WCHAR* pLine = box.top <= nLineNum ? layout.GetLineStr(CLayoutInt(nLineNum), &nLineLen, &pcLayout) : nullptr) {
			const CLogicInt nIdxFrom = LineColumnToIndex(layout, pcLayout, CLayoutInt(box.left));
			CLogicInt nIdxTo = LineColumnToIndex(layout, pcLayout, CLayoutInt(box.right));
			for (CLogicInt i = nIdxFrom; i <= nIdxTo && i < nLineLen; ++i) {
				if (WCODE::IsLineDelimiter(pLine[i], bExtEol)) {
					nIdxTo = i;
					break;
				}
			}
			if (0 < nIdxTo - nIdxFrom) {
				row = BoxRow{ CLogicRange(LayoutIndexToLogic(pcLayout, nIdxFrom), LayoutIndexToLogic(pcLayout, nIdxTo)),
							  LineIndexToColumn(layout, pcLayout, nIdxFrom) };
			}
		}
		if (below) body(*below);
		below = row;
	}
}

} // namespace

Position Document::DeleteBox(const BoxRange& box)
{
	// CEditView::DeleteData の矩形選択：下の行から削除する
	auto& d = *m_impl;
	BeginEdit();
	ForEachBoxRowFromBottom(d.layout, box, [&](const BoxRow& row) { d.ReplaceWithUndo(row.range, nullptr, 0); });
	EndEdit();
	// 選択エリアの先頭へカーソルを移動。EOL より左なら文字の単位にそろえる
	CLayoutPoint caretOld(CLayoutInt(box.left), CLayoutInt(box.top));
	if (const CLayout* pcLayout = d.layout.SearchLineByLayoutY(CLayoutInt(box.top));
		pcLayout && CLayoutInt(box.left) <= pcLayout->CalcLayoutWidth(d.layout)) {
		const CLogicInt nIdxCaret = LineColumnToIndex(d.layout, pcLayout, CLayoutInt(box.left));
		caretOld.SetX(LineIndexToColumn(d.layout, pcLayout, nIdxCaret));
	}
	return LayoutToLogicInLine(*this, LayoutPosition{ static_cast<std::int32_t>(caretOld.GetY2()), static_cast<std::int32_t>(caretOld.GetX2()) });
}

void Document::PasteBox(const LayoutPosition& at, const Text& text)
{
	// Command_PASTEBOX：各行を同じ桁に挿入する
	auto& d = *m_impl;
	const bool bExtEol = ExtEolEnabled();
	const int nPasteSize = static_cast<int>(text.size());
	const WCHAR* szPaste = text.data();
	BeginEdit();
	std::int32_t nCount = 0;	// カーソル位置からのオフセット行数
	for (int nBgn = 0, nPos = 0; nBgn < nPasteSize;) {
		if (nPos == nPasteSize || WCODE::IsLineDelimiter(szPaste[nPos], bExtEol)) {
			const std::int32_t row = at.line + nCount;
			// 現在位置にデータを挿入
			if (nPos - nBgn > 0) {
				InsertAtLayout(LayoutPosition{ row, at.x }, Text(&szPaste[nBgn], nPos - nBgn));
			}
			// 行末に改行が無い場合（最後の行、折り返し行）は改行を挿入する
			bool bAddLastCR = false;
			CLogicInt nLineLen;
			const CLayout* pcLayout = nullptr;
			const WCHAR* pLine = d.layout.GetLineStr(CLayoutInt(row), &nLineLen, &pcLayout);
			if (pLine && 1 <= nLineLen) {
				if (!WCODE::IsLineDelimiter(pLine[nLineLen - 1], bExtEol)) {
					bAddLastCR = true;
				}
			} else {
				bAddLastCR = true;
			}
			if (bAddLastCR) {
				const CLogicPoint ptEnd = pcLayout ? LayoutIndexToLogic(pcLayout, nLineLen) : ToLogic(EndPosition());
				d.ReplaceWithUndo(CLogicRange(ptEnd, ptEnd), d.newLineEol.GetValue2(), d.newLineEol.GetLen());
			}
			if (nPos + 1 < nPasteSize && szPaste[nPos] == WCODE::CR && szPaste[nPos + 1] == WCODE::LF) {
				nBgn = nPos + 2;
			} else {
				nBgn = nPos + 1;
			}
			nPos = nBgn;
			++nCount;
		} else {
			++nPos;
		}
	}
	EndEdit();
}

BoxRange Document::IndentBox(const BoxRange& boxIn, const Text& text, IndentKind kind, Position* pCaret)
{
	auto& d = *m_impl;
	const SuppressUndoCaret suppressUndoCaret(d);
	BoxRange box = boxIn;
	const CLayoutInt nMaxLineLayout = d.layout.GetMaxLineLayout();
	// Command_INDENT ver1：SPACE か TAB のインデントで矩形選択桁がゼロの時は選択範囲を最大にする
	if (kind != IndentKind::None && box.left == box.right) {
		box.right = static_cast<std::int32_t>(nMaxLineLayout);
		return box;
	}
	if (text.empty()) return box;

	// Command_INDENT ver0 の矩形選択
	const bool bSoftTab = (kind == IndentKind::Tab && d.typeConfig.m_bInsSpace);
	const CLayoutInt nTabSpace = d.layout.GetTabSpace();
	const CLayoutInt left(box.left), right(box.right);
	CLayoutInt minOffset(-1);
	bool alignFullWidthChar = kind == IndentKind::Tab && 0 == left % nTabSpace;
	alignFullWidthChar = alignFullWidthChar || (kind == IndentKind::Space && 1 == right - left);
	BeginEdit();
	for (bool insertionWasDone = false;; alignFullWidthChar = false) {
		minOffset = CLayoutInt(-1);
		for (std::int32_t nLineNum = box.top; nLineNum <= box.bottom; ++nLineNum) {
			const CLayout* pcLayout = d.layout.SearchLineByLayoutY(CLayoutInt(nLineNum));
			CLogicInt nIdxFrom, nIdxTo;
			CLayoutInt xLayoutFrom, xLayoutTo;
			bool reachEndOfLayout = false;
			if (pcLayout) {
				// 指定された桁に対応する行のデータ内の位置を調べる
				const struct {
					CLayoutInt keta;
					CLogicInt* outLogicX;
					CLayoutInt* outLayoutX;
				} sortedKetas[] = {
					{ left, &nIdxFrom, &xLayoutFrom },
					{ right, &nIdxTo, &xLayoutTo },
					{ CLayoutInt(-1), nullptr, nullptr }
				};
				CMemoryIterator it = d.layout.CreateCMemoryIterator(pcLayout);
				for (int i = 0; 0 <= sortedKetas[i].keta; ++i) {
					for (; !it.end(); it.addDelta()) {
						if (sortedKetas[i].keta == it.getColumn()) {
							break;
						}
						it.scanNext();
						if (sortedKetas[i].keta < it.getColumn() + it.getColumnDelta()) {
							break;
						}
					}
					*sortedKetas[i].outLogicX = it.getIndex();
					*sortedKetas[i].outLayoutX = it.getColumn();
				}
				reachEndOfLayout = it.end();
			} else {
				nIdxFrom = nIdxTo = CLogicInt(0);
				xLayoutFrom = xLayoutTo = CLayoutInt(0);
				reachEndOfLayout = true;
			}
			const bool emptyLine = !pcLayout || 0 == pcLayout->GetLengthWithoutEOL();
			const bool selectionIsOutOfLine = reachEndOfLayout && (
				(pcLayout && pcLayout->GetLayoutEol().IsValid()) ? xLayoutFrom == xLayoutTo : xLayoutTo < left);

			// 入力文字の挿入位置
			const CLayoutInt xInsert = selectionIsOutOfLine ? left : xLayoutFrom;

			// TABやスペースインデントの時
			if (kind != IndentKind::None) {
				if (emptyLine || selectionIsOutOfLine) {
					continue;	// インデント対象が存在しない部分（改行文字の後ろや空行）には挿入しない
				}
				// 範囲の左端にある文字がインデント文字で、右端までに末尾が含まれていないときは挿入しない
				if (nIdxFrom == nIdxTo && pcLayout && IsSpaceOrTab(pcLayout->GetPtr()[nIdxFrom]) && left < right) {
					continue;
				}
				// 全角文字の左側の桁揃え
				if (alignFullWidthChar && (xInsert == left || (pcLayout && IsSpaceOrTab(pcLayout->GetPtr()[nIdxFrom])))) {
					minOffset = CLayoutInt(0);
					continue;
				}
			}

			// 現在位置にデータを挿入
			const LayoutPosition inserted = InsertAtLayout(LayoutPosition{ nLineNum, static_cast<std::int32_t>(xInsert) },
														   bSoftTab ? TabText(static_cast<std::int32_t>(xInsert)) : text);
			insertionWasDone = true;
			const CLayoutInt xInserted(inserted.x);
			minOffset = t_min(
				0 <= minOffset ? minOffset : nMaxLineLayout,
				xInsert <= xInserted ? xInserted - xInsert : t_max(CLayoutInt(0), nMaxLineLayout - xInsert));
		}
		if (insertionWasDone || !alignFullWidthChar) {
			break;	// 文字の挿入が行われた、または挿入を控えたせいではない
		}
	}
	EndEdit();

	// 挿入された文字の分だけ選択範囲を後ろにずらす
	if (0 < minOffset) {
		box.left = static_cast<std::int32_t>(t_min(left + minOffset, nMaxLineLayout));
		box.right = static_cast<std::int32_t>(t_min(right + minOffset, nMaxLineLayout));
	}
	// カーソルを選択範囲の左上へ移動
	if (pCaret) *pCaret = LayoutToLogicInLine(*this, LayoutPosition{ box.top, box.left });
	return box;
}

std::int32_t Document::IndentLines(std::int32_t top, std::int32_t bottom, const Text& text)
{
	// Command_INDENT の通常選択(複数行)
	auto& d = *m_impl;
	const SuppressUndoCaret suppressUndoCaret(d);
	if (text.empty()) return bottom;
	// 1.0.2：対象の行が多いとき：位置を先に全部調べて、行のデータだけ書き換え、レイアウトは最後に 1 回作り直す
	// （対象は多くても bottom - top 行なので、それで足りなければ調べない）
	if (d.WantsBulkForLineEdits(bottom - top)) {
		std::vector<CLogicPoint> targets;
		bool bKnown = true;
		const CLayout* p = d.layout.SearchLineByLayoutY(CLayoutInt(top));
		for (std::int32_t i = top; i < bottom && p; i++, p = p->GetNextLayout()) {
			if (p->GetLogicOffset() > 0 || p->GetLengthWithoutEOL() == 0) continue;
			CLogicPoint pt;
			if (!d.LayoutRoundTrip(CLogicPoint(CLogicInt(0), p->GetLogicLineNo()), &pt)) { bKnown = false; break; }
			targets.push_back(pt);
		}
		if (bKnown && d.WantsBulkForLineEdits(static_cast<int>(targets.size()))) {
			const int nRows = static_cast<int>(d.layout.GetLineCount());
			BeginEdit();
			{
				const Impl::BulkScope scope(d, true);
				for (const CLogicPoint& pt : targets) {
					d.ReplaceWithUndo(CLogicRange(pt, pt), text.data(), static_cast<int>(text.size()));
				}
			}
			EndEdit();
			return bottom + static_cast<std::int32_t>(d.layout.GetLineCount()) - nRows;
		}
	}
	BeginEdit();
	for (std::int32_t i = top; i < bottom; i++) {
		const CLayoutInt nLineCountPrev = d.layout.GetLineCount();
		const CLayout* pcLayout = d.layout.SearchLineByLayoutY(CLayoutInt(i));
		if (nullptr == pcLayout ||						// テキストが無いEOLの行は無視
			pcLayout->GetLogicOffset() > 0 ||			// 折り返し行は無視
			pcLayout->GetLengthWithoutEOL() == 0) {		// 改行のみの行は無視する
			continue;
		}
		InsertAtLayout(LayoutPosition{ i, 0 }, text);
		if (nLineCountPrev != d.layout.GetLineCount()) {
			bottom += static_cast<std::int32_t>(d.layout.GetLineCount() - nLineCountPrev);	// 行数が変化した
		}
	}
	EndEdit();
	return bottom;
}

std::int32_t Document::UnindentLines(std::int32_t top, std::int32_t bottom, char16_t ch)
{
	// Command_UNINDENT の通常選択
	auto& d = *m_impl;
	const WCHAR wcChar = static_cast<WCHAR>(ch);
	// 1.0.2：対象の行が多いとき：消す範囲を先に全部調べて、行のデータだけ書き換え、レイアウトは最後に 1 回作り直す（IndentLines と同じ）
	if (d.WantsBulkForLineEdits(bottom - top)) {
		std::vector<CLogicRange> targets;
		const int nTabSpaces = static_cast<int>(d.layout.GetTabSpaceKetas());
		const CLayout* p = d.layout.SearchLineByLayoutY(CLayoutInt(top));
		for (std::int32_t i = top; i < bottom && p; i++, p = p->GetNextLayout()) {
			if (p->GetLogicOffset() > 0) continue;
			const WCHAR* pLine = p->GetPtr();
			const int nLen = p->GetLengthWithEOL();
			int nDel = 0;
			if (0 < nLen && pLine[0] == wcChar) {
				nDel = 1;
			} else if (WCODE::TAB == wcChar) {
				while (nDel < nLen && nDel < nTabSpaces && pLine[nDel] == WCODE::SPACE) nDel++;
			}
			if (0 == nDel) continue;
			const CLogicInt nLine = p->GetLogicLineNo();
			targets.push_back(CLogicRange(CLogicPoint(CLogicInt(0), nLine), CLogicPoint(CLogicInt(nDel), nLine)));
		}
		if (d.WantsBulkForLineEdits(static_cast<int>(targets.size()))) {
			const int nRows = static_cast<int>(d.layout.GetLineCount());
			BeginEdit();
			{
				const Impl::BulkScope scope(d, true);
				for (const CLogicRange& range : targets) d.ReplaceWithUndo(range, nullptr, 0);
			}
			EndEdit();
			return bottom + static_cast<std::int32_t>(d.layout.GetLineCount()) - nRows;
		}
	}
	BeginEdit();
	for (std::int32_t i = top; i < bottom; i++) {
		const CLayoutInt nLineCountPrev = d.layout.GetLineCount();
		CLogicInt nLineLen;
		const CLayout* pcLayout = nullptr;
		const WCHAR* pLine = d.layout.GetLineStr(CLayoutInt(i), &nLineLen, &pcLayout);
		if (nullptr == pcLayout || pcLayout->GetLogicOffset() > 0) {	// 折り返し以降の行はインデント処理を行わない
			continue;
		}
		CLogicInt nDelLen;
		if (WCODE::TAB == wcChar) {
			if (pLine[0] == wcChar) {
				nDelLen = CLogicInt(1);
			} else {
				// 削り取る半角スペース数 (1～タブ幅分)
				CLogicInt i2;
				const CLogicInt nTabSpaces = CLogicInt(static_cast<Int>(d.layout.GetTabSpaceKetas()));
				for (i2 = CLogicInt(0); i2 < nLineLen; i2++) {
					if (WCODE::SPACE != pLine[i2]) break;
					if (i2 >= nTabSpaces) break;
				}
				if (0 == i2) continue;
				nDelLen = i2;
			}
		} else {
			if (pLine[0] != wcChar) continue;
			nDelLen = CLogicInt(1);
		}
		d.ReplaceWithUndo(CLogicRange(LayoutIndexToLogic(pcLayout, CLogicInt(0)), LayoutIndexToLogic(pcLayout, nDelLen)), nullptr, 0);
		if (nLineCountPrev != d.layout.GetLineCount()) {
			bottom += static_cast<std::int32_t>(d.layout.GetLineCount() - nLineCountPrev);
		}
	}
	EndEdit();
	return bottom;
}

Text Document::TabText(std::int32_t x) const
{
	// Command_INDENT の SSoftTabData：[SPACEの挿入] のときは次の TAB 位置までの空白
	const auto& d = *m_impl;
	if (!d.typeConfig.m_bInsSpace) return Text(1, u'\t');
	const int nTab = std::max<int>(1, static_cast<int>(d.layout.GetTabSpace()));
	const int nSpWidth = std::max<int>(1, static_cast<int>(d.layout.GetWidthPerKeta()));
	const int nXWidth = nSpWidth - 1;
	const int nLen = (nTab + nXWidth - (x + nXWidth) % nTab) / nSpWidth;
	return Text(std::max(1, nLen), u' ');
}

Text Document::AutoIndentText(const Position& caret) const
{
	// Command_WCHAR のオートインデント
	const auto& d = *m_impl;
	const STypeConfig& t = d.typeConfig;
	if (!t.m_bAutoIndent) return {};
	const CDocLine* pcDocLine = d.lines.GetLine(CLogicInt(caret.line));
	if (!pcDocLine) return {};
	CLogicInt nLineLen;
	const WCHAR* pLine = pcDocLine->GetDocLineStrWithEOL(&nLineLen);
	if (!pLine) return {};
	CLogicInt nPos(0);
	for (; nPos < nLineLen && nPos < caret.column;) {
		const CLogicInt nCharChars = CNativeW::GetSizeOfChar(pLine, nLineLen, nPos);
		bool bIndentChar = false;
		// その他のインデント文字
		if (0 < nCharChars && pLine[nPos] != L'\0' && t.m_szIndentChars[0] != L'\0') {
			WCHAR szCurrent[10];
			wmemcpy(szCurrent, &pLine[nPos], nCharChars);
			szCurrent[nCharChars] = L'\0';
			bIndentChar = nullptr != wcsstr(t.m_szIndentChars, szCurrent);
		}
		if (!bIndentChar && !(nCharChars == 1 && WCODE::IsIndentChar(pLine[nPos], t.m_bAutoIndent_ZENSPACE))) {
			break;
		}
		nPos += nCharChars;
	}
	return Text(pLine, nPos);
}

namespace {

//! CPPキーワードで始まっていれば true（原版 CType_Cpp.cpp の IsHeadCppKeyword）
bool IsHeadCppKeywordMac(const WCHAR* pData)
{
	if (wcsncmp_literal(pData, LTEXT("case")) == 0) return true;
	if (wcsncmp_literal(pData, LTEXT("default:")) == 0) return true;
	if (wcsncmp_literal(pData, LTEXT("public:")) == 0) return true;
	if (wcsncmp_literal(pData, LTEXT("private:")) == 0) return true;
	if (wcsncmp_literal(pData, LTEXT("protected:")) == 0) return true;
	return false;
}

struct SCommentBlockMac {
	int nFirst;
	int nLast;
};

bool IsCommentBlockMac(const std::vector<SCommentBlockMac>& arr, int pos)
{
	for (const auto& b : arr) {
		if (b.nFirst <= pos && pos <= b.nLast) return true;
	}
	return false;
}

} // namespace

std::optional<Position> Document::SmartIndentCpp(const Position& caret, char16_t ch)
{
	// 原版 CEditView::SmartIndent_CPP（types/CType_Cpp.cpp）。caret は入力した文字（改行）の後のカーソル
	auto& d = *m_impl;
	const STypeConfig& t = d.typeConfig;
	WCHAR wcChar = static_cast<WCHAR>(ch);
	if (wcChar == WCODE::LF) wcChar = WCODE::CR;
	if (!(wcChar == WCODE::CR || wcschr(LTEXT(":{}()"), wcChar) != nullptr)) return std::nullopt;

	const CLogicInt caretY(caret.line);
	CLogicRange sRangeA;
	sRangeA.Clear(-1);
	const WCHAR wcCharOrg = wcChar;
	int nCaretPosX_PHY = caret.column;
	int nWork = 0;

	CLogicInt nLineLen(0);
	const CDocLine* pCaretLine = d.lines.GetLine(caretY);
	const WCHAR* pLine = pCaretLine ? pCaretLine->GetDocLineStrWithEOL(&nLineLen) : nullptr;
	if (nullptr == pLine) {
		if (WCODE::CR != wcChar) return std::nullopt;
		sRangeA.Set(CLogicPoint(0, caretY));
	} else {
		if (WCODE::CR != wcChar) {
			nWork = nCaretPosX_PHY - 1;
		} else {
			// CRが入力された時、カーソル直後の識別子をインデントする。'}' や ')' ならその入力と同じ処理
			int i;
			for (i = nCaretPosX_PHY; i < nLineLen; i++) {
				if (WCODE::TAB != pLine[i] && WCODE::SPACE != pLine[i]) break;
			}
			if (i < nLineLen) {
				const int nCharChars = CNativeW::GetSizeOfChar(pLine, nLineLen, i);
				if (1 == nCharChars && (pLine[i] == L')' || pLine[i] == L'}')) {
					wcChar = pLine[i];
				}
				nCaretPosX_PHY = i;
				nWork = nCaretPosX_PHY;
			} else {
				nWork = nCaretPosX_PHY;
			}
		}
		int i;
		for (i = 0; i < nWork; i++) {
			if (WCODE::TAB != pLine[i] && WCODE::SPACE != pLine[i]) break;
		}
		if (i < nWork) {
			if ((L':' == wcChar && IsHeadCppKeywordMac(&pLine[i]))
				|| (L'{' == wcChar && L'#' != pLine[i])
				|| (L'(' == wcChar && L'#' != pLine[i])) {
			} else {
				return std::nullopt;
			}
		} else {
			if (L':' == wcChar) return std::nullopt;
		}
		sRangeA.SetFrom(CLogicPoint(0, caretY));
		sRangeA.SetTo(CLogicPoint(i, caretY));
	}

	// 対応する括弧をさがす
	int nLevel = 0;
	std::vector<WCHAR> data;
	int nDataLen = 0;
	CLogicInt j;
	for (j = caretY; j >= CLogicInt(0); --j) {
		CLogicInt nLineLen2(0);
		const CDocLine* pDocLine2 = d.lines.GetLine(j);
		const WCHAR* pLine2 = pDocLine2 ? pDocLine2->GetDocLineStrWithEOL(&nLineLen2) : nullptr;
		int nCharChars;
		int k;
		if (j == caretY) {
			// EOF のみの行もスマートインデントの対象にする
			if (nullptr == pLine2) {
				if (caretY == d.lines.GetLineCount()) continue;	// EOF のみの行
				break;
			}
			nCharChars = static_cast<int>(&pLine2[nWork] - CNativeW::GetCharPrev(pLine2, nLineLen2, &pLine2[nWork]));
			k = nWork - nCharChars;
		} else {
			if (nullptr == pLine2) break;
			nCharChars = static_cast<int>(&pLine2[nLineLen2] - CNativeW::GetCharPrev(pLine2, nLineLen2, &pLine2[nLineLen2]));
			k = nLineLen2 - nCharChars;
		}

		// コメント・文字列検索
		const bool bCommentStringCheck = t.m_bIndentCppStringIgnore || t.m_bIndentCppCommentIgnore;
		std::vector<SCommentBlockMac> arrCommentBlock;
		if (bCommentStringCheck) {
			int nMode = 0;
			int nBegin = -1;
			CLayoutPoint pointLayout;
			d.layout.LogicToLayout(CLogicPoint(CLogicInt(0), j), &pointLayout);
			const CLayout* layout = d.layout.SearchLineByLayoutY(pointLayout.GetY2());
			if (layout) {
				switch (layout->GetColorTypePrev()) {
				case COLORIDX_SSTRING:
					if (t.m_bIndentCppStringIgnore) { nMode = 2; nBegin = 0; }
					break;
				case COLORIDX_WSTRING:
					if (t.m_bIndentCppStringIgnore) { nMode = 1; nBegin = 0; }
					break;
				case COLORIDX_BLOCK1:
					if (t.m_bIndentCppCommentIgnore) { nMode = 3; nBegin = 0; }
					break;
				default:
					break;
				}
			}
			for (int n = 0; n < nLineLen2; n++) {
				switch (nMode) {
				case 0:
					if (t.m_bIndentCppStringIgnore && L'"' == pLine2[n]) {
						nMode = 1; nBegin = n;
					} else if (t.m_bIndentCppStringIgnore && L'\'' == pLine2[n]) {
						nMode = 2; nBegin = n;
					} else if (t.m_bIndentCppCommentIgnore && n + 1 < nLineLen2 && '/' == pLine2[n] && '*' == pLine2[n + 1]) {
						nMode = 3; nBegin = n; n++;
					} else if (t.m_bIndentCppCommentIgnore && n + 1 < nLineLen2 && '/' == pLine2[n] && '/' == pLine2[n + 1]) {
						arrCommentBlock.push_back({ n, nLineLen2 - 1 });
						n = nLineLen2 - 1;
					}
					break;
				case 1:
					if (L'\\' == pLine2[n]) {
						n++;
					} else if (L'"' == pLine2[n]) {
						arrCommentBlock.push_back({ nBegin, n });
						nBegin = -1; nMode = 0;
					}
					break;
				case 2:
					if (L'\\' == pLine2[n]) {
						n++;
					} else if (L'\'' == pLine2[n]) {
						arrCommentBlock.push_back({ nBegin, n });
						nBegin = -1; nMode = 0;
					}
					break;
				case 3:
					if (n + 1 < nLineLen2 && '*' == pLine2[n] && '/' == pLine2[n + 1]) {
						arrCommentBlock.push_back({ nBegin, n + 1 });
						nBegin = -1; nMode = 0; n++;
					}
					break;
				default:
					break;
				}
			}
			if (0 < nBegin) {
				// 終わりのない文字列orコメント
				arrCommentBlock.push_back({ nBegin, static_cast<int>(nLineLen2) });
			}
			if (j == caretY && wcCharOrg != WCODE::CR) {
				if (IsCommentBlockMac(arrCommentBlock, caret.column)) {
					// もし最後に入力した文字がコメント内だったら何もしない
					return std::nullopt;
				}
			}
		}

		for (; k >= 0;) {
			if (1 == nCharChars && (L'}' == pLine2[k] || L')' == pLine2[k])) {
				if (0 < k && L'\'' == pLine2[k - 1] && nLineLen2 - 1 > k && L'\'' == pLine2[k + 1]) {
				} else if (bCommentStringCheck && IsCommentBlockMac(arrCommentBlock, k)) {
				} else {
					// 同じ行の場合
					if (j == caretY) {
						if (L'{' == wcChar && L'}' == pLine2[k]) { wcChar = L'}'; nLevel--; }
						if (L'(' == wcChar && L')' == pLine2[k]) { wcChar = L')'; nLevel--; }
					}
					nLevel++;
				}
			}
			if (1 == nCharChars && (L'{' == pLine2[k] || L'(' == pLine2[k])) {
				if (0 < k && L'\'' == pLine2[k - 1] && nLineLen2 - 1 > k && L'\'' == pLine2[k + 1]) {
				} else if (bCommentStringCheck && IsCommentBlockMac(arrCommentBlock, k)) {
				} else {
					// 同じ行の場合
					if (j == caretY) {
						if (L'{' == wcChar && L'{' == pLine2[k]) return std::nullopt;
						if (L'(' == wcChar && L'(' == pLine2[k]) return std::nullopt;
					}
					if (0 == nLevel) {
						break;
					} else {
						nLevel--;
					}
				}
			}
			nCharChars = static_cast<int>(&pLine2[k] - CNativeW::GetCharPrev(pLine2, nLineLen2, &pLine2[k]));
			if (0 == nCharChars) nCharChars = 1;
			k -= nCharChars;
		}
		if (k < 0) {
			// この行にはない
			continue;
		}

		int m;
		for (m = 0; m < nLineLen2; m++) {
			if (WCODE::TAB != pLine2[m] && WCODE::SPACE != pLine2[m]) break;
		}
		nDataLen = m;
		data.assign(pLine2, pLine2 + nDataLen);
		if (WCODE::CR == wcChar || L'{' == wcChar || L'(' == wcChar) {
			// TABキーがSPACE挿入の設定なら追加インデントもSPACEにする
			if (t.m_bInsSpace) {
				CKetaXInt col(0);
				int i = 0;
				while (i < nDataLen) {
					const int nChars = CNativeW::GetSizeOfChar(data.data(), nDataLen, i);
					const CKetaXInt nCharKetas = CNativeW::GetKetaOfChar(data.data(), nDataLen, i);
					if (nChars == 1 && WCODE::TAB == data[i]) {
						col += d.layout.GetActualTabSpaceKetas(col);
					} else {
						col += nCharKetas;
					}
					i += nChars;
				}
				const int nSpaces = static_cast<int>(d.layout.GetActualTabSpaceKetas(col));
				data.insert(data.end(), nSpaces, WCODE::SPACE);
				nDataLen += nSpaces;
			} else {
				data.push_back(WCODE::TAB);
				++nDataLen;
			}
		}
		break;
	}
	if (j < 0) {
		// 対応する括弧が見つからなかった
		if (WCODE::CR == wcChar) return std::nullopt;
		data.clear();
		nDataLen = 0;
	}

	// 調整後のカーソル位置
	const CLogicPoint ptCP(nCaretPosX_PHY - sRangeA.GetTo().x + nDataLen, caretY);

	const int nSrcLen = sRangeA.GetTo().x - sRangeA.GetFrom().x;
	if (nSrcLen >= 1024 - 1) return std::nullopt;
	std::vector<WCHAR> src;
	if (pLine) src.assign(pLine + sRangeA.GetFrom().x, pLine + sRangeA.GetFrom().x + nSrcLen);

	CLayoutRange sRangeLayout;
	d.layout.LogicToLayout(sRangeA, &sRangeLayout);
	const bool bChange = !((0 == nDataLen && sRangeLayout.IsOne())
		|| (nDataLen == nSrcLen && std::equal(data.begin(), data.end(), src.begin())));
	if (bChange) {
		BeginEdit();
		d.ReplaceWithUndo(sRangeA, data.data(), nDataLen);
		AppendMoveCaret(Position{ static_cast<std::int32_t>(ptCP.y), static_cast<std::int32_t>(ptCP.x) });
		EndEdit();
	}
	return Position{ static_cast<std::int32_t>(ptCP.y), static_cast<std::int32_t>(ptCP.x) };
}

bool Document::RTrimPrevLine(const Position& caret)
{
	// 原版 CEditView::RTrimPrevLine（改行時に末尾の空白を削除）：カーソルの前の行の末尾の空白を消す
	auto& d = *m_impl;
	if (caret.line <= 0) return false;
	const CDocLine* pDocLine = d.lines.GetLine(CLogicInt(caret.line - 1));
	if (!pDocLine) return false;
	const int nLineLen = pDocLine->GetLengthWithoutEOL();
	const WCHAR* pLine = pDocLine->GetPtr();
	if (nullptr == pLine || nLineLen <= 0) return false;
	int i = 0;
	int j = 0;
	while (i < nLineLen) {
		const int nCharChars = CNativeW::GetSizeOfChar(pLine, nLineLen, i);
		if (!WCODE::IsBlank(pLine[i])) j = i + nCharChars;
		i += nCharChars;
	}
	if (j >= nLineLen) return false;
	BeginEdit();
	d.ReplaceWithUndo(CLogicRange(CLogicPoint(j, caret.line - 1), CLogicPoint(nLineLen, caret.line - 1)), nullptr, 0);
	AppendMoveCaret(caret);
	EndEdit();
	return true;
}

Text Document::ConvertEolToNewLine(const Text& text) const
{
	// CViewCommander::ConvertEol
	const CEol& eol = m_impl->newLineEol;
	const bool bExtEol = ExtEolEnabled();
	Text converted;
	converted.reserve(text.size());
	for (size_t i = 0; i < text.size(); i++) {
		if (WCODE::IsLineDelimiter(text[i], bExtEol)) {
			if (text[i] == WCODE::CR && i + 1 < text.size() && text[i + 1] == WCODE::LF) {
				i++;
			}
			converted.append(eol.GetValue2(), eol.GetLen());
		} else {
			converted += text[i];
		}
	}
	return converted;
}

Position Document::DeleteLayoutLine(std::int32_t layoutLine, std::int32_t x)
{
	// Command_DELETE_LINE：レイアウト行を改行まで削除して、カーソルは元の桁へ
	auto& d = *m_impl;
	const CLayout* pcLayout = d.layout.SearchLineByLayoutY(CLayoutInt(layoutLine));
	if (layoutLine < 0 || !pcLayout) return EndPosition();
	const CLogicPoint ptFrom = LayoutIndexToLogic(pcLayout, CLogicInt(0));
	CLogicPoint ptTo;
	if (const CLayout* pNext = pcLayout->GetNextLayout()) {
		ptTo = LayoutIndexToLogic(pNext, CLogicInt(0));
	} else if (pcLayout->GetLayoutEol().IsValid()) {
		ptTo = CLogicPoint(CLogicInt(0), pcLayout->GetLogicLineNo() + 1);
	} else {
		ptTo = LayoutIndexToLogic(pcLayout, pcLayout->GetLengthWithoutEOL());
	}
	d.ReplaceWithUndo(CLogicRange(ptFrom, ptTo), nullptr, 0);

	// 行削除した後、カーソル位置が行端より右にならないように調整する（フリーカーソルでないとき）
	const CLayout* pcNew = d.layout.SearchLineByLayoutY(CLayoutInt(layoutLine));
	if (!pcNew) return EndPosition();
	CLayoutInt nAllColLen;
	const CLogicInt nIndex = LineColumnToIndex2(d.layout, pcNew, CLayoutInt(x), &nAllColLen);
	CLayoutInt xNew = nAllColLen;
	if (0 < xNew) {
		xNew--;
	} else {
		xNew = LineIndexToColumn(d.layout, pcNew, nIndex);
	}
	return LayoutToLogicInLine(*this, LayoutPosition{ layoutLine, static_cast<std::int32_t>(xNew) });
}

// ----- 単語・行単位の編集、ソート、トリム（第 56 步） -----

bool Document::DuplicateLayoutLine(const LayoutPosition& caret, Position* pCaret)
{
	// Command_DUPLICATELINE：行頭に移動して、その排版行（改行を含む）を挿入、カーソルは次の行の同じ位置
	auto& d = *m_impl;
	const CLayout* pcLayout = d.layout.SearchLineByLayoutY(CLayoutInt(caret.line));
	if (caret.line < 0 || !pcLayout) return false;
	const bool bCRLF = pcLayout->GetLayoutEol().IsValid();
	const bool bAddCRLF = !bCRLF && caret.line == static_cast<std::int32_t>(d.layout.GetLineCount()) - 1;
	// ※pcLayout->GetLengthWithEOL() は EOL の長さを必ず 1 にするので使えない（原版のコメント）
	Text buf(pcLayout->GetPtr(), pcLayout->GetLengthWithoutEOL() + pcLayout->GetLayoutEol().GetLen());
	if (bAddCRLF) {
		buf.append(d.newLineEol.GetValue2(), d.newLineEol.GetLen());
	}
	BeginEdit();
	InsertAtLayout(LayoutPosition{ caret.line, 0 }, buf);
	EndEdit();
	if (pCaret) *pCaret = LayoutToLogicInLine(*this, LayoutPosition{ caret.line + 1, caret.x });
	return true;
}

namespace {

/*!
	CConversionFacade の変換（原版 CEditView::ConvSelectedArea の中）。nStartColumn は桁（TAB の位置）
	@retval false 1.0.2（卡死测试）：メモリを確保できず data が空になった（約 10 億文字を超えた。メッセージは表示済み）。
	              data で置き換えると本文がなくなるので、何も変えないこと
*/
bool ConvertText(const CLayoutMgr& layout, const STypeConfig& type, EFunctionCode code, int nStartColumn, CNativeW& data)
{
	const int nFailures = CMemory::GetAllocFailureCount();
	CConversionFacade(layout.GetTabSpaceKetas(), nStartColumn, ExtEolEnabled(), type.m_encoding, GetCharWidthCache())
		.ConvMemory(code, data);
	return CMemory::GetAllocFailureCount() == nFailures;
}

} // namespace

Position Document::ConvertRange(const Range& range, FunctionCode code)
{
	// ConvSelectedArea の通常選択：選択範囲のテキスト（GetSelectedDataSimple）を変換して ReplaceData_CEditView
	auto& d = *m_impl;
	if (!d.IsValidPosition(range.from) || !d.IsValidPosition(range.to) || range.to < range.from) return range.to;
	CNativeW cmemBuf;
	{
		const Text text = GetText(range);
		if (CMemory::GetMaxBufferSize() < (text.size() + 8) * sizeof(WCHAR)) {
			// 1.0.2（卡死测试）：CNativeW に入らない（空になる）ので、何も変えない
			WarningMessage(nullptr, LS(STR_MAC_CONVERT_TOO_LONG));
			return range.to;
		}
		cmemBuf.SetString(text.data(), text.size());
	}
	const int nLayoutXDefault = std::max<int>(1, static_cast<int>(d.layout.GetWidthPerKeta()));
	const int nStartColumn = LogicToLayout(range.from).x / nLayoutXDefault;
	if (!ConvertText(d.layout, d.typeConfig, static_cast<EFunctionCode>(code), nStartColumn, cmemBuf)) return range.to;
	BeginEdit();
	const CLogicPoint ptNew = d.ReplaceWithUndo(CLogicRange(ToLogic(range.from), ToLogic(range.to)),
												cmemBuf.GetStringPtr(), static_cast<int>(cmemBuf.GetStringLength()));
	EndEdit();
	return FromLogic(ptNew);
}

Position Document::ConvertBox(const BoxRange& box, FunctionCode code)
{
	// ConvSelectedArea の矩形選択：下の行から、各行の矩形の部分を削除して変換したものを同じ位置に挿入
	auto& d = *m_impl;
	const SuppressUndoCaret suppressUndoCaret(d);
	const int nLayoutXDefault = std::max<int>(1, static_cast<int>(d.layout.GetWidthPerKeta()));
	BeginEdit();
	ForEachBoxRowFromBottom(d.layout, box, [&](const BoxRow& row) {
		// 指定位置の指定長データ削除（DeleteData2）、変換、挿入（InsertData_CEditView）
		const CLogicPoint from = row.range.GetFrom();
		CNativeW cmemBuf(d.lines.GetLine(from.GetY2())->GetPtr() + from.x, row.range.GetTo().GetX2() - from.GetX2());
		if (!ConvertText(d.layout, d.typeConfig, static_cast<EFunctionCode>(code), static_cast<int>(row.column) / nLayoutXDefault, cmemBuf)) return;
		d.ReplaceWithUndo(row.range, cmemBuf.GetStringPtr(), static_cast<int>(cmemBuf.GetStringLength()));
	});
	EndEdit();
	// 挿入データの先頭位置（矩形の左上）へカーソルを移動
	return LayoutToLogicInLine(*this, LayoutPosition{ box.top, box.left });
}

namespace {

//! Command_SORT の SORTDATA
struct SortData {
	const CNativeW* pLine;
	const WCHAR* pKey;
	int nKeyLen;
};

//! 原版 CNativeW_comp：終端 NUL を含めて wmemcmp（WCHAR は符号なしの 16 ビット）
int CompareNativeW(const CNativeW& lhs, const CNativeW& rhs)
{
	const int n = std::min(lhs.GetStringLength(), rhs.GetStringLength()) + 1;
	for (int i = 0; i < n; ++i) {
		const auto a = static_cast<std::uint16_t>(i < lhs.GetStringLength() ? lhs.GetStringPtr()[i] : 0);
		const auto b = static_cast<std::uint16_t>(i < rhs.GetStringLength() ? rhs.GetStringPtr()[i] : 0);
		if (a != b) return a < b ? -1 : 1;
	}
	return 0;
}

//! 原版 CStringRef_comp：短い方の長さまで wmemcmp、同じなら長さの差
int CompareKey(const SortData& x, const SortData& y)
{
	const int n = std::min(x.nKeyLen, y.nKeyLen);
	for (int i = 0; i < n; ++i) {
		const auto a = static_cast<std::uint16_t>(x.pKey[i]);
		const auto b = static_cast<std::uint16_t>(y.pKey[i]);
		if (a != b) return a < b ? -1 : 1;
	}
	return x.nKeyLen - y.nKeyLen;
}

//! CViewCalc::LineColumnToIndex( const CDocLine*, CLayoutInt )：論理行の先頭からの桁 nColumn の位置
CLogicInt DocLineColumnToIndex(const CLayoutMgr& mgr, const CDocLine* pcDocLine, CLayoutInt nColumn)
{
	CMemoryIterator it(pcDocLine, mgr.GetTabSpace(), mgr.m_tsvInfo, mgr.GetWidthPerKeta(), mgr.GetCharSpacing());
	while (!it.end()) {
		it.scanNext();
		if (it.getColumn() + it.getColumnDelta() > nColumn) {
			break;
		}
		it.addDelta();
	}
	return it.getIndex();
}

} // namespace

namespace {

//! Command_SORT・Command_MERGE の通常選択の対象行：終端が行頭でなく、その行に改行があればその行も入れる
std::pair<std::int32_t, std::int32_t> SelectedLogicLines(const CDocLineMgr& lines, const Range& selection)
{
	std::int32_t toLine = selection.to.line;
	if (selection.to.column > 0) {
		const CDocLine* pcDocLine = lines.GetLine(CLogicInt(toLine));
		if (pcDocLine && pcDocLine->GetEol().IsValid()) {
			toLine++;
		}
	}
	return { selection.from.line, toLine };
}

} // namespace

std::optional<Document::LineBlock> Document::SortLines(const Range& selection, bool ascending)
{
	auto& d = *m_impl;
	const auto [fromLine, toLine] = SelectedLogicLines(d.lines, selection);
	if (fromLine == toLine) return std::nullopt;	// 行選択されてない（IsLineOne）
	return SortLogicLines(fromLine, toLine, ascending, std::nullopt);
}

std::optional<Document::LineBlock> Document::SortBoxLines(const BoxRange& boxIn, bool ascending)
{
	auto& d = *m_impl;
	BoxRange box = boxIn;
	if (box.left == box.right) {
		box.right = static_cast<std::int32_t>(d.layout.GetMaxLineLayout());	// 折り返し幅
	}
	const std::int32_t fromLine = LayoutToLogic(LayoutPosition{ box.top, box.left }).line;
	const std::int32_t toLine = LayoutToLogic(LayoutPosition{ box.bottom, box.right }).line + 1;
	if (fromLine == toLine) return std::nullopt;
	return SortLogicLines(fromLine, toLine, ascending, std::pair{ box.left, box.right });
}

std::optional<Document::LineBlock> Document::SortLogicLines(std::int32_t fromLine, std::int32_t toLine, bool ascending,
															std::optional<std::pair<std::int32_t, std::int32_t>> columns)
{
	// Command_SORT：論理行を改行を含めて（矩形選択のときはその範囲をキーに）安定ソートして置き換える
	auto& d = *m_impl;
	const bool bExtEol = ExtEolEnabled();
	toLine = std::min<std::int32_t>(toLine, d.lines.GetLineCount());	// 原版は [EOF] より下の矩形で落ちる
	if (toLine <= fromLine) return std::nullopt;
	std::vector<SortData> sta;
	sta.reserve(std::max(0, toLine - fromLine));
	for (std::int32_t i = fromLine; i < toLine; i++) {
		const CDocLine* pcDocLine = d.lines.GetLine(CLogicInt(i));
		if (!pcDocLine) continue;
		const CNativeW& cmemLine = pcDocLine->_GetDocLineDataWithEOL();
		const WCHAR* pLine = cmemLine.GetStringPtr();
		if (!pLine) continue;
		SortData st{ &cmemLine, LTEXT(""), 0 };
		if (columns) {
			const CLogicInt nLineLenWithoutEOL = pcDocLine->GetLengthWithoutEOL();
			const CLogicInt nColumnFrom = DocLineColumnToIndex(d.layout, pcDocLine, CLayoutInt(columns->first));
			const CLogicInt nColumnTo = DocLineColumnToIndex(d.layout, pcDocLine, CLayoutInt(columns->second));
			if (nColumnTo < nLineLenWithoutEOL) {			// BOX選択範囲の右端が行内に収まっている場合
				st.pKey = &pLine[nColumnFrom];
				st.nKeyLen = nColumnTo - nColumnFrom;
			} else if (nColumnFrom < nLineLenWithoutEOL) {	// BOX選択範囲の右端が行末より右にはみ出している場合
				st.pKey = &pLine[nColumnFrom];
				st.nKeyLen = nLineLenWithoutEOL - nColumnFrom;
			}
		}
		sta.push_back(st);
	}
	// 最後の行に改行がなければそのポインタ
	const CNativeW* pStrLast = nullptr;
	if (!sta.empty()) {
		const CNativeW* pLast = sta.back().pLine;
		const int nlen = pLast->GetStringLength();
		if (0 < nlen && !WCODE::IsLineDelimiter(pLast->GetStringPtr()[nlen - 1], bExtEol)) {
			pStrLast = pLast;
		}
	}
	if (columns) {
		std::stable_sort(sta.begin(), sta.end(), [ascending](const SortData& x, const SortData& y) {
			return ascending ? CompareKey(x, y) < 0 : CompareKey(x, y) > 0;
		});
	} else {
		std::stable_sort(sta.begin(), sta.end(), [ascending](const SortData& x, const SortData& y) {
			return ascending ? CompareNativeW(*x.pLine, *y.pLine) < 0 : CompareNativeW(*x.pLine, *y.pLine) > 0;
		});
	}
	COpeLineData repData;
	repData.resize(sta.size());
	const int opeSeq = d.opeBuf.GetNextSeq();
	for (size_t i = 0; i < sta.size(); i++) {
		repData[i].nSeq = opeSeq;
		repData[i].cmemLine.SetString(sta[i].pLine->GetStringPtr(), sta[i].pLine->GetStringLength());
		if (pStrLast == sta[i].pLine) {
			// 元最終行に改行がないのでつける
			repData[i].cmemLine.AppendString(d.newLineEol.GetValue2(), d.newLineEol.GetLen());
		}
	}
	if (pStrLast && !repData.empty()) {
		// 最終行の改行を削除
		CNativeW& last = repData.back().cmemLine;
		int nLen = last.GetStringLength();
		while (0 < nLen && WCODE::IsLineDelimiter(last[nLen - 1], bExtEol)) {
			nLen--;
		}
		if (nLen == 0) {
			// 空行が最後に来た：改行を取ると何もない行になるので、行として書き戻さない（文書は前の行の改行で終わる）。
			// 原版は書き戻して「中身のない行」が残り、次の操作で落ちる（第 8 次全面重测 A6）
			repData.pop_back();
		} else {
			last._SetStringLength(nLen);
		}
	}
	const CLogicPoint ptFrom(CLogicInt(0), CLogicInt(fromLine));
	const CLogicPoint ptTo = toLine < d.lines.GetLineCount() ? CLogicPoint(CLogicInt(0), CLogicInt(toLine)) : ToLogic(EndPosition());
	BeginEdit();
	d.ReplaceLinesWithUndo(CLogicRange(ptFrom, ptTo), repData, opeSeq);
	EndEdit();
	return LineBlock{ fromLine, toLine, 0 };
}

std::optional<Document::LineBlock> Document::MergeLines(const Range& selection)
{
	// Command_MERGE：連続する同じ論理行（改行を含めて比べる）を 1 行にまとめる
	auto& d = *m_impl;
	auto [fromLine, toLine] = SelectedLogicLines(d.lines, selection);
	if (fromLine == toLine) return std::nullopt;	// 行選択されてない
	toLine = std::min<std::int32_t>(toLine, d.lines.GetLineCount());
	const int nLinesBefore = d.lines.GetLineCount();
	std::vector<std::pair<const WCHAR*, int>> lineArr;
	const WCHAR* pLinew = nullptr;
	int nLineLenw = 0;
	bool bMerge = false;
	for (std::int32_t i = fromLine; i < toLine; i++) {
		CLogicInt nLineLen;
		const WCHAR* pLine = d.lines.GetLine(CLogicInt(i))->GetDocLineStrWithEOL(&nLineLen);
		if (!pLine) continue;
		if (!pLinew || nLineLen != nLineLenw || !std::equal(pLine, pLine + nLineLen, pLinew)) {
			lineArr.emplace_back(pLine, static_cast<int>(nLineLen));
		} else {
			bMerge = true;
		}
		pLinew = pLine;
		nLineLenw = nLineLen;
	}
	if (bMerge) {
		COpeLineData repData;
		repData.resize(lineArr.size());
		const int opeSeq = d.opeBuf.GetNextSeq();
		for (size_t idx = 0; idx < lineArr.size(); idx++) {
			repData[idx].nSeq = opeSeq;
			repData[idx].cmemLine.SetString(lineArr[idx].first, lineArr[idx].second);
		}
		const CLogicPoint ptFrom(CLogicInt(0), CLogicInt(fromLine));
		const CLogicPoint ptTo = toLine < d.lines.GetLineCount() ? CLogicPoint(CLogicInt(0), CLogicInt(toLine)) : ToLogic(EndPosition());
		BeginEdit();
		d.ReplaceLinesWithUndo(CLogicRange(ptFrom, ptTo), repData, opeSeq);
		EndEdit();
	}
	const std::int32_t removed = nLinesBefore - d.lines.GetLineCount();
	return LineBlock{ fromLine, toLine - removed, removed };
}

} // namespace sakura::core
