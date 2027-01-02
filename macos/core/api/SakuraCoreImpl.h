/*! @file
	@brief SakuraCore*.cpp の間で共通に使うもの（非公開。界面層からは使わない）

	第 110 步（代码整理第 4 轮）：SakuraCore.cpp を機能ごとのファイルに分けたときに、
	複数のファイルから使う型・関数の宣言をここに集めた。定義はもとの場所（各 .cpp）にある。
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#pragma once

#include "sakura_core/SakuraCore.h"
#include "PrintSource.h"

#include "Funccode_enum.h"
#include "_main/global.h"
#include "agent/CSearchAgent.h"
#include "basis/CEol.h"
#include "charset/CCodeFactory.h"
#include "charset/CCodeMediator.h"
#include "charset/CCodePage.h"
#include "charset/CUnicode.h"
#include "charset/CUtf8.h"
#include "mem/CNativeA.h"
#include "cmd/COpe.h"
#include "cmd/COpeBlk.h"
#include "cmd/COpeBuf.h"
#include "doc/logic/CDocLine.h"
#include "doc/logic/CDocLineMgr.h"
#include "doc/layout/CLayout.h"
#include "doc/layout/CLayoutMgr.h"
#include "docplus/CModifyManager.h"
#include "docplus/CBookmarkManager.h"
#include "docplus/CDiffManager.h"
#include "view/colors/EColorIndexType.h"
#include "view/colors/CColorStrategy.h"
#include "env/CRegexKeyword.h"
#include "../src/color_support.h"
#include "OutlineView.h"
#include "doc/CDocOutline.h"
#include "docplus/CFuncListManager.h"
#include "outline/CFuncInfo.h"
#include "outline/CFuncInfoArr.h"
#include "mem/CMemoryIterator.h"
#include "convert/CConvert.h"
#include "convert/CDecode_Base64Decode.h"
#include "convert/CDecode_UuDecode.h"
#include "config/app_constants.h"
#include "env/CDocTypeManager.h"
#include "doc/CDocTypeSetting.h"
#include "typeprop/CImpExpManager.h"
#include "func/CFuncLookup.h"
#include "func/Funccode.h"
#include "func/CKeyBind.h"
#include "uiparts/CMenuDrawer.h"
#include "mem/CNativeW.h"
#include "util/string_ex2.h"
#include "types/CType.h"
#include "CSelectLang.h"
#include "env/CShareData.h"
#include "env/CShareData_IO.h"
#include "env/CDataProfile.h"
#include "env/CSearchKeywordManager.h"
#include "parse/CWordParse.h"
#include "parse/DetectIndentationStyle.h"
#include "env/CDicMgr.h"
#include "doc/CDocReader.h"
#include "charset/charcode.h"
#include "recent/CRecentSearch.h"
#include "recent/CRecentReplace.h"
#include "env/DLLSHAREDATA.h"
#include "extmodule/CBregexp.h"
#include "extmodule/CMigemo.h"
#include "io/CBinaryStream.h"
#include "io/CFileLoad.h"
#include "io/CTextStream.h"
#include "io/CIoBridge.h"
#include "recent/CMRUFile.h"
#include "recent/CMRUFolder.h"
#include "env/CFileNameManager.h"
#include "macro/CCookieManager.h"
#include "charset/charset.h"
#include "util/file.h"
#include "util/zoom.h"
#include "util/zoom.h"
#include "sakura_platform_hooks.h"

#include <algorithm>
#include <cstdio>
#include <cstring>
#include <array>
#include <atomic>
#include <cassert>
#include <condition_variable>
#include <limits>
#include <mutex>
#include <type_traits>
#include <utility>

namespace sakura::core {

// ----- SakuraCore.cpp -----

//! 导入了设置、还没有重新启动（第 35 步）
extern bool g_settingsImportPending;
//! 排版用的字体（原版 CEditWnd::GetLogfont）
extern LOGFONT g_layoutFont;
/*!
	文書ごとの排版のフォント（第 8 次全面测试 C9：タイプ別フォント）。原版は窓口ごとに別のプロセスなので、文字幅のキャッシュも別。
	Mac 版は一つのプロセスなので、フォントごとに測った幅を覚えておき、文書の操作の前に切り替える（ActivateLayoutFont）
*/
struct OwnLayoutFont {
	LOGFONT lf{};
	CCharWidthCache cache;
	SCharWidthCache widths{};
	explicit OwnLayoutFont(const LOGFONT& font);
	~OwnLayoutFont();
	OwnLayoutFont(const OwnLayoutFont&) = delete;
	OwnLayoutFont& operator=(const OwnLayoutFont&) = delete;
};
//! 文字の幅を font（nullptr なら共通のフォント）で測るようにする
void ActivateLayoutFont(OwnLayoutFont* font);
/*!
	進捗を出しながら排版している間は、フォントを替えない（排版のスレッドが使っている。進捗の窓口を描く間に
	ほかの文書が呼ばれることがある）
*/
struct LayoutFontPin {
	LayoutFontPin();
	~LayoutFontPin();
	LayoutFontPin(const LayoutFontPin&) = delete;
	LayoutFontPin& operator=(const LayoutFontPin&) = delete;
};
//! インクリメンタルサーチの MIGEMO（第 44 步）
extern std::unique_ptr<CMigemo> g_migemo;


bool ExtEolEnabled();
CLogicPoint ToLogic(const Position& p);
Position FromLogic(const CLogicPoint& p);
void StringToOpeLineData(const WCHAR* pLineData, int nLineDataLen, COpeLineData& lineData, int opeSeq);
Result FromConvertResult(EConvertResult r);
/*!
	書き終わり：バッファーに残っている分を書き出してから閉じる（1.0.2，卡死测试）。
	原版の CStream::Close は fclose の結果を見ないので、ディスクがいっぱいで最後の数 KB（小さいファイルなら全部）が書けなくても、保存できたことになっていた
	@throw CError_FileWrite 書けなかった
*/
void FinishWriting(CBinaryOutputStream& out);
size_t GetLengthByMode(const std::string& data, int nMode, int nEndMode);
SSearchOption ToSearchOption(const SearchOptions& o);
CLayoutInt LineIndexToColumn(const CLayoutMgr& mgr, const CLayout* pcLayout, CLogicInt nIndex);

//! 准备查找条件（CSearchStringPattern::SetPattern，正则表达式在这里编译）
struct PreparedPattern {
	SSearchOption option;
	CBregexp regexp;
	CSearchStringPattern pattern;
	bool ok = false;
	Text error;

	PreparedPattern(const Text& key, const SearchOptions& o)
		: option(ToSearchOption(o))
	{
		if (key.empty()) {
			error = u"empty pattern";
			return;
		}
		ok = pattern.SetPattern(nullptr, key.c_str(), key.size(), option, &regexp);
		if (!ok) {
			const WCHAR* msg = option.bRegularExp ? regexp.GetLastMessage() : nullptr;
			error = (msg && *msg) ? Text(msg) : Text(u"invalid pattern");
		}
	}
};

// ----- SakuraCoreSettings.cpp -----

/*!
	第 67 步：隠す機能（IsHiddenFunction）を除く。除いたために並んだ区切線・メニューの最初や最後に来た区切線も除く
	（もともと並んでいる区切線はそのまま）。level・isSeparator・isHidden は項目から値を取る
*/
template <class T, class Level, class IsSeparator, class IsHidden>
std::vector<T> RemoveHiddenFunctions(const std::vector<T>& items, Level level, IsSeparator isSeparator, IsHidden isHidden)
{
	const int n = static_cast<int>(items.size());
	std::vector<bool> hidden(n), removed(n);
	for (int i = 0; i < n; ++i) removed[i] = hidden[i] = isHidden(items[i]);
	for (int i = 0; i < n; ++i) {
		if (removed[i] || !isSeparator(items[i])) continue;
		const int lv = level(items[i]);
		// 同じメニューの前・後の残る項目と、その間に隠した項目があるか
		bool gapBefore = false, gapAfter = false;
		int prev = -1, next = -1;
		for (int j = i - 1; j >= 0; --j) {
			if (level(items[j]) < lv) break;
			if (level(items[j]) > lv) continue;
			if (removed[j]) { gapBefore = gapBefore || hidden[j]; continue; }
			prev = j;
			break;
		}
		for (int j = i + 1; j < n; ++j) {
			if (level(items[j]) < lv) break;
			if (level(items[j]) > lv) continue;
			if (removed[j]) { gapAfter = gapAfter || hidden[j]; continue; }
			next = j;
			break;
		}
		if ((gapBefore && (prev < 0 || isSeparator(items[prev]))) || (gapAfter && (next < 0 || isSeparator(items[next])))) {
			removed[i] = true;
		}
	}
	std::vector<T> result;
	for (int i = 0; i < n; ++i) {
		if (!removed[i]) result.push_back(items[i]);
	}
	return result;
}

// ----- SakuraCoreEdit.cpp -----

CLogicInt LineColumnToIndex(const CLayoutMgr& mgr, const CLayout* pcLayout, CLayoutInt nColumn);
CLogicInt LineColumnToIndex2(const CLayoutMgr& mgr, const CLayout* pcLayout, CLayoutInt nColumn, CLayoutInt* pnLineAllColLen);

// ----- 文档の中身（SakuraCore.cpp の「文档」） -----

struct SearchMarkCache;	// 第 32 步：查找文字标记用的条件（定义在后面）

//! 排版中调用排版的线程定期调用的函数（layout_support.cpp 的 BlockingHook。性能第 5 步）
//! @return 前一个钩子（调用方在自己的排版结束后用它再调用一次放回去）
std::function<bool()> SetBlockingHookMac(std::function<bool()> hook);

//! 两次进度回调至少隔多久（测试时可以改：Document::SetProgressIntervalForTest）
extern std::chrono::milliseconds g_progressInterval;

//! 每隔一段时间才真正调用进度回调
class ProgressTicker {
public:
	ProgressTicker(const ProgressCallback& callback, ProgressPhase phase)
		: m_callback(callback), m_phase(phase), m_last(std::chrono::steady_clock::now()) {}
	//! 每行问一次的循环用（64 次里只看 1 次时间）。@return false：取消了
	template <class PERCENT> bool Tick(PERCENT&& percent)
	{
		return (++m_count & 0x3F) != 0 || TickNow(percent);
	}
	//! 一次做很多行的循环用（每次都看时间）。@return false：取消了
	template <class PERCENT> bool TickNow(PERCENT&& percent)
	{
		if (!m_callback) return true;
		const auto now = std::chrono::steady_clock::now();
		if (now - m_last < g_progressInterval) return true;
		m_last = now;
		return m_callback(m_phase, percent());
	}
private:
	const ProgressCallback& m_callback;
	ProgressPhase m_phase;
	std::chrono::steady_clock::time_point m_last;
	unsigned m_count = 0;
};

struct Document::Impl {
	CDocLineMgr lines;
	CLayoutMgr layout;			//!< 排版（第 27 步）。行数据之后析构
	STypeConfig typeConfig{};	//!< 类型别设置的复制（原版 CDocType::m_typeConfig）。layout 指着它
	int wrapMethodCur = WRAP_SETTING_WIDTH;	//!< 现在的折り返し方法（原版 CEditDoc::m_nTextWrapMethodCur）
	CKetaXInt wrapColumnsCur{ 80 };			//!< 现在的折り返し桁数
	CKetaXInt tabSpaceCur{ 4 };				//!< 第 66 步：现在的 TAB 幅（原版 m_cLayoutMgr.GetTabSpaceKetas。マクロ ChangeTabWidth で一時的に変わる）
	bool tabSpaceCurTemp = false;			//!< 第 66 步：TAB 幅の一時設定中（原版 CEditDoc::m_bTabSpaceCurTemp）
	std::shared_ptr<OwnLayoutFont> ownFont;	//!< この文書のフォント（タイプ別フォント）。nullptr なら共通のフォント（第 8 次全面测试 C9）
	COpeBuf opeBuf;
	COpeBlk* pOpeBlk = nullptr;	//!< BeginEdit 中的操作块（原版 CViewCommander 的 m_pcOpeBlk）
	int editDepth = 0;
	std::optional<CLogicPoint> undoCaret;	//!< 第 70 步：画面側の今のカーソル（SetUndoCaret）
	bool modified = false;
	std::uint64_t changeCount = 0;	//!< 文字、排版变了的次数（第 36 步：界面层的缓存是否还有效）
	CEol newLineEol{ EEolType::cr_and_lf };
	FileInfo info;
	//! 打开（保存）时的编码和 BOM（原版 SFileInfo 的 eCharCodeLoad、bBomExistLoad，第 34 步）
	Encoding loadedEncoding = encoding::UTF8;
	bool loadedBom = false;
	bool movedSinceSave = false;	//!< 保存していない間にファイルが改名・移動された（次の保存でタイプを決め直す。第 8 次全面测试 C29）
	//! 挿入モード（原版 CDocEditor::m_bInsMode：按共通設定「挿入モード」开始，第 34 步）
	bool insertMode = GetDllShareData().m_Common.m_sGeneral.m_bIsINSMode;
	Text lastSearchError;
	bool lastSearchTimedOut = false;
	std::optional<RestoredView> restoredView;	//!< 打开时从历史恢复的位置（第 31 步）
	std::shared_ptr<SearchMarkCache> searchMarkCache;	//!< 查找文字标记用的条件（第 32 步）
	/*!
		GetCaretStatus 的「桁」（行番号按逻辑行显示时）：光标所在的排版行之前、同一逻辑行的各排版行的桁数。
		性能第 5 步：200 万字的一行（约 200 个排版行）每次打字都从行首重新量要 20〜40 ms。
		记下上次的行的文字和各排版行的桁数；文字的开头部分没变、排版行的分法相同的排版行直接用记下的值。
	*/
	struct CaretColumnCache {
		struct RowWidth { int offset; int length; int indent; int columns; };
		int line = -1;						//!< 逻辑行
		unsigned long long epoch = 0;		//!< CLayoutMgr::GetLayoutEpoch
		int layoutXDefault = 0;
		std::u16string text;				//!< 那时逻辑行的文字
		std::vector<RowWidth> rows;			//!< 从逻辑行的第一个排版行起
	};
	mutable CaretColumnCache caretColumnCache;
	mutable int caretColumnCacheHits = 0;	//!< 自检：用了记下的值的排版行数
	bool caretColumnCacheEnabled = true;	//!< 测试用：false 时每次都重新量（和原版一样）
	static constexpr size_t CARET_COLUMN_CACHE_MIN_ROWS = 4;	//!< 前面的排版行不到这么多时不用记
	static constexpr size_t CARET_COLUMN_CACHE_MARGIN = 16;
	int CaretColumnsBefore(const CLayout* pcLayout, int nLayoutXDefault) const;
	std::unique_ptr<CRegexKeyword> regexKeyword;	//!< 正規表現キーワード（第 33 步，原版 CEditView::m_cRegexKeyword）
	bool typeLocked = false;	//!< タイプ別設定一覧の一時適用（原版 CDocType::m_nSettingTypeLocked。第 40 步）
	bool diffUse = false;		//!< DIFF差分表示実施中（原版 CDiffManager::m_bIsDiffUse。第 44 步）
	CCookieManager cookie;		//!< マクロの Cookie（原版 CEditDoc::m_cCookie。第 45 步）

	~Impl()
	{
		// 色分け对象是这个文档时清除（不留下指向已经释放的设置的指针）
		if (GetColorTypeConfigMac() == &typeConfig) SetColorTargetMac(nullptr, nullptr);
	}

	/*!
		让色分け（CColorStrategyPool）以这个文档为对象（第 33 步）。排版和取颜色之前调用。
		原版一个进程一个文档，CDocType::SetDocumentType 时 CColorStrategyPool::OnChangeSetting；
		Mac 版一个进程多个文档，切换文档时也重新读设置。
		@param force 类型别设置的内容改了时 true
	*/
	void ActivateColors(bool force = false)
	{
		// 正規表現キーワードの設定（CEditView::OnPaint2：変更があればタイプ設定を行う）
		if (typeConfig.m_bUseRegexKeyword || (regexKeyword && regexKeyword->m_bUseRegexKeyword)) {
			if (!regexKeyword) {
				regexKeyword = std::make_unique<CRegexKeyword>(GetDllShareData().m_Common.m_sSearch.m_szRegexpLib);
			}
			regexKeyword->RegexKeySetTypes(&typeConfig);
		}
		SetColorTargetMac(&typeConfig, regexKeyword.get(), force);
	}
	//! 1.0.2（卡死测试）：色を付けるための正規表現（正規表現キーワード・検索文字列）に使ってよい時間を計り直す
	void RestartColorTime(const sakura_regex_budget& time);

	//! 按文件名决定类型别设置（CDocTypeManager::GetDocumentTypeOfPath）。typeId 是历史里记着的类型（没有时 -1）
	static CTypeConfig FindType(const Text& path, int typeId)
	{
		CTypeConfig type = (0 <= typeId) ? CDocTypeManager().GetDocumentTypeOfId(typeId) : CTypeConfig(-1);
		if (!type.IsValidType()) {
			type = path.empty() ? CTypeConfig(0) : CDocTypeManager().GetDocumentTypeOfPath(path.c_str());
		}
		return type;
	}

	//! typeId 是历史里上次的类型（原版 EditInfo::m_nTypeId）。-1 或找不到时按文件名决定
	void ResetForType(const Text& path, int typeId = -1)
	{
		const CTypeConfig type = FindType(path, typeId);
		info.typeIndex = type.GetIndex();
		if (!CDocTypeManager().GetTypeConfig(type, typeConfig)) {
			(void)CDocTypeManager().GetTypeConfig(CTypeConfig(0), typeConfig);
		}
		const STypeConfigMini* mini = nullptr;
		if (CDocTypeManager().GetTypeConfigMini(type, &mini)) {
			info.typeName = Text(mini->m_szTypeName.c_str());
		}
	}

	const STypeConfigMini* TypeMini() const
	{
		const STypeConfigMini* mini = nullptr;
		if (!CDocTypeManager().GetTypeConfigMini(CTypeConfig(info.typeIndex), &mini)) return nullptr;
		return mini;
	}

	/*!
		第 72 步（差異表 8）：ファイル読み込み時にインデントスタイルを検出する（原版 CDocEditor::OnAfterLoad）。
		空白でインデントしたファイルは「スペースの挿入」を有効にして TAB 幅をインデント幅に一時設定、
		TAB でインデントしたファイルは「スペースの挿入」を無効にする（.editorconfig があればそれに従う）。
		ResetWrap の後、DoLayout の前に呼ぶ
	*/
	void DetectIndentOnLoad()
	{
		if (!typeConfig.m_bDetectIndentationStyleOnFileLoad || info.path.empty()) return;
		IndentationStyle indentStyle{};
		DetectIndentationStyle(CFilePath(info.path.c_str()), lines, 256, indentStyle);
		auto setTemporaryTabSpaceKetas = [&]() {
			tabSpaceCurTemp = true;
			tabSpaceCur = CKetaXInt(indentStyle.tabSpace);
		};
		if (indentStyle.character == IndentationStyle::Character::Spaces) {
			if (indentStyle.tabSpace > 0) {
				typeConfig.m_bInsSpace = true;
				setTemporaryTabSpaceKetas();
			}
		} else if (indentStyle.character == IndentationStyle::Character::Tabs) {
			typeConfig.m_bInsSpace = false;
			// 1.0.2（卡死测试）：「tab_width = 0」も、空白のときと同じく使わない（TAB 幅 0 で、終わらない処理や異常終了になった）
			if (indentStyle.tabSpace > 0) {
				setTemporaryTabSpaceKetas();
			}
		}
	}

	//! 与 CDocEditor::OnAfterLoad 相同：输入换行符用类型别设置的默认值，第一行有换行符时用它
	void ResetNewLineEol()
	{
		const STypeConfigMini* mini = TypeMini();
		if (mini && info.encoding == mini->m_encoding.m_eDefaultCodetype) {
			newLineEol.SetType(mini->m_encoding.m_eDefaultEoltype);
		} else {
			newLineEol.SetType(EEolType::cr_and_lf);
		}
		if (const CDocLine* pFirst = lines.GetLine(CLogicInt(0)); pFirst && pFirst->GetEol().IsValid()) {
			newLineEol.SetType(pFirst->GetEol().GetType());
		}
	}

	//! 指向换行符中间或之后的位置（正则表达式匹配的末尾等）改成下一行的开头
	Position NormalizePosition(const CLogicPoint& pt) const
	{
		const CDocLine* pLine = lines.GetLine(pt.GetY2());
		if (pLine && pt.GetX2() > pLine->GetLengthWithoutEOL()) {
			return Position{ pt.GetY2() + 1, 0 };
		}
		return FromLogic(pt);
	}

	bool IsValidPosition(const Position& p) const
	{
		const int nLines = lines.GetLineCount();
		if (p.line < 0 || p.column < 0) return false;
		if (p.line == nLines) {
			// 文档末尾（EOF）：空文档的开头，或者最后一行以换行结束时的下一行开头
			if (p.column != 0) return false;
			if (nLines == 0) return true;
			const CDocLine* pLast = lines.GetLine(CLogicInt(nLines - 1));
			return pLast && pLast->GetEol().IsValid();
		}
		if (p.line > nLines) return false;
		const CDocLine* pLine = lines.GetLine(CLogicInt(p.line));
		return pLine && p.column <= pLine->GetLengthWithoutEOL();
	}

	/*!
		与 ReplaceData_CEditView3 的 bFastMode 相同的替换。
		@param pInsData   [in] 要插入的数据（内容会被移走）。可以是 nullptr
		@param pDeleted   [out] 被删除的数据。可以是 nullptr
		@param pnInsSeq   [out] 插入的行原来的序号
		@param pNew       [out] 入れた文字のすぐ後ろ（取り消しで消す範囲の終わり）
		@return 入れた文字の後ろの、カーソルを置ける位置。後ろに異体字セレクタがあると、その後ろになる（pNew とは違う）
	*/
	CLogicPoint ReplaceRaw(const CLogicRange& range, COpeLineData* pInsData, COpeLineData* pDeleted, int nDelSeq, int* pnInsSeq,
						   CLogicPoint* pNew = nullptr)
	{
		WaitForBackgroundWrite();
		// 1.0.2：一度に文書の大部分を入れ替える・足す編集（全文の変換・ソート・大きな貼り付け・Grep の結果等とその取り消し）も、
		// 行のデータだけ書き換えて全体のレイアウトを 1 回作り直す（1 つのスレッドで 1 行ずつ直すより速い）
		if (!bulkTrack && WantsBulkForOneReplace(range, pInsData)) {
			const BulkScope scope(*this, true);
			return ReplaceRaw(range, pInsData, pDeleted, nDelSeq, pnInsSeq, pNew);
		}
		// 性能第 9 步：すべて置換の途中は行のデータだけ書き換える（レイアウトは最後に 1 回作り直す）
		if (bulkTrack && !bulkGaveUp) {
			// 元の処理は削除範囲と置換後の位置をレイアウト位置にしてから論理位置に戻す（位置が少し動くことがある）。
			// 戻した位置がレイアウトを見なくても分かるときだけ、レイアウトを通さずに置き換える。
			// 分からない位置（改行の途中・文字の途中等）が 1 つでもあったら、このすべて置換は最後まで元の処理で進める
			CLogicPoint ptFrom, ptTo;
			if (!LayoutRoundTrip(range.GetFrom(), &ptFrom) || !LayoutRoundTrip(range.GetTo(), &ptTo)) {
				bulkGaveUp = true;
				EndBulkNoLayout(nullptr);
			} else if (bulkNoLayout) {
				if (!bulkLayoutStale) {
					// レイアウト行は行のデータを指している。古いまま残さず、空にしておく
					layout._Empty();
					layout.Init();
					bulkLayoutStale = true;
				}
				DocLineReplaceArg arg;
				arg.sDelRange.SetFrom(ptFrom);
				arg.sDelRange.SetTo(ptTo);
				arg.pcmemDeleted = pDeleted;
				arg.pInsData = pInsData;
				arg.nDelSeq = nDelSeq;
				CSearchAgent(&lines).ReplaceData(&arg, GetDllShareData().m_Common.m_sEdit.m_bEnableExtEol);
				++changeCount;
				++bulkReplaceCount;
				if (pnInsSeq) *pnInsSeq = arg.nInsSeq;
				if (pNew) *pNew = arg.ptNewPos;
				CLogicPoint ptNew;
				if (LayoutRoundTrip(arg.ptNewPos, &ptNew)) return ptNew;
				// 置換後の位置が分からない：ここでレイアウトを作り直して、元の処理と同じ位置にする。以後は元の処理
				bulkGaveUp = true;
				EndBulkNoLayout(nullptr);
				CLayoutPoint ptLayoutNew;
				layout.LogicToLayout(arg.ptNewPos, &ptLayoutNew);
				layout.LayoutToLogic(ptLayoutNew, &ptNew);
				return ptNew;
			}
		}
		// 经过排版来替换（CLayoutMgr::ReplaceData_CLayoutMgr 里调用 CSearchAgent::ReplaceData），排版随着更新
		ActivateColors();	// 排版时记下每行开头的色分け状态（第 33 步）
		LayoutReplaceArg arg;
		layout.LogicToLayout(range, &arg.sDelRange);
		arg.pLogicRange = &range;
		arg.pcmemDeleted = pDeleted;
		arg.pInsData = pInsData;
		arg.nDelSeq = nDelSeq;
		layout.ReplaceData_CLayoutMgr(&arg);
		++changeCount;
		if (pnInsSeq) *pnInsSeq = arg.nInsSeq;
		if (pNew) *pNew = arg.ptLogicNew;
		CLogicPoint ptNew;
		layout.LayoutToLogic(arg.ptLayoutNew, &ptNew);
		return ptNew;
	}

	//! 文字の途中（正字と異体字セレクタの間）なら文字の後ろ（取り消し・やり直しの後のカーソル）
	Position CaretPosition(CLogicPoint pt) const
	{
		if (const CDocLine* pLine = lines.GetLine(pt.GetY2())) {
			const sakura::wstring_view text(pLine->GetPtr(), pLine->GetLengthWithEOL());
			while (0 < pt.x && size_t(pt.x) < text.size() && IsVariationSelector(text.substr(size_t(pt.x)))) pt.x += CLogicInt(2);
		}
		return FromLogic(pt);
	}

	// -----------------------------------------------------------------------
	// 性能第 10 步：保存の書き出しを別のスレッドでする（SaveOptions::background）。
	// 別のスレッドは行のデータを読むだけ。その間に行のデータを変える処理（ReplaceRaw・ClearDocument・破棄）は
	// 書き出しが終わるまで待つ（界面層は書き出しの間この文書を編集させないので、ふつうは起きない。念のための守り）

	std::mutex backgroundWriteMutex;
	std::condition_variable backgroundWriteDone;
	bool backgroundWriting = false;				//!< 別のスレッドが書き出している（backgroundWriteMutex で守る）
	bool backgroundSaveActive = false;			//!< SaveAs が書き出しを別のスレッドに渡して待っている（文書を使うスレッドだけが読み書きする）
	bool changedDuringBackgroundWrite = false;	//!< その間に変更した：保存の後も「変更あり」のまま
	std::uint64_t clearCount = 0;				//!< ClearDocument の回数（その間に文書が空に・別のファイルになったら、保存は数えない）

	//! @param bChanging 行のデータを変えるために待つ（SaveAs 自身が終わりを待つときは false）
	void WaitForBackgroundWrite(bool bChanging = true)
	{
		if (bChanging && backgroundSaveActive) changedDuringBackgroundWrite = true;
		std::unique_lock<std::mutex> lock(backgroundWriteMutex);
		if (!backgroundWriting) return;
		backgroundWriteDone.wait(lock, [this] { return !backgroundWriting; });
	}

	// -----------------------------------------------------------------------
	// 性能第 9 步：すべて置換を速くする（原版 Command_REPLACE_ALL の bFastMode：
	// 置換のたびにレイアウトを直さず、行のデータだけ書き換えて、最後に全体のレイアウトを 1 回作り直す）

	bool bulkTrack = false;			//!< すべて置換の途中（ReplaceRaw が位置を調べる）
	bool bulkGaveUp = false;		//!< レイアウトを見ないと分からない位置があった：最後まで元の処理
	bool bulkNoLayout = false;		//!< ReplaceRaw がレイアウトを通さない
	bool bulkLayoutStale = false;	//!< レイアウトを空にしてある（EndBulkNoLayout で作り直す）
	int bulkReplaceCount = 0;		//!< レイアウトを通さずに置き換えた回数（テスト用）

	void BeginBulkNoLayout() { if (bulkTrack && !bulkGaveUp) bulkNoLayout = true; }

	//! 1.0.2：この間の ReplaceRaw はレイアウトを通さない（use が false なら何もしない）。終わりに全体のレイアウトを 1 回作り直す
	struct BulkScope {
		Impl& d;
		bool use = false;
		BulkScope(Impl& impl, bool bUse) : d(impl)
		{
			d.bulkReplaceCount = 0;
			if (bUse) Begin();
		}
		//! ここから始める
		void Begin()
		{
			use = true;
			d.bulkGaveUp = false;
			d.bulkTrack = true;
			d.BeginBulkNoLayout();
		}
		~BulkScope()
		{
			if (!use) return;
			d.EndBulkNoLayout(nullptr);
			d.bulkTrack = false;
		}
		BulkScope(const BulkScope&) = delete;
		BulkScope& operator=(const BulkScope&) = delete;
	};
	//! 置換 1 つと釣り合う全体のレイアウトの行数（SakuraCoreSearch.cpp の kLinesPerReplace…）
	int LinesPerReplace();
	//! 1.0.2：nReplaces 個の置換を続けて取り消す・やり直すとき、レイアウトを最後に 1 回作り直すほうがよいか
	bool WantsBulkForUndo(int nReplaces);
	//! 1.0.2（卡死测试）：続けて置換する間の、レイアウトの仕事の量（単位：短い行の置換 1 つ）
	struct LayoutWork {
		long long nSpent = 0;		//!< 1 つずつレイアウトも直した分
		long long nWhole = 0;		//!< 全体のレイアウト 1 回分
		int nLinesPerReplace = 0;	//!< LinesPerReplace()（0：まだ調べていない）
		bool bCounted = false;		//!< nWhole に文字数も入れた
	};
	//! 1.0.2（卡死测试）：これまでに 1 つずつ直した分が、全体のレイアウト 1 回分になったか（ここから先は、最後に 1 回作り直すほうがよい）。range：次に置換する所
	bool OutweighsWholeLayout(LayoutWork& work, const CLogicRange& range);
	//! 1.0.2：nLines 行を 1 か所ずつ直すとき（行頭のインデントを足す・消す、改行コードをそろえる）、レイアウトを最後に 1 回作り直すほうがよいか
	bool WantsBulkForLineEdits(int nLines);
	//! 1.0.2：この 1 回の置換で、レイアウトを全体で作り直すほうがよいか
	bool WantsBulkForOneReplace(const CLogicRange& range, const COpeLineData* pInsData);
	//! nFrom 行目から nTo 行目の前まで以外の行の文字数
	long long TextLengthOutside(int nFrom, int nTo) const;

	/*!
		レイアウトを通さない置換を終わる。レイアウトを空にしてあれば作り直す（原版：_DoLayout と CalculateTextWidth）。
		@param pProgress レイアウトの途中で呼ぶ（「置換中」の窓口の入力を処理する。中止はできない）
	*/
	void EndBulkNoLayout(const std::function<void()>* pProgress)
	{
		bulkNoLayout = false;
		if (!bulkLayoutStale) return;
		bulkLayoutStale = false;
		if (pProgress) {
			const std::function<bool(int)> progress = [pProgress](int) { (*pProgress)(); return true; };
			DoLayout(&progress);
		} else {
			DoLayout();
		}
	}

	/*!
		論理位置をレイアウト位置にして論理位置に戻した位置（LogicToLayout → LayoutToLogic）を、レイアウトを見ずに求める。
		元の処理（ReplaceRaw → ReplaceData_CLayoutMgr）は削除範囲と置換後の位置をこの往復に通す。たいていは同じ位置に
		戻るが、文字の途中（サロゲートペア・異体字セレクタの間）や幅 0 の文字の前では後ろへ動き、CRLF の後ろは CR と LF の
		間になる。
		@return false：レイアウトを見ないと分からない（元の処理で置き換える。結果を 1 文字も変えないため）
	*/
	bool LayoutRoundTrip(const CLogicPoint& pt, CLogicPoint* pOut) const
	{
		*pOut = pt;
		const int nLines = lines.GetLineCount();
		const int y = pt.GetY2();
		const int x = pt.GetX2();
		if (y < 0 || x < 0) return false;
		if (y >= nLines) {
			// 文書の末尾（最後の行が改行で終わっているときの次の行の頭、または空の文書）
			if (y != nLines || x != 0) return false;
			if (nLines == 0) return true;
			const CDocLine* pLast = lines.GetLine(CLogicInt(nLines - 1));
			return pLast && pLast->GetEol().IsValid();
		}
		const CDocLine* pLine = lines.GetLine(CLogicInt(y));
		if (!pLine) return false;
		const WCHAR* p = pLine->GetPtr();
		const int nLenAll = pLine->GetLengthWithEOL();
		const int nLenText = pLine->GetLengthWithoutEOL();
		if (x >= nLenAll) {
			// レイアウト行の終わり（改行の後ろ＝正規表現の行単位の置換の範囲の終わり、または改行のない最後の行の行末）。
			// 1.0.2（卡死测试）：前は異体字セレクタのある行をレイアウトに任せるため、ここで行を頭から調べていた（TAB の直後にあると
			// 行の幅の数え方が食い違った。LogicToLayout で直した）。改行をなくして 1 行につないでいく置換では、どんどん長くなる行を
			// 置換のたびに調べることになり、文字数の 2 乗の時間がかかった
			if (x != nLenAll) return false;
			if (nLenAll == nLenText) return true;	// 改行のない最後の行の行末（文書の末尾）
			// 改行の後ろ：改行が 1 文字ならそのまま、CRLF なら CR と LF の間。
			// 文字の間隔があるときは改行の幅の数え方で変わるので、レイアウトに任せる
			if (layout.GetCharSpacing() != 0) return false;
			if (nLenAll - nLenText == 2) pOut->x = CLogicInt(nLenAll - 1);
			return true;
		}
		if (x == nLenText) return true;	// 行末（改行の前）
		if (x > nLenText) return false;	// 改行の途中
		const WCHAR c = p[x];
		if (0x20 <= c && c < 0x7F) {
			return c != L',' || layout.m_tsvInfo.m_nTsvMode == TSV_MODE_NONE;	// 普通の半角文字（幅がある・文字の頭）
		}
		if (c == WCODE::TAB) return layout.m_tsvInfo.m_nTsvMode == TSV_MODE_NONE;
		if (IsUTF16Low(c) && 0 < x && IsUTF16High(p[x - 1])) return false;	// サロゲートペアの間
		if (0 < x && IsVariationSelector(sakura::wstring_view(p + x, nLenAll - x))) return false;	// 正字と異体字セレクタの間
		return CLayoutXInt(0) < layout.GetLayoutXOfChar(p, nLenAll, x);	// 幅 0 の文字の前は後ろへ動く
	}

	/*!
		1.0.2（卡死测试）：普通の検索（正規表現でない）の一致が CRLF の片方（マクロ等で \n や \r を探したとき）なら、改行全体にする。
		片方だけ置き換えると行の途中に CR や LF が残り、行の区切りと合わなくなって、いつまでも終わらない置換・やり直しでの異常終了になった。
		正規表現の置換は前から改行全体を置き換えている（Command_REPLACE の「\rを置換するとその後ろの\nが消えてしまう問題の対応」）
	*/
	CLogicRange WholeEol(const CLogicRange& range) const
	{
		const auto snap = [this](const CLogicPoint& pt, bool bEnd) {
			const CDocLine* pLine = lines.GetLine(pt.GetY2());
			if (!pLine || pt.GetX2() <= pLine->GetLengthWithoutEOL()) return pt;	// 改行の前まで
			return CLogicPoint(bEnd ? pLine->GetLengthWithEOL() : pLine->GetLengthWithoutEOL(), pt.GetY2());
		};
		return CLogicRange(snap(range.GetFrom(), false), snap(range.GetTo(), true));
	}

	//! 文字の途中（正字と異体字セレクタの間・サロゲートペアの間）と幅 0 の文字の前なら、その後ろ。改行の中・後ろはそのまま（ReplaceRaw に任せる）
	CLogicPoint AfterCharacter(const CLogicPoint& pt)
	{
		const CDocLine* pLine = lines.GetLine(pt.GetY2());
		if (!pLine || pLine->GetLengthWithoutEOL() <= pt.GetX2()) return pt;	// 行末はいつも文字の後ろ（長い行の終わりでも行を調べない）
		CLogicPoint ptOut;
		if (LayoutRoundTrip(pt, &ptOut)) return pt;	// たいていはこちら：レイアウトを見なくても分かる
		if (bulkTrack && !bulkGaveUp) {	// すべて置換の途中：ここからは元の処理で進める（ReplaceRaw と同じ）
			bulkGaveUp = true;
			EndBulkNoLayout(nullptr);
		}
		CLayoutPoint ptLayout;
		layout.LogicToLayout(pt, &ptLayout);
		layout.LayoutToLogic(ptLayout, &ptOut);
		return ptOut;
	}

	/*!
		ふつうの編集で実際に置き換える範囲。元の処理は範囲をレイアウト位置にしてから論理位置に戻すので、端が文字の途中なら文字の後ろになる：
		「葛」だけに一致した置換でも、後ろの異体字セレクタを残さない。サロゲートペアを割らない。
		異体字セレクタ・幅 0 の文字から始まる範囲は、その文字も消す（検索で見つけた文字を消せるように。元の処理は消さずに残す）。
		取り消し・やり直しは、ここで決めた（記録した）範囲をそのまま使う
	*/
	CLogicRange WholeCharacters(const CLogicRange& range)
	{
		const CLogicPoint from = range.GetFrom();
		if (from == range.GetTo()) {
			const CLogicPoint at = AfterCharacter(from);
			return CLogicRange(at, at);
		}
		const CDocLine* pLine = lines.GetLine(from.GetY2());
		const bool bInPair = pLine && 0 < from.x && from.GetX2() < pLine->GetLengthWithoutEOL()
			&& IsUTF16High(pLine->GetPtr()[from.x - 1]) && IsUTF16Low(pLine->GetPtr()[from.x]);
		return CLogicRange(bInPair ? AfterCharacter(from) : from, AfterCharacter(range.GetTo()));
	}

	//! 折り返し方法回到类型别设置（CLoadAgent::OnAfterLoad：解除临时设置）
	void ResetWrap()
	{
		wrapMethodCur = typeConfig.m_nTextWrapMethod;
		wrapColumnsCur = typeConfig.m_nMaxLineKetas;
		tabSpaceCur = typeConfig.m_nTabSpace;
		tabSpaceCurTemp = false;
	}

	/*!
		按现在的设置重新排版（CEditDoc::OnChangeSetting、CLoadAgent::OnLoad 的 SetLayoutInfo）。
		「指定桁で折り返す」以外的折り返し桁数：「折り返さない」是 MAXLINEKETAS，
		「右端で折り返す」是界面层按窗口宽度给的桁数（SetWrap）。
	*/
	/*!
		@param pProgress 进度和取消（性能第 5 步）。nullptr 时一口气排完
		@return false：取消了（排版只做了一半，调用方要把文档清空或者再排一次）
	*/
	bool DoLayout(const std::function<bool(int)>* pProgress = nullptr)
	{
		const STypeConfig& ref = typeConfig;
		ActivateLayoutFont(ownFont.get());
		const LOGFONT* const pLogfont = ownFont ? &ownFont->lf : &g_layoutFont;
		CKetaXInt nMaxLineKetas = wrapColumnsCur;
		if (wrapMethodCur == WRAP_NO_TEXT_WRAP) {
			nMaxLineKetas = CKetaXInt(MAXLINEKETAS);
		}
		layout.m_nTextWrapMethodCurMac = wrapMethodCur;
		// CLoadAgent::OnLoad：读入文件后重新计算 TAB 位置（TSV 模式）
		if (ref.m_nTsvMode != TSV_MODE_NONE) {
			layout.m_tsvInfo.m_nTsvMode = ref.m_nTsvMode;
			layout.m_tsvInfo.CalcTabLength(&lines);
		}
		ActivateColors(true);	// 类型别设置可能改了，重新读色分け的设置（第 33 步）
		bool canceled = false;
		if (pProgress) {
			// 原版 CLayoutMgr::_DoLayoutSub：调用排版的线程每 33 ms 通知进度（NotifyProgress）并处理界面的事件（BlockingHook）
			struct Listener final : CProgressListener {
				int percent = 0;
				void OnProgress(int nPer) override { percent = nPer; }
			} listener;
			listener.Listen(&layout);
			// 回调里处理界面的事件时，别的文档可能做别的事（取颜色、另一个带进度的排版）：
			// - 钩子：保存前一个，结束后放回去（嵌套的排版结束后，外面的排版照常通知进度、可以取消）
			// - 色分け的对象（全局的）：回调回来以后再指回这个文档
			// 注意：行数多、用工作线程排版的期间，别的文档不能排版、取颜色（工作线程正在用全局的色分け）。
			// 这一点由界面保证（LongOperation.swift：排版的期间别的窗口的事件留到结束）
			struct HookScope {
				std::function<bool()> previous;
				explicit HookScope(std::function<bool()> hook) : previous(SetBlockingHookMac(std::move(hook))) {}
				~HookScope() { SetBlockingHookMac(std::move(previous)); }
			} hookScope([&] {
				if (!canceled && !(*pProgress)(listener.percent)) canceled = true;
				if (GetColorTypeConfigMac() != &typeConfig) ActivateColors();
				return !canceled;
			});
			const LayoutFontPin pin;
			layout.SetLayoutInfo(true, true, ref, tabSpaceCur, ref.m_nTsvMode, nMaxLineKetas, CLayoutXInt(-1), pLogfont);
		} else {
			layout.SetLayoutInfo(true, false, ref, tabSpaceCur, ref.m_nTsvMode, nMaxLineKetas, CLayoutXInt(-1), pLogfont);
		}
		++changeCount;
		if (canceled) return false;
		// 「折り返さない」时计算文字的最大宽度，其他时候清除
		if (wrapMethodCur == WRAP_NO_TEXT_WRAP) {
			layout.CalculateTextWidth(FALSE);
		} else {
			layout.ClearLayoutLineWidth();
		}
		return true;
	}

	//! 编辑（记入撤销缓冲）。序号与 ReplaceData_CEditView 相同
	CLogicPoint ReplaceWithUndo(const CLogicRange& range, const WCHAR* pData, int nDataLen)
	{
		const int opeSeq = opeBuf.GetNextSeq();
		COpeLineData insData;
		if (0 < nDataLen) {
			StringToOpeLineData(pData, nDataLen, insData, opeSeq);
		}
		return ReplaceLinesWithUndo(range, insData, opeSeq);
	}

	/*!
		按行的数据替换（原版 ReplaceData_CEditView3 的 COpeLineData：Command_SORT・Command_MERGE）。
		insData 的每一行是带换行符的一行，序号是 opeSeq（opeBuf.GetNextSeq()）。内容会被移走
	*/
	CLogicPoint ReplaceLinesWithUndo(const CLogicRange& rangeIn, COpeLineData& insData, int opeSeq)
	{
		const CLogicRange range = WholeCharacters(rangeIn);
		auto* pcReplaceOpe = new CReplaceOpe();
		pcReplaceOpe->m_ptCaretPos_PHY_Before = range.GetFrom();
		pcReplaceOpe->m_ptCaretPos_PHY_To = range.GetTo();
		COpeLineData deleted;
		int nInsSeq = 0;
		CLogicPoint ptAfter;
		const CLogicPoint ptNew = ReplaceRaw(range, insData.empty() ? nullptr : &insData, &deleted, opeSeq, &nInsSeq, &ptAfter);
		pcReplaceOpe->m_pcmemDataDel.swap(deleted);
		pcReplaceOpe->m_ptCaretPos_PHY_After = ptAfter;
		pcReplaceOpe->m_nOrgInsSeq = nInsSeq;

		const bool bOwnBlock = (pOpeBlk == nullptr);
		if (bOwnBlock) pOpeBlk = new COpeBlk();
		// 第 70 步：まとまりの最初の編集で、範囲の始めがカーソルと違えばカーソル位置を先に入れる（原版 ReplaceData_CEditView）
		if (undoCaret && pOpeBlk->GetNum() == 0 && rangeIn.GetFrom() != *undoCaret) {
			pOpeBlk->AppendOpe(new CMoveCaretOpe(*undoCaret));
		}
		pOpeBlk->AppendOpe(pcReplaceOpe);
		if (bOwnBlock) CommitBlock();
		modified = true;
		return ptNew;
	}

	//! 把操作块放进撤销缓冲（CEditView::SetUndoBuffer）
	void CommitBlock()
	{
		if (!pOpeBlk) return;
		if (0 < pOpeBlk->GetNum()) {
			opeBuf.AppendOpeBlk(pOpeBlk);	// 之后由 COpeBuf 负责释放
		} else {
			delete pOpeBlk;
		}
		pOpeBlk = nullptr;
	}

	//! 新文档的状态（类型「基本」，编码是它的默认值）。Create 和 CloseToUntitled 用
	void InitNew()
	{
		ResetForType(Text());
		if (const STypeConfigMini* mini = TypeMini()) {
			info.encoding = mini->m_encoding.m_eDefaultCodetype;
			info.bom = mini->m_encoding.m_bDefaultBom;
		}
		loadedEncoding = info.encoding;
		loadedBom = info.bom;
		ResetNewLineEol();
		ResetWrap();
		DoLayout();
	}

	void ClearDocument()
	{
		WaitForBackgroundWrite();
		++clearCount;
		if (pOpeBlk) {
			delete pOpeBlk;
			pOpeBlk = nullptr;
		}
		editDepth = 0;
		opeBuf.ClearAll();
		// 排版行指着行数据，先清空排版
		layout._Empty();
		layout.Init();
		lines.DeleteAllLine();
		modified = false;
		++changeCount;
		cookie.DeleteAll(LTEXT("document"));	// 原版 CEditDoc::InitDoc
	}
};

/*!
	第 70 步：この間の編集は、まとまりの最初にカーソル位置の操作（SetUndoCaret）を入れない。
	原版で編集の前にカーソルを編集の場所へ動かす（または InsertData_CEditView だけで CMoveCaretOpe を作らない）命令：
	すべて置換・インデント・矩形の変換。取り消すと最初の編集の位置に戻る
*/
template <class ImplT>	// Document::Impl（非公開の型なので推論させる）
struct SuppressUndoCaret {
	explicit SuppressUndoCaret(ImplT& impl) : d(impl), saved(impl.undoCaret) { d.undoCaret.reset(); }
	~SuppressUndoCaret() { d.undoCaret = saved; }
	SuppressUndoCaret(const SuppressUndoCaret&) = delete;
	SuppressUndoCaret& operator=(const SuppressUndoCaret&) = delete;
	ImplT& d;
	std::optional<CLogicPoint> saved;
};

} // namespace sakura::core
