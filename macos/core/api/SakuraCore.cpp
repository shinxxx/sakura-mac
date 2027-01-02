/*! @file
	@brief Mac 版核心库的对外接口（计划第 22 步）的实现

	尽量直接调用原版的类，处理方式与原版相同：
	- 读入：env/CReadManager.cpp（类型别设置、编码的自动识别、默认 BOM，CFileLoad 逐行读入）。
	  大的文件和原版一样，用多个线程分段读入（1.0.2），小的文件在一个线程里从头读到尾，结果相同
	  （第 18 步的往返测试确认过分段读入与一次读入相同）。CReadManager 本身在第 29 步编入。
	- 保存：env/CWriteManager.cpp（第一行前加 BOM，逐行 UnicodeToCode）。
	- 编辑：view/CEditView_Command_New.cpp 的 ReplaceData_CEditView3 中 bFastMode 的处理
	  （逻辑位置上的 CSearchAgent::ReplaceData，记录 CReplaceOpe）。
	- 撤销、重做：cmd/CViewCommander_Edit.cpp 的 Command_UNDO、Command_REDO 中 OPE_REPLACE 的处理。
	- 查找：CSearchAgent::SearchWord。全部替换：cmd/CViewCommander_Search.cpp 的 Command_REPLACE_ALL
	  （整个文档、一括置换）。
	- 排版（第 27 步）：doc/layout 的 CLayoutMgr。文档的编辑改成经过 CLayoutMgr::ReplaceData_CLayoutMgr
	  （ReplaceData_CEditView3 的非 bFastMode 的处理），排版随编辑逐段更新，与原版相同。
	  排版的设置与 CEditDoc::OnChangeSetting、CLoadAgent::OnLoad 相同。
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "StdAfx.h"
#include "SakuraCoreImpl.h"
#include "Parallel.h"

namespace sakura::core {

// 公开的数值与原版相同
static_assert(encoding::SJIS == CODE_SJIS && encoding::JIS == CODE_JIS && encoding::EUC == CODE_EUC);
static_assert(encoding::UTF16LE == CODE_UNICODE && encoding::UTF8 == CODE_UTF8 && encoding::UTF7 == CODE_UTF7);
static_assert(encoding::UTF16BE == CODE_UNICODEBE && encoding::CESU8 == CODE_CESU8 && encoding::Latin1 == CODE_LATIN1);
static_assert(encoding::UTF32LE == CODE_UTF32LE && encoding::UTF32BE == CODE_UTF32BE);
static_assert(encoding::AutoDetect == CODE_AUTODETECT && encoding::None == CODE_NONE);
static_assert(static_cast<int>(Eol::None) == static_cast<int>(EEolType::none));
static_assert(static_cast<int>(Eol::CRLF) == static_cast<int>(EEolType::cr_and_lf));
static_assert(static_cast<int>(Eol::LF) == static_cast<int>(EEolType::line_feed));
static_assert(static_cast<int>(Eol::CR) == static_cast<int>(EEolType::carriage_return));
static_assert(static_cast<int>(Eol::NEL) == static_cast<int>(EEolType::next_line));
static_assert(static_cast<int>(Eol::LineSeparator) == static_cast<int>(EEolType::line_separator));
static_assert(static_cast<int>(Eol::ParagraphSeparator) == static_cast<int>(EEolType::paragraph_separator));
static_assert(command::FileSave == F_FILESAVE && command::Undo == F_UNDO && command::Redo == F_REDO);
static_assert(command::NewLineCRLF == F_CHGMOD_EOL_CRLF && command::NewLineLF == F_CHGMOD_EOL_LF && command::NewLineCR == F_CHGMOD_EOL_CR);
static_assert(command::NewLineNEL == F_CHGMOD_EOL_NEL && command::NewLinePS == F_CHGMOD_EOL_PS && command::NewLineLS == F_CHGMOD_EOL_LS);
static_assert(std::is_same_v<Text::value_type, WCHAR>, "Text 与原版的 WCHAR 是同一种字符");
static_assert(static_cast<int>(WrapMethod::None) == WRAP_NO_TEXT_WRAP && static_cast<int>(WrapMethod::SettingWidth) == WRAP_SETTING_WIDTH);
static_assert(static_cast<int>(WrapMethod::WindowWidth) == WRAP_WINDOW_WIDTH);
static_assert(static_cast<int>(TabMark::String) == TABARROW_STRING && static_cast<int>(TabMark::ShortArrow) == TABARROW_SHORT);
static_assert(static_cast<int>(TabMark::LongArrow) == TABARROW_LONG);

namespace {

//! 共有データ。プロセスの終わりの静的オブジェクトの破棄では片づけない（Shutdown だけが片づける。PrepareForExit を参照）
std::unique_ptr<CShareData>& g_shareData = *new std::unique_ptr<CShareData>();

} // namespace
//! 导入了设置、还没有重新启动（第 35 步）。这时 Shutdown 不写出设置，以免盖掉导入的 sakura.ini
bool g_settingsImportPending = false;

//! 排版用的字体（原版 CEditWnd::GetLogfont）。SetLayoutFont 改变
LOGFONT g_layoutFont{};

namespace {

//! 界面层登记的测量函数（SetTextMeasureFunction）
std::atomic<TextMeasureFunction> g_measure{ nullptr };

//! 平台层的测量接口（LOGFONT）→ 界面层的测量函数（字体名、大小）
int MeasureWithLogfont(const LOGFONT& lf, const WCHAR* text, size_t length)
{
	const TextMeasureFunction f = g_measure.load();
	if (!f) return 0;
	return f(lf.lfFaceName, lf.lfHeight < 0 ? -lf.lfHeight : lf.lfHeight, text, length);
}

//! 使っている文書のフォント（第 8 次全面测试 C9：同じフォントの文書は同じものを使う）
std::vector<std::weak_ptr<OwnLayoutFont>> g_ownFonts;
//! いま幅を測るのに使っている文書のフォント。nullptr なら共通のフォント
OwnLayoutFont* g_activeOwnFont = nullptr;
//! LayoutFontPin の数
int g_layoutFontPins = 0;

//! 字体改变后，文字宽度的缓存重新开始（CEditDoc::OnChangeSetting 的 InitCharWidthCache）
void ApplyLayoutFont()
{
	g_activeOwnFont = nullptr;
	SelectCharWidthCache(CWM_FONT_EDIT, CWM_CACHE_LOCAL);
	InitCharWidthCache(g_layoutFont);
}

/*!
	固定ピッチのフォントか（第 8 次全面测试 C32）：「i」と「W」が同じ幅。原版は ChooseFont が LOGFONT に入れる FIXED_PITCH を見る。
	固定ピッチでないフォントに FIXED_PITCH を付けると、半角より広い字がどれも 2 桁になって字の間が空く
*/
bool IsFixedPitchFont(const LOGFONT& lf)
{
	static constexpr WCHAR narrow[] = LTEXT("iiiiiiiiii"), wide[] = LTEXT("WWWWWWWWWW");
	return sakura::platform::MeasureTextWidth(lf, narrow, 10) == sakura::platform::MeasureTextWidth(lf, wide, 10);
}

//! 名前と大きさ（点）→ 排版に使う LOGFONT
LOGFONT MakeLayoutFont(const Text& faceName, std::int32_t size)
{
	LOGFONT lf{};
	lf.lfHeight = -std::max(1, size);
	lf.lfWeight = FW_NORMAL;
	lf.lfCharSet = DEFAULT_CHARSET;
	const size_t n = std::min(faceName.size(), std::size(lf.lfFaceName) - 1);
	std::copy_n(faceName.data(), n, lf.lfFaceName);
	lf.lfPitchAndFamily = IsFixedPitchFont(lf) ? FIXED_PITCH : VARIABLE_PITCH;	// 等宽字体：比半角宽的字符算半角的 2 倍
	return lf;
}

} // namespace

OwnLayoutFont::OwnLayoutFont(const LOGFONT& font) : lf(font)
{
	cache.SelectCache(&widths);
	cache.Init(lf, lf, nullptr);
	cache.Clear();
}

OwnLayoutFont::~OwnLayoutFont()
{
	if (g_activeOwnFont == this) {
		g_activeOwnFont = nullptr;
		SelectCharWidthCache(CWM_FONT_EDIT, CWM_CACHE_LOCAL);
	}
}

void ActivateLayoutFont(OwnLayoutFont* font)
{
	if (g_activeOwnFont == font || 0 < g_layoutFontPins) return;
	g_activeOwnFont = font;
	ReselectLayoutFont();
}

void ReselectLayoutFont()
{
	if (g_activeOwnFont) {
		SelectCharWidthCacheMac(g_activeOwnFont->cache);
	} else {
		SelectCharWidthCache(CWM_FONT_EDIT, CWM_CACHE_LOCAL);
	}
}

LayoutFontPin::LayoutFontPin() { ++g_layoutFontPins; }
LayoutFontPin::~LayoutFontPin() { --g_layoutFontPins; }
bool ExtEolEnabled()
{
	return GetDllShareData().m_Common.m_sEdit.m_bEnableExtEol;
}

CLogicPoint ToLogic(const Position& p) { return CLogicPoint(CLogicInt(p.column), CLogicInt(p.line)); }

Position FromLogic(const CLogicPoint& p) { return Position{ p.GetY2(), p.GetX2() }; }

//! 与 view/CEditView_Command_New.cpp 的 StringToOpeLineData 相同：把文字分成行（换行符算在行内）
void StringToOpeLineData(const WCHAR* pLineData, int nLineDataLen, COpeLineData& lineData, int opeSeq)
{
	int nBegin = 0;
	int i;
	const bool bExtEol = ExtEolEnabled();
	for (i = 0; i < nLineDataLen; i++) {
		if (WCODE::IsLineDelimiter(pLineData[i], bExtEol)) {
			if (i + 1 < nLineDataLen && WCODE::CR == pLineData[i] && WCODE::LF == pLineData[i + 1]) {
				i++;
			}
			CLineData& insertLine = lineData.emplace_back(CLineData());
			insertLine.cmemLine.SetString(&pLineData[nBegin], i - nBegin + 1);
			insertLine.nSeq = opeSeq;
			nBegin = i + 1;
		}
	}
	if (nBegin < i) {
		CLineData& insertLine = lineData.emplace_back(CLineData());
		insertLine.cmemLine.SetString(&pLineData[nBegin], nLineDataLen - nBegin);
		insertLine.nSeq = opeSeq;
	}
}

void FinishWriting(CBinaryOutputStream& out)
{
	if (std::fflush(out.GetFp()) != 0 || std::ferror(out.GetFp()) != 0) throw CError_FileWrite();
	out.Close();
}

Result FromConvertResult(EConvertResult r)
{
	switch (r) {
	case RESULT_COMPLETE: return Result::Ok;
	case RESULT_LOSESOME: return Result::LostSome;
	default:              return Result::Failed;
	}
}

// ---------------------------------------------------------------------------
// 启动和结束
// ---------------------------------------------------------------------------

namespace {

//! App が選んだ界面の言語（第 48 步）
UILanguage g_uiLanguage = UILanguage::Japanese;

//! 言語 → 内蔵の文字列表の番号（sakura::platform）と原版の言語 DLL の名前
struct UILanguageInfo { const char* name; const WCHAR* dll; };
UILanguageInfo InfoOf(UILanguage language)
{
	switch (language) {
	case UILanguage::English: return { "en", LTEXT("sakura_lang_en_US.dll") };
	case UILanguage::Chinese: return { "zh", LTEXT("sakura_lang_zh_CN.dll") };
	default:                  return { "ja", LTEXT("") };
	}
}

std::size_t ResourceLanguageIndex(UILanguage language)
{
	const std::string_view name = InfoOf(language).name;
	for (std::size_t i = 0; i < sakura::platform::ResourceLanguageCount(); ++i) {
		if (name == sakura::platform::ResourceLanguageName(i)) return i;
	}
	return 0;
}

/*!
	第 8 次全面测试（C18）：中国語の訳を直した「(更新)」（「(更新中)」→「(已修改)」）。前の版で保存した sakura.ini の
	タイトルバー・タブの書式に入っている古い訳を、新しい訳にする（既定の書式かどうかを文字で比べ、言語を変えるときも文字で置き換えるため）
*/
void RenewTranslatedWords()
{
	if (sakura::platform::GetResourceLanguage() != ResourceLanguageIndex(UILanguage::Chinese)) return;
	const auto renew = [](auto& buffer) {
		CNativeW text;
		text.SetString(buffer);
		text.Replace(LTEXT("(更新中)"), LS(STR_CAPTION_ACTIVE_UPDATE));
		wcsncpy(buffer, text.GetStringPtr(), std::size(buffer));
		buffer[std::size(buffer) - 1] = LCHAR('\0');
	};
	CommonSetting& common = GetDllShareData().m_Common;
	renew(common.m_sTabBar.m_szTabWndCaption);
	renew(common.m_sWindow.m_szWindowCaptionActive);
	renew(common.m_sWindow.m_szWindowCaptionInactive);
}

/*!
	共通設定の言語を g_uiLanguage にする。原版 CControlTray の MYWM_CHANGESETTING（言語が変わったとき）と同じ順序：
	旧言語の文字列を集める → 言語を選ぶ → 設定の中の旧言語の文字列を新言語に置き換える。
*/
void ApplyUILanguage()
{
	RenewTranslatedWords();
	const std::size_t target = ResourceLanguageIndex(g_uiLanguage);
	if (sakura::platform::GetResourceLanguage() != target) {
		std::vector<sakura::wstring> values;
		g_shareData->ConvertLangValues(values, true);
		sakura::platform::SetResourceLanguage(target);
		g_shareData->ConvertLangValues(values, false);
	}
	GetDllShareData().m_Common.m_sWindow.m_szLanguageDll = InfoOf(g_uiLanguage).dll;
	g_shareData->RefreshString();
}

} // namespace

void SetUILanguage(UILanguage language)
{
	g_uiLanguage = language;
	if (IsStarted()) {
		ApplyUILanguage();
	} else {
		sakura::platform::SetResourceLanguage(ResourceLanguageIndex(language));
	}
}

UILanguage GetUILanguage() { return g_uiLanguage; }

Text ResourceString(std::uint32_t id)
{
	sakura::wstring s;
	sakura::platform::LoadResourceString(id, s);
	return Text(s);
}

namespace {
std::string RawBytes(const CMemory& m)
{
	if (m.GetRawLength() <= 0) return {};
	return std::string(reinterpret_cast<const char*>(m.GetRawPtr()), static_cast<size_t>(m.GetRawLength()));
}
} // namespace

std::optional<std::string> Base64Decode(const Text& text)
{
	// CallDecode は失敗時に ErrorMessage を出すので、DoDecode を呼んで App がメッセージを出す
	CNativeW src(text.data(), text.size());
	CMemory dst;
	if (!CDecode_Base64Decode().DoDecode(src, &dst)) return std::nullopt;
	return RawBytes(dst);
}

std::optional<UuDecodeResult> UuDecode(const Text& text)
{
	CNativeW src(text.data(), text.size());
	CMemory dst;
	CDecode_UuDecode decoder;
	if (!decoder.DoDecode(src, &dst)) return std::nullopt;
	WCHAR szPath[_MAX_PATH] = LTEXT("");
	decoder.CopyFilename(szPath);
	return UuDecodeResult{ RawBytes(dst), Text(szPath) };
}

// ---------------------------------------------------------------------------
// 第 59 步：剪贴板（原版 CKeyBind::CreateKeyBindList、CClipboard::SetHtmlText・SetClipboardByFormat・GetClipboardByFormat）
// ---------------------------------------------------------------------------

Text KeyBindListText()
{
	auto& keyBind = GetDllShareData().m_Common.m_sKeyBind;
	CFuncLookup lookup;	// 原版 CEditDoc::m_cFuncLookup
	lookup.Init(GetDllShareData().m_Common.m_sMacro.m_MacroTable, &GetDllShareData().m_Common);
	CNativeW list;
	CKeyBind::CreateKeyBindList(nullptr, keyBind.m_nKeyNameArrNum, keyBind.m_pKeyNameArr, list, &lookup, FALSE);
	return Text(list.GetStringPtr(), list.GetStringLength());
}

std::string CfHtmlFromFragment(const Text& html)
{
	// CClipboard::SetHtmlText（ヘッダーの数値は原版の計算のまま）
	CNativeW src(html.data(), html.size());
	CNativeA utf8;
	CUtf8().UnicodeToCode(src, utf8._GetMemory());
	const size_t size = static_cast<size_t>(utf8.GetStringLength()) + 134;
	char buf[64];
	std::string data;
	data += "Version:0.9\r\n";
	data += "StartHTML:00000097\r\n";
	std::snprintf(buf, sizeof(buf), "EndHTML:%08zu\r\n", size + 36);
	data += buf;
	data += "StartFragment:00000134\r\n";
	std::snprintf(buf, sizeof(buf), "EndFragment:%08zu\r\n", size);
	data += buf;
	data += "<html><body>\r\n<!--StartFragment -->\r\n";
	data.append(utf8.GetStringPtr(), static_cast<size_t>(utf8.GetStringLength()));
	data += "\r\n<!--EndFragment-->\r\n</body></html>\r\n";
	data += '\0';	// 終端ヌル（GlobalAlloc の nLen + 1）
	return data;
}

Text FragmentFromCfHtml(const std::string& data)
{
	std::string html = data;
	// 目印のコメント（原版 SetHtmlText・Mac 版の public.html）があれば、その間。
	// 原版のヘッダーの StartFragment・EndFragment の数値は実際の位置と合わないので、目印を先に探す
	const std::string begin = "<!--StartFragment -->\r\n", end = "\r\n<!--EndFragment-->";
	const size_t b = data.find(begin);
	const size_t e = data.rfind(end);
	auto number = [&](const char* name) -> long long {
		const size_t p = data.find(name);
		if (p == std::string::npos) return -1;
		return std::strtoll(data.c_str() + p + std::strlen(name), nullptr, 10);
	};
	const size_t gb = data.find("<!--StartFragment");
	const size_t ge = data.rfind("<!--EndFragment");
	const size_t gbEnd = gb == std::string::npos ? gb : data.find("-->", gb);
	if (b != std::string::npos && e != std::string::npos && b + begin.size() <= e) {
		html = data.substr(b + begin.size(), e - b - begin.size());
	} else if (gbEnd != std::string::npos && ge != std::string::npos && gbEnd + 3 <= ge) {
		// ほかのアプリの目印（<!--StartFragment--> 等）
		html = data.substr(gbEnd + 3, ge - gbEnd - 3);
	} else if (data.rfind("Version:", 0) == 0) {
		// ほかのアプリの CF_HTML：ヘッダーの位置
		const long long from = number("StartFragment:"), to = number("EndFragment:");
		if (0 <= from && from <= to && static_cast<size_t>(to) <= data.size()) {
			html = data.substr(static_cast<size_t>(from), static_cast<size_t>(to - from));
		}
	}
	if (const size_t nul = html.find('\0'); nul != std::string::npos) html.resize(nul);
	CMemory mem(html.data(), static_cast<int>(html.size()));
	CNativeW dst;
	CUtf8().CodeToUnicode(mem, &dst);
	return Text(dst.GetStringPtr(), dst.GetStringLength());
}

namespace {
//! CClipboard.cpp の GetEndModeByMode
int GetEndModeByMode(int nMode, int nEndMode)
{
	if (nEndMode == -1) {
		switch (nMode) {
		case -1: nEndMode = 0; break;
		case CODE_AUTODETECT: nEndMode = 0; break;
		case CODE_SJIS: nEndMode = 1; break;
		case CODE_EUC: nEndMode = 1; break;
		case CODE_LATIN1: nEndMode = 1; break;
		case CODE_UNICODE: nEndMode = 2; break;
		case CODE_UNICODEBE: nEndMode = 2; break;
		case CODE_UTF8: nEndMode = 1; break;
		case CODE_CESU8: nEndMode = 1; break;
		case CODE_UTF7: nEndMode = 1; break;
		default: nEndMode = 0; break;
		}
	}
	return nEndMode;
}

} // namespace
//! CClipboard.cpp の GetLengthByMode（nMemLength は GlobalSize）
size_t GetLengthByMode(const std::string& data, int nMode, int nEndMode)
{
	const size_t nMemLength = data.size();
	const BYTE* pData = reinterpret_cast<const BYTE*>(data.data());
	nEndMode = GetEndModeByMode(nMode, nEndMode);
	size_t nLength;
	if (nEndMode == 1) {
		nLength = strnlen(reinterpret_cast<const char*>(pData), nMemLength);
	} else if (nEndMode == 2) {
		const size_t len = nMemLength / 2;
		nLength = 0;
		while (nLength < len && (pData[nLength * 2] != 0 || pData[nLength * 2 + 1] != 0)) nLength++;
		nLength *= 2;
	} else if (nEndMode == 4) {
		const size_t len = nMemLength / 4;
		nLength = 0;
		while (nLength < len && (pData[nLength * 4] | pData[nLength * 4 + 1] | pData[nLength * 4 + 2] | pData[nLength * 4 + 3]) != 0) {
			nLength++;
		}
		nLength *= 4;
	} else {
		nLength = nMemLength;
	}
	return nLength;
}

std::optional<std::string> ClipboardEncode(const Text& text, std::int32_t nMode, std::int32_t nEndMode)
{
	// CClipboard::SetClipboardByFormat（nMode -2 の「通常のサクラの処理」は App がテキストとして置く）
	std::string buf;
	if (nMode == -1) {
		// バイナリモード U+00 - U+ffを0x00 - 0xffにマッピング
		for (const auto ch : text) {
			if (0xff < ch) return std::nullopt;
			buf += static_cast<char>(static_cast<unsigned char>(ch));
		}
	} else {
		const auto eMode = static_cast<ECodeType>(nMode);
		if (!IsValidCodeType(eMode)) return std::nullopt;
		if (eMode == CODE_UNICODE) {
			buf.assign(reinterpret_cast<const char*>(text.data()), text.size() * sizeof(WCHAR));
		} else {
			std::unique_ptr<CCodeBase> pCode(CCodeFactory::CreateCodeBase(eMode, GetDllShareData().m_Common.m_sFile.GetAutoMIMEdecode()));
			CMemory mem;
			if (RESULT_FAILURE == pCode->UnicodeToCode(CNativeW(text.data(), text.size()), &mem)) return std::nullopt;
			buf = RawBytes(mem);
		}
	}
	switch (GetEndModeByMode(nMode, nEndMode)) {
	case 1: buf.append(1, '\0'); break;
	case 2: buf.append(2, '\0'); break;
	case 4: buf.append(4, '\0'); break;
	default: break;
	}
	return buf;
}

bool Startup()
{
	if (g_shareData) return true;
	g_settingsImportPending = false;
	// 与原版 CControlProcess::InitializeProcess 相同的顺序
	CSelectLang::InitializeLanguageEnvironment();
	// 第 48 步：原版と同じく、まず日本語（sakura.exe 内蔵）で既定値を作る。
	// sakura.ini を読むとその言語（szLanguageDll）になり、最後にシステムの言語に切り替える
	sakura::platform::SetResourceLanguage(0);
	g_shareData = std::make_unique<CShareData>();
	g_shareData->InitShareData();
	const bool loaded = CShareData_IO::LoadShareData();
	ApplyUILanguage();
	if (!loaded) {
		CShareData_IO::SaveShareData();
	}
	// 排版的字体：先用共通设置的字体，界面层再用 SetLayoutFont 换成 Mac 的字体
	g_layoutFont = GetDllShareData().m_Common.m_sView.m_lf;
	ApplyLayoutFont();
	return true;
}

void SetTextMeasureFunction(TextMeasureFunction func)
{
	g_measure.store(func);
	sakura::platform::SetTextMeasureFunction(func ? &MeasureWithLogfont : nullptr);
	// 测量方法变了，宽度的缓存重新开始
	for (const auto& weak : g_ownFonts) {
		if (const auto font = weak.lock()) {
			font->lf.lfPitchAndFamily = IsFixedPitchFont(font->lf) ? FIXED_PITCH : VARIABLE_PITCH;
			font->cache.Init(font->lf, font->lf, nullptr);
			font->cache.Clear();
		}
	}
	if (IsStarted()) ApplyLayoutFont();
}

void SetMessageBoxFunction(MessageBoxFunction func)
{
	static_assert(std::is_same_v<MessageBoxFunction, sakura::platform::MessageBoxFunction>);	// 平台层的接口と同じ型
	sakura::platform::SetMessageBoxFunction(func);
}

void SetLayoutFont(const Text& faceName, std::int32_t size)
{
	g_layoutFont = MakeLayoutFont(faceName, size);
	ApplyLayoutFont();
}

//! インクリメンタルサーチの MIGEMO（第 44 步。原版 CEditView::m_pcmigemo = CMigemo::getInstance()）
std::unique_ptr<CMigemo> g_migemo;

void PrepareForExit(bool saveSettings)
{
	if (!g_shareData) return;
	if (saveSettings && !g_settingsImportPending) {
		CShareData_IO::SaveShareData();
	}
	g_migemo.reset();
}

void Shutdown(bool saveSettings)
{
	if (!g_shareData) return;
	if (saveSettings && !g_settingsImportPending) {
		CShareData_IO::SaveShareData();
	}
	g_migemo.reset();	// 第 44 步：インクリメンタルサーチ用の C/Migemo（辞書の設定が変わったら読み直す）
	// 在静态对象析构之前销毁共通设置（第 21 步：析构顺序不对时 macOS 上会异常结束）
	g_shareData.reset();
}

bool IsStarted() { return g_shareData != nullptr; }

Text SettingsFilePath()
{
	return Text(sakura::path_to_wstring(GetIniFileName()));
}

// ---------------------------------------------------------------------------
// 编码、换行符、命令名
// ---------------------------------------------------------------------------

Text EncodingName(Encoding code)
{
	if (!IsValidCodeOrCPType(code)) return {};
	WCHAR name[100] = {};
	CCodePage::GetNameNormal(name, code);
	return Text(name);
}

Text EncodingShortName(Encoding code)
{
	if (!IsValidCodeOrCPType(code)) return {};
	WCHAR name[100] = {};
	CCodePage::GetNameShort(name, code);
	return Text(name);
}

bool IsValidEncoding(Encoding code)
{
	return IsValidCodeOrCPType(code);
}

// 最近使ったファイル、最近使ったフォルダー（第 31 步）

namespace {

Text MenuLabelOfRecentFile(const EditInfo& fi, int index, bool bFavorite)
{
	WCHAR szMenu[_MAX_PATH * 2 + 10] = {};
	CFileNameManager::getInstance()->TransformFileName_MakeCache();
	CFileNameManager::getInstance()->GetMenuFullLabel_MRU(szMenu, int(std::size(szMenu)), &fi, -1, bFavorite, index, nullptr);
	return Text(szMenu);
}

RecentFile ToRecentFile(const EditInfo& fi)
{
	RecentFile r;
	r.path = Text(fi.m_szPath.c_str());
	r.encoding = fi.m_nCharCode;
	r.caret = Position{ std::max(0, static_cast<int>(fi.m_ptCursor.y)), std::max(0, static_cast<int>(fi.m_ptCursor.x)) };
	r.viewTopLine = std::max(0, static_cast<int>(fi.m_nViewTopLine));
	r.typeId = fi.m_nTypeId;
	r.marks = Text(fi.m_szMarkLines);
	return r;
}

} // namespace

std::vector<RecentFile> RecentFiles()
{
	// 与原版 CMRUFile::CreateMenu 相同（到「ファイルの履歴MAX」为止）
	std::vector<RecentFile> result;
	if (!IsStarted()) return result;
	CRecentFile cRecentFile;
	for (int i = 0; i < cRecentFile.GetItemCount() && i < cRecentFile.GetViewCount(); ++i) {
		const EditInfo* p = cRecentFile.GetItem(i);
		if (!p) continue;
		RecentFile r = ToRecentFile(*p);
		r.favorite = cRecentFile.IsFavorite(i);
		r.menuLabel = MenuLabelOfRecentFile(*p, i, false);
		result.push_back(std::move(r));
	}
	cRecentFile.Terminate();
	return result;
}

std::vector<RecentFolder> RecentFolders()
{
	// 与原版 CMRUFolder::CreateMenu 相同（到「フォルダーの履歴MAX」为止）
	std::vector<RecentFolder> result;
	if (!IsStarted()) return result;
	CRecentFolder cRecentFolder;
	CFileNameManager::getInstance()->TransformFileName_MakeCache();
	for (int i = 0; i < cRecentFolder.GetItemCount() && i < cRecentFolder.GetViewCount(); ++i) {
		const WCHAR* pszFolder = cRecentFolder.GetItemText(i);
		if (!pszFolder) continue;
		RecentFolder r;
		r.path = Text(pszFolder);
		r.favorite = cRecentFolder.IsFavorite(i);
		WCHAR szMenu[_MAX_PATH * 2 + 10] = {};
		CFileNameManager::getInstance()->GetMenuFullLabel(szMenu, int(std::size(szMenu)), false, pszFolder, -1, false, CODE_NONE, false, i, true, nullptr);
		r.menuLabel = Text(szMenu);
		result.push_back(std::move(r));
	}
	cRecentFolder.Terminate();
	return result;
}

std::optional<RecentFile> FindRecentFile(const Text& path)
{
	if (!IsStarted() || path.empty()) return std::nullopt;
	EditInfo fi;
	if (!CMRUFile().GetEditInfo(path.c_str(), &fi)) return std::nullopt;
	return ToRecentFile(fi);
}

void AddRecentFile(const RecentFile& file)
{
	if (!IsStarted() || file.path.empty() || file.path.size() >= _MAX_PATH) return;
	EditInfo fi;
	fi.m_szPath = file.path.c_str();
	fi.m_nViewTopLine = CLayoutInt(file.viewTopLine);
	fi.m_nViewLeftCol = CLayoutInt(0);
	fi.m_ptCursor.Set(CLogicInt(file.caret.column), CLogicInt(file.caret.line));
	fi.m_nCharCode = static_cast<ECodeType>(file.encoding);
	fi.m_nTypeId = file.typeId;
	fi.m_szMarkLines = file.marks.substr(0, MAX_MARKLINES_LEN).c_str();
	CMRUFile().Add(&fi);
}

void RemoveRecentFile(const Text& path)
{
	if (!IsStarted() || path.empty()) return;
	CRecentFile cRecentFile;
	const int n = cRecentFile.FindItemByPath(path.c_str());
	if (0 <= n) cRecentFile.DeleteItem(n);
	cRecentFile.Terminate();
}

void ClearRecentFiles()
{
	if (!IsStarted()) return;
	CMRUFile cMRU;
	cMRU.ClearAll();
}

void ClearRecentFolders()
{
	if (!IsStarted()) return;
	CMRUFolder cMRUFolder;
	cMRUFolder.ClearAll();
}

Text ExpandMetaToFolder(const Text& path)
{
	// Mac のパスは _MAX_PATH（260）より長くてよい。展開できないときは元のまま返す（第 113 步 code-review）
	std::vector<WCHAR> expanded(4096, 0);
	if (!CFileNameManager::ExpandMetaToFolder(path.c_str(), expanded.data(), int(expanded.size()))) return path;
	return Text(expanded.data());
}

// 文件对话框的编码列表（第 30 步）

std::vector<EncodingChoice> EncodingChoices()
{
	// 顺序与原版 CDlgOpenFile_CommonItemDialog::Customize 相同
	std::vector<EncodingChoice> result;
	CCodeTypesForCombobox cCodeTypes;
	for (size_t i = 0; i < cCodeTypes.GetCount(); ++i) {
		result.push_back({ cCodeTypes.GetCode(i), Text(cCodeTypes.GetName(i)) });
	}
	return result;
}

std::vector<EncodingChoice> CodePageChoices()
{
	// 与原版 CDlgOpenFile_CommonItemDialog::AddComboCodePages 相同
	std::vector<EncodingChoice> result;
	result.push_back({ CODE_CPACP, Text(LTEXT("CP_ACP")) });
	result.push_back({ CODE_CPOEM, Text(LTEXT("CP_OEM")) });
	for (const auto& cp : CCodePage::GetCodePageList()) {
		result.push_back({ cp.first, Text(cp.second) });
	}
	return result;
}

bool EncodingCanHaveBom(Encoding code)
{
	if (!IsValidCodeOrCPType(code)) return false;
	return CCodeTypeName(static_cast<ECodeType>(code)).UseBom();
}

bool EncodingBomDefault(Encoding code)
{
	if (!IsValidCodeOrCPType(code)) return false;
	return CCodeTypeName(static_cast<ECodeType>(code)).IsBomDefOn();
}

bool EncodingCanBeDefault(Encoding code)
{
	if (!IsValidCodeOrCPType(code)) return false;
	return CCodeTypeName(static_cast<ECodeType>(code)).CanDefault();
}

Text EolText(Eol eol)
{
	const CEol cEol(static_cast<EEolType>(eol));
	return Text(cEol.GetValue2(), cEol.GetLen());
}

Text CommandName(FunctionCode code)
{
	if (code <= 0) return {};
	const WCHAR* psz = LS(static_cast<UINT>(code));
	return psz ? Text(psz) : Text();
}

// ---------------------------------------------------------------------------
// 菜单与按键分配（第 34 步）
// ---------------------------------------------------------------------------

std::vector<MenuItem> MainMenu()
{
	std::vector<MenuItem> result;
	if (!IsStarted()) return result;
	const auto& menu = GetDllShareData().m_Common.m_sMainMenu;
	const int n = std::clamp<int>(menu.m_nMainMenuNum, 0, MAX_MAINMENU);
	result.reserve(n);
	for (int i = 0; i < n; ++i) {
		const CMainMenu& m = menu.m_cMainMenuTbl[i];
		MenuItem item;
		item.level = m.m_nLevel;
		item.type = static_cast<MenuItemType>(m.m_nType);
		item.code = m.m_nFunc;
		// 原版 CEditWnd::LayoutMainMenu：名字没有设置并且有功能编号时用字符串表
		if (m.m_sName[0] != L'\0') {
			item.name = Text(m.m_sName.c_str());
		} else if (m.m_nFunc != F_NODE && m.m_nFunc != F_0) {
			item.name = CommandName(m.m_nFunc);
		}
		item.accessKey = Text(m.m_sKey.c_str());
		result.push_back(std::move(item));
	}
	// 第 67 步：Mac 版で隠す機能（SQL*Plus・外部コマンド・外部ヘルプ等）は出さない
	return RemoveHiddenFunctions(result, [](const MenuItem& m) { return m.level; },
		[](const MenuItem& m) { return m.type == MenuItemType::Separator; },
		[](const MenuItem& m) { return m.type != MenuItemType::Submenu && IsHiddenFunction(m.code); });
}

std::vector<KeyBinding> KeyBindings()
{
	std::vector<KeyBinding> result;
	if (!IsStarted()) return result;
	const auto& bind = GetDllShareData().m_Common.m_sKeyBind;
	const int n = std::clamp<int>(bind.m_nKeyNameArrNum, 0, int(std::size(bind.m_pKeyNameArr)) - 1);
	for (int i = 0; i < n; ++i) {
		const KEYDATA& key = bind.m_pKeyNameArr[i];
		// 鼠标（VKEX_DBL_CLICK 以后，0x100～）不是键盘
		if (key.m_nKeyCode <= 0 || 0x100 <= key.m_nKeyCode) continue;
		for (int mod = 0; mod < 8; ++mod) {
			if (key.m_nFuncCodeArr[mod] == F_0) continue;
			result.push_back(KeyBinding{ static_cast<std::uint16_t>(key.m_nKeyCode), static_cast<std::uint8_t>(mod),
				key.m_nFuncCodeArr[mod], Text(key.m_szKeyName) });
		}
	}
	return result;
}

FunctionCode FunctionForKey(std::uint16_t keyCode, std::uint8_t modifiers)
{
	if (!IsStarted() || 0x100 <= keyCode || 8 <= modifiers) return 0;
	const auto& bind = GetDllShareData().m_Common.m_sKeyBind;
	// 原版 CKeyBind::GetFuncCode：键码→表的下标（m_VKeyToKeyNameArr）
	const int idx = bind.m_VKeyToKeyNameArr[keyCode];
	if (idx < 0 || bind.m_nKeyNameArrNum < idx || int(std::size(bind.m_pKeyNameArr)) <= idx) return 0;
	const KEYDATA& key = bind.m_pKeyNameArr[idx];
	if (key.m_nKeyCode != keyCode) return 0;
	// 全面重测 4 の差 ④：割り当てがない（F_DEFAULT）キーはデフォルト機能（原版 CKeyBind::GetFuncCodeAt → GetDefFuncCode：
	// Ctrl+F4 は 閉じて(無題)／まとめて表示なら 閉じる、Alt+F4 は 閉じる／まとめて表示で「…現在のファイルのみ閉じる」でなければ グループを閉じる）
	if (key.m_nFuncCodeArr[modifiers] == F_DEFAULT) return CKeyBind::GetDefFuncCode(keyCode, modifiers);
	return key.m_nFuncCodeArr[modifiers];
}

FunctionCode DefaultFunctionForKey(std::uint16_t keyCode, std::uint8_t modifiers)
{
	if (!IsStarted() || 8 <= modifiers) return 0;
	return CKeyBind::GetDefFuncCode(keyCode, modifiers);
}

FunctionCode FunctionForMouse(std::int32_t button, std::uint8_t modifiers)
{
	// 原版 CEditView::OnMBUTTONDOWN 等：m_pKeyNameArr[MOUSEFUNCTION_*]。键码 VKEX_DBL_CLICK（0x100）+ button 的那一项
	if (!IsStarted() || button < 0 || 10 < button || 8 <= modifiers) return 0;	// 10：ホイール右（VKEX_WHEEL_RIGHT）
	const auto& bind = GetDllShareData().m_Common.m_sKeyBind;
	const int keyCode = 0x100 + button;
	const int idx = bind.m_VKeyToKeyNameArr[keyCode];
	if (idx < 0 || bind.m_nKeyNameArrNum < idx || int(std::size(bind.m_pKeyNameArr)) <= idx) return 0;
	const KEYDATA& key = bind.m_pKeyNameArr[idx];
	if (key.m_nKeyCode != keyCode) return 0;
	return key.m_nFuncCodeArr[modifiers];
}

// ---------------------------------------------------------------------------
// 文档
// ---------------------------------------------------------------------------

Document::Document() : m_impl(std::make_unique<Impl>())
{
	m_impl->layout.Create(nullptr, &m_impl->lines);	// Mac 版没有 CEditDoc
}

Document::~Document()
{
	// 性能第 10 步：SaveAs が書き出しを別のスレッドに渡して待っている間に捨ててはいけない（SaveAs が戻った後でこの文書を使う）。
	// 守られなかったときも、書いているスレッドが行のデータを読み終わるまでは待つ
	assert(!m_impl || !m_impl->backgroundSaveActive);
	if (m_impl) m_impl->WaitForBackgroundWrite();
	if (m_impl && m_impl->pOpeBlk) delete m_impl->pOpeBlk;
}

std::unique_ptr<Document> Document::Create()
{
	if (!IsStarted()) return nullptr;
	std::unique_ptr<Document> doc(new Document());
	doc->m_impl->InitNew();
	return doc;
}

void Document::CloseToUntitled()
{
	// CDocFileOperation::FileClose：既存データのクリア（CEditDoc::InitDoc）→ 新規文書
	auto& d = *m_impl;
	d.ClearDocument();
	d.info = FileInfo{};
	d.restoredView.reset();
	d.InitNew();
}

// ----- 打开、保存 -----

ParallelRule g_parallelRule;
std::chrono::milliseconds g_progressInterval{ 16 };

void Document::SetParallelForTest(std::int32_t threads, std::int64_t minSize)
{
	g_parallelRule.threads = threads;
	g_parallelRule.minSize = minSize;
}

void Document::SetProgressIntervalForTest(std::int32_t ms)
{
	g_progressInterval = std::chrono::milliseconds(ms);
}

void Document::SetMaxLineBytesForTest(std::int64_t bytes)
{
	CFileLoad::SetMaxLineBytesForTest(0 < bytes ? static_cast<size_t>(bytes) : CFileLoad::MAX_LINE_BYTES);
}

Document::ParallelCounts Document::LastParallelForTest()
{
	return ParallelCounts{ g_parallelRule.openedParts, g_parallelRule.savedBlocks, g_parallelRule.checkedBlocks };
}

namespace {

//! 途中の行から読み始められるか。前の行の状態を引き継ぐもの（JIS・UTF-7）と、端数のバイトがある UTF-16・UTF-32 は、頭から順に読む
bool CanReadFromMiddle(ECodeType eCharCode, std::size_t nFileSize)
{
	if (eCharCode == CODE_JIS || eCharCode == CODE_UTF7 || eCharCode == static_cast<ECodeType>(CP_UTF7)) return false;
	switch (CCodePage::GetEncodingTrait(eCharCode)) {
	case ENCODING_TRAIT_UTF16LE:
	case ENCODING_TRAIT_UTF16BE:
		return nFileSize % 2 == 0;
	case ENCODING_TRAIT_UTF32LE:
	case ENCODING_TRAIT_UTF32BE:
		return nFileSize % 4 == 0;
	default:
		return true;
	}
}

/*!
	load の行を終わりまで読んで、lines に足す（原版 CReadManager::ReadLines）。
	@param stop			true になったら途中でやめる。tick が false を返したら（取り消し）true にする
	@param allocMutex	ほかのスレッドも同時に読むとき、行を作る（行のメモリーを取る）順番の鍵。nullptr：このスレッドだけで読む
*/
template <class Tick>
EConvertResult ReadLines(CFileLoad& load, CDocLineMgr& lines, bool bExtEol, std::atomic<bool>& stop, std::mutex* allocMutex, const Tick& tick)
{
	EConvertResult eRet = RESULT_COMPLETE;
	EConvertResult eRead;
	CNativeW cUnicodeBuffer;
	CEol cEol;
	// 1024 行ずつ、鍵を持って続けて作る。1 行ずつ作ると、いろいろな場所の行がメモリーの上で混ざって、
	// 後で頭からたどる処理（検索など）が遅くなる
	constexpr std::size_t kBlockLines = 1024, kBlockChars = 1024 * 1024;
	std::basic_string<WCHAR> block;
	std::vector<int> lengths;
	const auto addLine = [&](const WCHAR* p, int n) { lines.AddNewLine()->SetDocLineString(p, n, bExtEol); };	// CDocEditAgent::AddLineStrX
	const auto flush = [&] {
		if (lengths.empty()) return;
		std::lock_guard lock(*allocMutex);
		CPoolResource<CDocLine>::CBulkScope cBulkScope(static_cast<CPoolResource<CDocLine>&>(*lines.GetMemoryResource()));
		const WCHAR* p = block.data();
		for (const int n : lengths) {
			addLine(p, n);
			p += n;
		}
		block.clear();
		lengths.clear();
	};
	while (!stop.load(std::memory_order_relaxed) && RESULT_FAILURE != (eRead = load.ReadLine(&cUnicodeBuffer, &cEol))) {
		if (eRead == RESULT_LOSESOME) {
			eRet = RESULT_LOSESOME;
		}
		const WCHAR* const pLine = cUnicodeBuffer.GetStringPtr();
		const int nLineLen = cUnicodeBuffer.GetStringLength();
		if (!allocMutex) {
			addLine(pLine, nLineLen);
		} else if (kBlockChars <= static_cast<std::size_t>(nLineLen)) {	// とても長い行は、block に写さないでそのまま足す
			flush();
			std::lock_guard lock(*allocMutex);
			addLine(pLine, nLineLen);
		} else {
			block.append(pLine, nLineLen);
			lengths.push_back(nLineLen);
			if (kBlockLines <= lengths.size() || kBlockChars <= block.size()) flush();
		}
		if (!tick()) stop = true;
	}
	flush();
	return eRet;
}

/*!
	開いたファイル load の行を全部読んで、lines に足す。
	大きなファイルは、原版（CReadManager）と同じく行の切れ目で分けて、いくつかのスレッドで読む。
	@param tick	読んだ割合（0〜100）を求める関数を渡して、ときどき呼ぶ（呼んだスレッドだけ）。false を返したら（取り消し）途中でやめる
	@param[out] pCanceled	途中でやめた
*/
template <class Tick>
EConvertResult ReadAllLines(CFileLoad& load, ECodeType eCharCode, CDocLineMgr& lines, const Tick& tick, bool* pCanceled)
{
	constexpr std::int64_t kParallelMinBytes = 4 * 1024 * 1024;	// これより小さいファイルは、分けても速くならない
	const bool bExtEol = ExtEolEnabled();
	const std::size_t nFileSize = static_cast<std::size_t>(load.GetFileSize());
	const int nThreads = CanReadFromMiddle(eCharCode, nFileSize) ? ParallelThreads(static_cast<std::int64_t>(nFileSize), kParallelMinBytes) : 1;
	std::atomic<bool> stop{ false };
	EConvertResult eRet = RESULT_COMPLETE;

	struct Part {
		CFileLoad load;
		CDocLineMgr lines;
		EConvertResult result = RESULT_COMPLETE;
	};
	std::vector<std::unique_ptr<Part>> parts;
	if (2 <= nThreads) {
		// 遅いコア（高効率コア）があっても待たされないように、スレッドの数より細かく分けて、空いたスレッドが次を取る
		const int nParts = nThreads * 4;
		std::size_t nBegin = load.GetNextLineOffset(0);
		for (int i = 1; i <= nParts; i++) {
			const std::size_t nSplit = i == nParts ? nFileSize : static_cast<std::size_t>(static_cast<double>(nFileSize) / nParts * i);
			if (nSplit <= nBegin) continue;	// 長い行の途中：行の終わりはもう分かっている（1 行が何百 MB もあるファイルで、何度も探さない）
			const std::size_t nEnd = load.GetNextLineOffset(nSplit);
			if (nEnd <= nBegin) continue;
			auto part = std::make_unique<Part>();
			part->load.Prepare(load, nBegin, nEnd);
			part->lines.SetMemoryResource(lines.GetMemoryResource());
			parts.push_back(std::move(part));
			nBegin = nEnd;
		}
	}
	if (parts.size() < 2) {	// 分けない（1 行だけの大きなファイルも）
		g_parallelRule.openedParts = 0;
		eRet = ReadLines(load, lines, bExtEol, stop, nullptr, [&] { return tick([&] { return load.GetPercent(); }); });
		*pCanceled = stop;
		return eRet;
	}
	g_parallelRule.openedParts = static_cast<int>(parts.size());

	std::mutex allocMutex;
	std::atomic<std::size_t> nNext{ 0 }, nDone{ 0 };
	RunParallel(std::min(nThreads, static_cast<int>(parts.size())), [&](bool bCaller) {
		for (std::size_t i; (i = nNext.fetch_add(1)) < parts.size();) {
			Part& part = *parts[i];
			const auto percent = [&] {
				return static_cast<int>((static_cast<double>(nDone.load(std::memory_order_relaxed)) * 100 + part.load.GetPercent()) / static_cast<double>(parts.size()));
			};
			try {
				part.result = ReadLines(part.load, part.lines, bExtEol, stop, &allocMutex, [&] { return !bCaller || tick(percent); });
			} catch (...) {
				stop = true;	// ほかのスレッドも途中でやめる
				throw;
			}
			nDone.fetch_add(1);
		}
	});
	for (auto& part : parts) {
		if (part->result == RESULT_LOSESOME) eRet = RESULT_LOSESOME;
		lines.AppendAsMove(part->lines);
	}
	*pCanceled = stop;
	return eRet;
}

} // namespace

Result Document::Open(const Text& path, const OpenOptions& options)
{
	auto& d = *m_impl;
	if (path.empty()) return Result::InvalidArgument;
	// 第 7 次全面重测（S74）：没有的编码编号（-CODE=12345）不算错，用类型的默认编码打开（下面，与原版 CReadManager 相同）

	// 第 7 次全面重测（S5）：先把文件读出来，读得了再清空现在的内容。读不了时文档原样留着（「開き直す」失败后不会变成空的）
	d.WaitForBackgroundWrite(false);	// 正在写出的可能就是这个文件

	// 历史里上次的编码和类型（CMruListener::OnBeforeLoad。第 31 步）
	EditInfo fiPrev;
	const bool bInMRU = options.useHistory && CMRUFile().GetEditInfo(path.c_str(), &fiPrev);
	const ECodeType ePrevCode = bInMRU ? fiPrev.m_nCharCode : CODE_NONE;
	const int nPrevType = bInMRU ? fiPrev.m_nTypeId : -1;
	const STypeConfigMini* type = nullptr;
	if (!CDocTypeManager().GetTypeConfigMini(Impl::FindType(path, nPrevType), &type) || !type) return Result::Failed;

	// 以下与 CReadManager::ReadFile_To_CDocLineMgr 相同
	ECodeType eCharCode = static_cast<ECodeType>(options.encoding);
	const bool bSpecified = IsValidCodeOrCPType(eCharCode);	// 是否指定了编码
	if (CODE_AUTODETECT == eCharCode) {
		CCodeMediator cmediator(type->m_encoding);
		eCharCode = cmediator.CheckKanjiCodeOfFile(path.c_str());
	}
	if (!IsValidCodeOrCPType(eCharCode)) {
		eCharCode = type->m_encoding.m_eDefaultCodetype;
	}
	// 与上次的编码不同时（原版 CMruListener::OnBeforeLoad）
	if (IsValidCodeOrCPType(ePrevCode) && eCharCode != ePrevCode) {
		if (GetDllShareData().m_Common.m_sFile.GetQueryIfCodeChange() && options.askUsePreviousEncoding) {
			// 共通设置「前回と異なる文字コードの時に問い合わせを行う」
			if (options.askUsePreviousEncoding(eCharCode, ePrevCode)) {
				eCharCode = ePrevCode;
			}
		} else if (!bSpecified) {
			// 不问时：自动识别时用上次的编码，指定时用指定的编码（原版的默认回答）
			eCharCode = ePrevCode;
		}
	}
	bool bBom;
	if (eCharCode == type->m_encoding.m_eDefaultCodetype) {
		bBom = type->m_encoding.m_bDefaultBom;
	} else {
		bBom = CCodeTypeName(eCharCode).IsBomDefOn();
	}

	EConvertResult eRet = RESULT_COMPLETE;
	bool bCanceled = false;
	// 取消了：空的无题文档
	const auto cancelOpen = [&] {
		d.ClearDocument();
		d.info = FileInfo{};
		d.DoLayout();
		return Result::Canceled;
	};
	// 性能第 5 步：进度和取消（原版 CReadManager::ReadFile_To_CDocLineMgr 的 NotifyProgress + BlockingHook）
	if (options.progress && !options.progress(ProgressPhase::Reading, 0)) return cancelOpen();
	try {
		CFileLoad cfl(type->m_encoding);
		int nReadPercent = 0;	// 把文件读进内存占的部分（0～20 %。4 MB 以内的文件是 0）
		try {
			// 文件的内容在这里全部读进内存（platform/src/file_api.cpp 的 MapViewOfFile），后面不会再因为文件而失败
			const ReadWholeFileScope readWhole([&](int percent) {
				nReadPercent = 20;
				bCanceled = options.progress && !options.progress(ProgressPhase::Reading, percent / 5);
				return !bCanceled;
			});
			cfl.FileOpen(path.c_str(), true, eCharCode, GetDllShareData().m_Common.m_sFile.GetAutoMIMEdecode(), &bBom);
		}
		catch (const CError_FileOpen&) {
			return bCanceled ? cancelOpen() : Result::Failed;	// Failed：现在的内容还没有动
		}
		if (cfl.HasTooLongLine()) return Result::LineTooLong;	// 1.0.2（卡死测试）：同上
		d.ClearDocument();
		d.info = FileInfo{};
		d.restoredView.reset();
		d.ResetForType(path, nPrevType);
		d.ResetWrap();
		if (!bCanceled) {
			ProgressTicker ticker(options.progress, ProgressPhase::Reading);
			const auto tick = [&](const auto& percent) {
				return ticker.Tick([&] { return nReadPercent + percent() * (100 - nReadPercent) / 100; });
			};
			eRet = ReadAllLines(cfl, eCharCode, d.lines, tick, &bCanceled);
		}
		cfl.FileClose();
	}
	catch (const CError_FileOpen&) {
		d.lines.DeleteAllLine();
		d.DoLayout();
		return Result::Failed;
	}
	catch (const CError_FileRead&) {
		d.lines.DeleteAllLine();
		d.DoLayout();
		return Result::Failed;
	}

	if (bCanceled) return cancelOpen();

	d.info.path = path;
	d.info.encoding = eCharCode;
	d.info.bom = bBom;
	d.loadedEncoding = eCharCode;
	d.loadedBom = bBom;
	d.movedSinceSave = false;
	d.ResetNewLineEol();
	d.DetectIndentOnLoad();	// 第 72 步：CDocEditor::OnAfterLoad のインデントスタイル検出
	// CLoadAgent::OnLoad
	if (options.progress) {
		if (!options.progress(ProgressPhase::Reading, 100)) return cancelOpen();
		const std::function<bool(int)> layoutProgress = [&](int percent) { return options.progress(ProgressPhase::Layout, percent); };
		if (!d.DoLayout(&layoutProgress)) return cancelOpen();
	} else {
		d.DoLayout();
	}

	// 恢复光标位置，登记到历史（与原版 CMruListener::OnAfterLoad 相同，第 31 步）
	if (options.useHistory) {
		Position caret{};
		std::int32_t viewTopLine = 0;
		if (bInMRU && GetDllShareData().m_Common.m_sFile.GetRestoreCurPosition()) {
			RestoredView view;
			CLayoutPoint ptCaretPos;
			// 1.0.2：履歴の位置が負の数（壊れた sakura.ini）なら 0 にする（換算で範囲外を読んで終了した。卡死测试）
			fiPrev.m_ptCursor.Set(std::max(CLogicInt(0), fiPrev.m_ptCursor.GetX2()), std::max(CLogicInt(0), fiPrev.m_ptCursor.GetY2()));
			d.layout.LogicToLayout(fiPrev.m_ptCursor, &ptCaretPos);
			if (ptCaretPos.GetY2() >= d.layout.GetLineCount()) {
				// 超过文件末尾时移到文件末尾
				view.toEnd = true;
				view.caret = EndPosition();
			} else {
				// 光标不放在换行符的中间（原版在排版位置上退 1 桁；这里收在行的长度以内）
				CLogicInt x = fiPrev.m_ptCursor.x;
				if (const CDocLine* pTmpDocLine = d.lines.GetLine(fiPrev.m_ptCursor.GetY2())) {
					if (pTmpDocLine->GetLengthWithoutEOL() < x) x = pTmpDocLine->GetLengthWithoutEOL();
				}
				view.caret = Position{ static_cast<std::int32_t>(fiPrev.m_ptCursor.y), static_cast<std::int32_t>(x) };
				view.viewTopLine = std::max<std::int32_t>(0, static_cast<std::int32_t>(fiPrev.m_nViewTopLine));
			}
			d.restoredView = view;
			caret = view.caret;
			viewTopLine = view.viewTopLine;
		}
		// ブックマーク復元（第 44 步）。历史里的记录照原样留着（原版 OnAfterLoad 的 eiOld.m_szMarkLines）
		Text marks;
		if (bInMRU && GetDllShareData().m_Common.m_sFile.GetRestoreBookmarks()) {
			marks = Text(fiPrev.m_szMarkLines);
			SetBookmarkList(marks);
		}
		AddToRecentWithMarks(caret, viewTopLine, marks);
	}
	return FromConvertResult(eRet);
}

namespace {

/*!
	保存の変換を、行のまとまりごとにいくつかのスレッドで行い、順番どおりに書く（1 行ずつ変換して書いたのと同じバイト列になる）。
	行の少ない文書では何もしない（IsParallel が false。呼ぶ側が 1 行ずつ書く）。
*/
class CParallelLineWriter {
public:
	CParallelLineWriter(ECodeType eCharCode, std::int64_t nLineCount)
		: m_code(eCharCode), m_nThreads(ParallelThreads(nLineCount, kParallelMinLines))
	{
		g_parallelRule.savedBlocks = 0;
		if (2 <= m_nThreads) m_slots.resize(static_cast<std::size_t>(m_nThreads) * 4);
	}
	bool IsParallel() const { return !m_slots.empty(); }
	//! pcDocLine から先のいくつかのまとまりを書いて、次の行に進める。返り値は書いた行数
	int Write(const CDocLine*& pcDocLine, CBinaryOutputStream& out, EConvertResult& nRetVal)
	{
		int nLines = 0;
		std::size_t nUsed = 0;
		for (auto& slot : m_slots) {
			if (!pcDocLine) break;
			slot.first = pcDocLine;
			slot.count = 0;
			// 長い行が続くときに、変換した結果がメモリーを使いすぎないように、文字の数でも区切る
			for (std::int64_t nChars = 0; pcDocLine && slot.count < m_nBlockLines && nChars < kMaxBlockChars; pcDocLine = pcDocLine->GetNextLine()) {
				nChars += static_cast<int>(pcDocLine->GetLengthWithEOL());
				slot.count++;
			}
			nLines += slot.count;
			nUsed++;
		}
		std::atomic<std::size_t> nNext{ 0 };
		RunParallel(std::min(m_nThreads, static_cast<int>(nUsed)), [&](bool) {
			std::unique_ptr<CCodeBase> code(CCodeFactory::CreateCodeBase(m_code, 0));
			CMemory buffer;
			for (std::size_t i; (i = nNext.fetch_add(1)) < nUsed;) m_slots[i].Convert(*code, buffer);
		});
		m_nBlockLines = std::min(kMaxBlockLines, m_nBlockLines * 2);
		for (std::size_t i = 0; i < nUsed; i++) {
			const Slot& slot = m_slots[i];
			if (slot.result == RESULT_FAILURE) throw CError_FileWrite();
			if (slot.result == RESULT_LOSESOME) nRetVal = RESULT_LOSESOME;
			for (std::size_t nPos = 0; nPos < slot.bytes.size();) {
				const std::size_t nLen = std::min<std::size_t>(slot.bytes.size() - nPos, 1024 * 1024 * 1024);	// Write は int で受け取る
				out.Write(slot.bytes.data() + nPos, static_cast<int>(nLen));
				nPos += nLen;
			}
		}
		g_parallelRule.savedBlocks += static_cast<int>(nUsed);
		return nLines;
	}

private:
	//! 行のまとまり 1 つと、変換した結果
	struct Slot {
		void Convert(CCodeBase& code, CMemory& buffer)
		{
			bytes.clear();
			result = RESULT_COMPLETE;
			const CDocLine* p = first;
			for (int i = 0; i < count; i++, p = p->GetNextLine()) {
				const EConvertResult e = code.UnicodeToCode(p->_GetDocLineDataWithEOL(), &buffer);
				if (e == RESULT_FAILURE) {
					result = e;
					return;
				}
				if (e == RESULT_LOSESOME) result = RESULT_LOSESOME;
				bytes.append(reinterpret_cast<const char*>(buffer.GetRawPtr()), static_cast<std::size_t>(buffer.GetRawLength()));
			}
		}
		std::string bytes;
		const CDocLine* first = nullptr;
		int count = 0;
		EConvertResult result = RESULT_COMPLETE;
	};
	static constexpr std::int64_t kParallelMinLines = 16 * 1024;	// これより行の少ない文書は、分けても速くならない
	static constexpr int kMaxBlockLines = 1024;
	static constexpr std::int64_t kMaxBlockChars = 256 * 1024;
	ECodeType m_code;
	int m_nThreads;
	int m_nBlockLines = 4;	// 始めは少しずつ（時間のかかる保存を、すぐに後ろのスレッドへ渡せるように）、だんだん大きくする
	std::vector<Slot> m_slots;
};

} // namespace

Result Document::SaveAs(const Text& path, const SaveOptions& options)
{
	auto& d = *m_impl;
	if (path.empty()) return Result::InvalidArgument;
	// 性能第 10 步：この文書の書き出しが別のスレッドで進んでいる途中の保存（入れ子）：先に書き終わるのを待つ
	// （同じファイルを 2 つのスレッドが同時に書かない。文書は変えないので「途中で変更した」にはしない）
	d.WaitForBackgroundWrite(false);
	const ECodeType eCharCode = static_cast<ECodeType>(options.encoding.value_or(d.info.encoding));
	if (!IsValidCodeOrCPType(eCharCode)) return Result::InvalidArgument;
	const bool bBom = options.bom.value_or(d.info.bom);

	// 统一换行符（CSaveAgent::OnPreBeforeSave → CDocVisitor::SetAllEol，可以撤销）
	if (options.eol != Eol::None) {
		const CEol cEol(static_cast<EEolType>(options.eol));
		int nReplaces = 0;
		for (const CDocLine* p = d.lines.GetDocLineTop(); p; p = p->GetNextLine()) {
			if (p->GetEol().IsValid() && p->GetEol() != cEol) nReplaces++;
		}
		BeginEdit();
		{
			// 1.0.2：直す行が多いとき、レイアウトは最後に 1 回作り直す
			const Impl::BulkScope scope(d, d.WantsBulkForLineEdits(nReplaces));
			for (int nLine = 0; ; nLine++) {
				const CDocLine* pcDocLine = d.lines.GetLine(CLogicInt(nLine));
				if (!pcDocLine) break;
				if (pcDocLine->GetEol().IsValid() && pcDocLine->GetEol() != cEol) {
					CLogicRange sRange;
					sRange.SetFrom(CLogicPoint(pcDocLine->GetLengthWithoutEOL(), CLogicInt(nLine)));
					sRange.SetTo(CLogicPoint(pcDocLine->GetLengthWithEOL(), CLogicInt(nLine)));
					d.ReplaceWithUndo(sRange, cEol.GetValue2(), cEol.GetLen());
				}
			}
		}
		EndEdit();
		d.newLineEol = cEol;	// CSaveAgent::OnAfterSave：输入换行符也改掉
	}

	// 以下与 CWriteManager::WriteFile_From_CDocLineMgr 相同
	EConvertResult nRetVal = RESULT_COMPLETE;
	bool bChangedWhileWriting = false;	// 性能第 10 步：别的线程写的期间文档被改了
	bool bClearedWhileWriting = false;	// 同上：文档被清空・换成别的文件了
	std::unique_ptr<CCodeBase> pcCodeBase(CCodeFactory::CreateCodeBase(eCharCode, 0));
	{
		// 先试一下能否转换
		CNativeW buffer = LTEXT("abcde");
		CMemory tmp;
		if (pcCodeBase->UnicodeToCode(buffer, &tmp) == RESULT_FAILURE) {
			return Result::Failed;
		}
	}
	try {
		CBinaryOutputStream out(path.c_str(), true);
		const CDocLine* pcDocLine = d.lines.GetDocLineTop();
		// 1行目
		{
			CMemory cmemOutputBuffer;
			CNativeW cstrSrc;
			CMemory cstrBomCheck;
			pcCodeBase->GetBom(&cstrBomCheck);
			if (bBom && 0 < cstrBomCheck.GetRawLength()) {
				// 第一行前加 BOM（只在这个编码有 BOM 时）
				CUnicode().GetBom(cstrSrc._GetMemory());
			}
			if (pcDocLine) {
				cstrSrc.AppendNativeData(pcDocLine->_GetDocLineDataWithEOL());
			}
			const EConvertResult e = pcCodeBase->UnicodeToCode(cstrSrc, &cmemOutputBuffer);
			if (e == RESULT_LOSESOME) nRetVal = RESULT_LOSESOME;
			if (e == RESULT_FAILURE) throw CError_FileWrite();
			out.Write(cmemOutputBuffer.GetRawPtr(), cmemOutputBuffer.GetRawLength());
			if (pcDocLine) pcDocLine = pcDocLine->GetNextLine();
		}
		CMemory cmemOutputBuffer;
		// 性能第 5 步：进度（原版 CWriteManager 的 NotifyProgress。写到一半不能停，返回值不用）
		ProgressTicker ticker(options.progress, ProgressPhase::Writing);
		const std::int64_t nLineCount = std::max<std::int64_t>(1, (Int)d.lines.GetLineCount());
		std::int64_t nLineNumber = 0;
		// 性能第 10 步：超过 backgroundAfterMs 还没写完时，剩下的行交给 options.background 在别的线程写
		const auto tStart = std::chrono::steady_clock::now();
		bool bHandOff = false;
		// 1.0.2：行の多い文書は、いくつかのスレッドで変換する（下の 1 行ずつの書き出しと同じバイト列）
		CParallelLineWriter writer(eCharCode, nLineCount);
		while (pcDocLine && writer.IsParallel()) {
			nLineNumber += writer.Write(pcDocLine, out, nRetVal);
			if (options.background && !d.backgroundSaveActive && pcDocLine
				&& std::chrono::milliseconds(options.backgroundAfterMs) <= std::chrono::steady_clock::now() - tStart) {
				bHandOff = true;
				break;
			}
			(void)ticker.TickNow([&] { return static_cast<int>(nLineNumber * 100 / nLineCount); });
		}
		while (pcDocLine && !bHandOff) {
			const EConvertResult e = pcCodeBase->UnicodeToCode(pcDocLine->_GetDocLineDataWithEOL(), &cmemOutputBuffer);
			if (e == RESULT_LOSESOME && nRetVal == RESULT_COMPLETE) nRetVal = RESULT_LOSESOME;
			if (e == RESULT_FAILURE) throw CError_FileWrite();
			out.Write(cmemOutputBuffer.GetRawPtr(), cmemOutputBuffer.GetRawLength());
			pcDocLine = pcDocLine->GetNextLine();
			++nLineNumber;
			// （この文書の書き出しを既に別のスレッドに渡している途中の、入れ子の保存は渡さない）
			if (options.background && !d.backgroundSaveActive && (nLineNumber & 0x3F) == 0
				&& std::chrono::milliseconds(options.backgroundAfterMs) <= std::chrono::steady_clock::now() - tStart) {
				bHandOff = true;
				break;
			}
			(void)ticker.Tick([&] { return static_cast<int>(nLineNumber * 100 / nLineCount); });
		}
		if (bHandOff && pcDocLine) {
			// 渡す関数と進み具合は共有して持つ：渡された側がコピーを後で（この関数が戻った後に）呼んでも、何もせずに済む
			const auto percent = std::make_shared<std::atomic<int>>(static_cast<int>(nLineNumber * 100 / nLineCount));
			const auto pWorkRan = std::make_shared<std::atomic<bool>>(false);
			bool bWriteFailed = false;
			// 做的事和上面的循环相同（同一个转换对象、同一个输出、同一个缓冲区，接着写）。
			// 这个函数的局部变量只在 backgroundWriting 为 true 的期间用（这个函数等到它变成 false 才往下走）
			const std::function<void()> writeRest = [&, percent] {
				try {
					while (pcDocLine && writer.IsParallel()) {
						nLineNumber += writer.Write(pcDocLine, out, nRetVal);
						percent->store(static_cast<int>(nLineNumber * 100 / nLineCount), std::memory_order_relaxed);
					}
					while (pcDocLine) {
						const EConvertResult e = pcCodeBase->UnicodeToCode(pcDocLine->_GetDocLineDataWithEOL(), &cmemOutputBuffer);
						if (e == RESULT_LOSESOME && nRetVal == RESULT_COMPLETE) nRetVal = RESULT_LOSESOME;
						if (e == RESULT_FAILURE) throw CError_FileWrite();
						out.Write(cmemOutputBuffer.GetRawPtr(), cmemOutputBuffer.GetRawLength());
						pcDocLine = pcDocLine->GetNextLine();
						++nLineNumber;
						if ((nLineNumber & 0x3FF) == 0) percent->store(static_cast<int>(nLineNumber * 100 / nLineCount), std::memory_order_relaxed);
					}
					FinishWriting(out);
					percent->store(100, std::memory_order_relaxed);
				}
				catch (const CError_FileOpen&) { bWriteFailed = true; }
				catch (const CError_FileWrite&) { bWriteFailed = true; }
				catch (const std::exception&) { bWriteFailed = true; }	// メモリー不足など。このスレッドから外へは投げられない
				// 知らせるのは鍵を持ったまま：待っている側（この関数）が先に進んで局部変数がなくなる前に、ここでの仕事を終える
				std::lock_guard<std::mutex> lock(d.backgroundWriteMutex);
				d.backgroundWriting = false;
				d.backgroundWriteDone.notify_all();
			};
			const std::function<void()>* const pWriteRest = &writeRest;
			const std::function<void()> work = [pWorkRan, pWriteRest] {
				if (pWorkRan->exchange(true)) return;	// 一回だけ（2 回目以降・この関数が戻った後の呼び出しは何もしない）
				(*pWriteRest)();
			};
			const std::function<int()> getPercent = [percent] { return percent->load(std::memory_order_relaxed); };
			{
				std::lock_guard<std::mutex> lock(d.backgroundWriteMutex);
				d.backgroundWriting = true;
			}
			d.changedDuringBackgroundWrite = false;
			d.backgroundSaveActive = true;
			const std::uint64_t nClearCount = d.clearCount;
			options.background(work, getPercent);
			work();	// 没有做就回来了：在这里做完（做过了・别的线程正在做时什么也不做）
			d.WaitForBackgroundWrite(false);	// 还没做完就回来了：等它做完
			d.backgroundSaveActive = false;
			bChangedWhileWriting = d.changedDuringBackgroundWrite;
			d.changedDuringBackgroundWrite = false;	// 失敗したときも残さない（次の保存に持ち越さない）
			bClearedWhileWriting = nClearCount != d.clearCount;
			if (bWriteFailed) throw CError_FileWrite();
		} else {
			FinishWriting(out);
		}
	}
	catch (const CError_FileOpen&) {
		return Result::Failed;
	}
	catch (const CError_FileWrite&) {
		return Result::Failed;
	}

	// 性能第 10 步：别的线程写的期间这个文档被清空・换成别的文件了（界面层不让，通常没有）：文件写完了（清空之前的内容），
	// 但现在的文档已经不是它：文件信息・修改标记都不碰，告诉调用方这次保存不算数
	if (bClearedWhileWriting) return Result::Failed;

	// CDocEditor::OnAfterSave：清除修改标记，告诉撤销缓冲当前位置是未修改的状态
	const bool bTypeChanged = (d.info.path != path) || d.movedSinceSave;
	d.movedSinceSave = false;
	d.info.path = path;
	d.info.encoding = eCharCode;
	d.info.bom = bBom;
	d.loadedEncoding = eCharCode;
	d.loadedBom = bBom;
	if (bTypeChanged && !d.typeLocked) {	// 一時適用中はそのまま（原版 SetDocumentType(…, false) は lock 中は何もしない。第 40 步）
		// 另存为：扩展名变了，类型别设置也跟着变（CEditDoc::OnChangeType → OnChangeSetting 重新排版）
		const std::int32_t oldType = d.info.typeIndex;
		d.ResetForType(path);
		if (d.info.typeIndex != oldType) {
			d.ResetWrap();
			d.DoLayout();
		}
	}
	// 性能第 10 步：别的线程写的期间文档被改了（界面层不让改，通常没有）：写出去的是改之前的内容，文档仍然是「已修改」
	if (bChangedWhileWriting) return FromConvertResult(nRetVal);
	d.modified = false;
	// CModifyManager::OnAfterSave：全部の行の変更の印を今の位置に（保存した後は変更行でない）
	CModifyVisitor().ResetAllModifyFlag(&d.lines, d.opeBuf.GetCurrentPointer());
	d.opeBuf.SetNoModified();
	return FromConvertResult(nRetVal);
}

Result Document::Save()
{
	if (m_impl->info.path.empty()) return Result::InvalidArgument;
	return SaveAs(Text(m_impl->info.path));
}

// 保存前的检查（与原版 CCodeChecker::OnCheckSave 相同，第 30 步）。注释是原版的

namespace {

//! CDocLineMgrが保持するデータに異なる改行コードが混在しているかどうか判定する（原版 CCodeChecker.cpp 的 _CheckSavingEolcode）
bool CheckSavingEolcode(const CDocLineMgr& pcDocLineMgr, CEol cEolType)
{
	bool bMix = false;
	if( cEolType.IsNone() ){	//改行コード変換なし
		CEol cEolCheck;	//比較対象EOL
		const CDocLine* pcDocLine = pcDocLineMgr.GetDocLineTop();
		if( pcDocLine ){
			cEolCheck = pcDocLine->GetEol();
		}
		while( pcDocLine ){
			CEol cEol = pcDocLine->GetEol();
			if( cEol != cEolCheck && cEol.IsValid() ){
				bMix = true;
				break;
			}
			pcDocLine = pcDocLine->GetNextLine();
		}
	}
	return bMix;
}

/*!
	CDocLineMgrが保持するデータを指定文字コードで安全に保存できるかどうか判定する（原版 CCodeChecker.cpp 的 _CheckSavingCharcode）。
	pcDocLine（nFirstLine 行目）から nCount 行だけを調べる
*/
EConvertResult CheckSavingCharcodeRange(const CDocLine* pcDocLine, int nFirstLine, int nCount, ECodeType eCodeType, CLogicPoint& point, CNativeW& wc)
{
	const bool bCodePageMode = IsValidCodeOrCPType(eCodeType) && !IsValidCodeType(eCodeType);
	std::unique_ptr<CCodeBase> pCodeBase(CCodeFactory::CreateCodeBase(eCodeType,0));
	CMemory cmemTmp;	// バッファを再利用
	CNativeW cmemTmp2;
	CLogicInt nLine = CLogicInt(nFirstLine);
	const CLogicInt nEndLine = CLogicInt(nFirstLine + nCount);
	while( pcDocLine && nLine < nEndLine ){
		// コード変換 pcDocLine -> cmemTmp
		EConvertResult e = CIoBridge::ImplToFile(
			pcDocLine->_GetDocLineDataWithEOL(),
			&cmemTmp,
			pCodeBase.get()
		);
		if( bCodePageMode ){
			// コードページはRESULT_LOSESOMEを返さないので、自分で文字列比較する
			CIoBridge::FileToImpl(
				cmemTmp,
				&cmemTmp2,
				pCodeBase.get(),
				0
			);
			const int nDocLineLen = (Int)pcDocLine->GetLengthWithEOL();
			const int nConvertLen = (Int)cmemTmp2.GetStringLength();
			const int nDataMinLen = t_min(nDocLineLen, nConvertLen);
			const WCHAR* p = pcDocLine->GetPtr();
			const WCHAR* r = cmemTmp2.GetStringPtr();
			int nPos = -1;
			for( int i = 0; i < nDataMinLen; i++ ){
				if( p[i] != r[i] ){
					nPos = i;
					break;
				}
			}
			if( nPos == -1 && nDocLineLen != nConvertLen ){
				nPos = nDataMinLen;
			}
			if( nPos != -1 ){
				point.y = nLine;
				point.x = CLogicInt(nPos);
				// 変換できなかった位置の1文字取得
				wc.SetString( p + nPos, (Int)CNativeW::GetSizeOfChar( p, nDocLineLen, nPos ) );
				return RESULT_LOSESOME;
			}
		}
		if(e!=RESULT_COMPLETE){
			if( e == RESULT_LOSESOME ){
				// 行内の位置を特定
				point.y = nLine;
				point.x = CLogicInt(-1);
				const WCHAR* pLine = pcDocLine->GetPtr();
				const CLogicInt nLineLen = pcDocLine->GetLengthWithEOL();
				CLogicInt chars = CNativeW::GetSizeOfChar( pLine, nLineLen, 0 );
				CLogicInt nPos = CLogicInt(0);
				CNativeW mem;
				while( 0 < chars ){
					mem.SetStringHoldBuffer( pLine + nPos, chars );
					EConvertResult e2 = CIoBridge::ImplToFile(
						mem,
						&cmemTmp,
						pCodeBase.get()
					);
					if( e2 == RESULT_LOSESOME ){
						point.x = nPos;
						wc = mem;
						break;
					}
					nPos += chars;
					chars = CNativeW::GetSizeOfChar( pLine, nLineLen, nPos );
				}
			}
			return e;
		}

		//次の行へ
		pcDocLine = pcDocLine->GetNextLine();
		nLine++;
	}
	return RESULT_COMPLETE;
}

//! 文書全体を調べる。行の多い文書は、行のまとまりに分けて、いくつかのスレッドで調べる（1 行ずつ前から調べたのと同じく、いちばん前の行の結果を返す）
EConvertResult CheckSavingCharcode(const CDocLineMgr& pcDocLineMgr, ECodeType eCodeType, CLogicPoint& point, CNativeW& wc)
{
	constexpr std::int64_t kParallelMinLines = 16 * 1024;	// これより行の少ない文書は、分けても速くならない
	const int nLines = pcDocLineMgr.GetLineCount();
	const int nThreads = ParallelThreads(nLines, kParallelMinLines);
	g_parallelRule.checkedBlocks = 0;
	if (nThreads < 2) {
		return CheckSavingCharcodeRange(pcDocLineMgr.GetDocLineTop(), 0, nLines, eCodeType, point, wc);
	}
	// まとまりごとの最初の行
	const int nBlockLines = std::clamp(nLines / (nThreads * 8), 1, 4096);
	std::vector<const CDocLine*> blocks;
	int nLine = 0;
	for (const CDocLine* p = pcDocLineMgr.GetDocLineTop(); p; p = p->GetNextLine(), ++nLine) {
		if (nLine % nBlockLines == 0) blocks.push_back(p);
	}
	const int nBlocks = static_cast<int>(blocks.size());
	g_parallelRule.checkedBlocks = nBlocks;

	std::atomic<int> nNext{ 0 };
	std::atomic<int> nFound{ nBlocks };	// 保存できない文字が見つかった、いちばん前のまとまり
	std::mutex foundMutex;
	EConvertResult result = RESULT_COMPLETE;
	RunParallel(nThreads, [&](bool) {
		for (int i; (i = nNext.fetch_add(1)) < nFound.load();) {	// 見つかった所より後ろは調べなくてよい（前のまとまりは、もう全部だれかが取っている）
			CLogicPoint ptFound;
			CNativeW cmemFound(LTEXT(""), 0);
			const EConvertResult e = CheckSavingCharcodeRange(blocks[i], i * nBlockLines, nBlockLines, eCodeType, ptFound, cmemFound);
			if (e == RESULT_COMPLETE) continue;
			std::lock_guard lock(foundMutex);
			if (nFound.load() <= i) continue;
			nFound = i;
			result = e;
			point = ptFound;
			wc = cmemFound;
		}
	});
	return result;
}

} // namespace

SaveCheck Document::CheckSave(const SaveOptions& options) const
{
	const auto& d = *m_impl;
	SaveCheck result;
	const ECodeType eCharCode = static_cast<ECodeType>(options.encoding.value_or(d.info.encoding));

	//改行コードが混在しているかどうか判定
	if (d.typeConfig.m_bChkEnterAtEnd) {
		result.eolMixed = CheckSavingEolcode(d.lines, CEol(static_cast<EEolType>(options.eol)));
	}

	//指定文字コードで安全に保存できるかどうか判定
	if (!IsValidCodeOrCPType(eCharCode)) return result;
	CLogicPoint point;
	CNativeW cmemChar(LTEXT(""), 0);
	if (CheckSavingCharcode(d.lines, eCharCode, point, cmemChar) == RESULT_LOSESOME) {
		result.lostSome = true;
		result.lostAt = { point.y, point.x };
		if (point.x != -1) {
			result.lostChar = Text(cmemChar.GetStringPtr(), cmemChar.GetStringLength());
			WCHAR szCharCode[32] = {};	// U+12ab or 1234abcd（原版是 12，异体字选择符的格式 "1234, U+E0100" 放不下，这里放大）
			CUnicode().UnicodeToHex(cmemChar.GetStringPtr(), cmemChar.GetStringLength(),
				szCharCode, &GetDllShareData().m_Common.m_sStatusbar);
			result.lostCharCode = Text(szCharCode);
		}
	}
	return result;
}

std::optional<RestoredView> Document::GetRestoredView() const { return m_impl->restoredView; }

void Document::AddToRecent(const Position& caret, std::int32_t viewTopLine)
{
	// 原版 CMruListener::_HoldBookmarks_And_AddToMRU（内容是 CEditDoc::GetEditInfo，ブックマーク也一起登记，第 44 步）
	AddToRecentWithMarks(caret, viewTopLine, GetBookmarkList());
}

void Document::AddToRecentWithMarks(const Position& caret, std::int32_t viewTopLine, const Text& marks)
{
	const auto& d = *m_impl;
	RecentFile file;
	file.path = d.info.path;
	file.encoding = d.info.encoding;
	file.caret = caret;
	file.viewTopLine = viewTopLine;
	file.typeId = d.typeConfig.m_id;
	file.marks = marks;
	AddRecentFile(file);
}

void Document::FileMoved(const Text& path, const Position& caret, std::int32_t viewTopLine, bool updateHistory)
{
	auto& d = *m_impl;
	if (path.empty() || d.info.path.empty() || path == d.info.path) return;
	const Text oldPath = d.info.path;
	d.info.path = path;
	d.movedSinceSave = true;
	if (!updateHistory || !IsStarted()) return;
	bool bFavorite = false;
	{
		CRecentFile cRecentFile;
		const int nOld = cRecentFile.FindItemByPath(oldPath.c_str());
		if (0 <= nOld) {
			bFavorite = cRecentFile.IsFavorite(nOld);
			cRecentFile.DeleteItem(nOld);
		}
		cRecentFile.Terminate();
		if (nOld < 0) return;
	}
	AddToRecent(caret, viewTopLine);
	if (bFavorite) {
		CRecentFile cRecentFile;
		const int nNew = cRecentFile.FindItemByPath(path.c_str());
		if (0 <= nNew) cRecentFile.SetFavorite(nNew, true);
		cRecentFile.UpdateView();
		cRecentFile.Terminate();
	}
}

const FileInfo& Document::GetFileInfo() const { return m_impl->info; }
bool Document::IsModified() const { return m_impl->modified; }

void Document::SetEncoding(Encoding encoding, bool bom)
{
	// Command_CHG_CHARSET：SetCodeSetChg( eCharSet, CCodeTypeName( eCharSet ).UseBom() & bBom )
	const auto eCharSet = static_cast<ECodeType>(encoding);
	if (!IsValidCodeOrCPType(eCharSet)) return;
	m_impl->info.encoding = encoding;
	m_impl->info.bom = CCodeTypeName(eCharSet).UseBom() && bom;
}

bool Document::IsEncodingChanged() const
{
	// CDocFile::IsChgCodeSet：新規ファイルでなく、文字コードセットか BOM が読み込み時と違う
	const auto& d = *m_impl;
	return !d.info.path.empty() && (d.info.encoding != d.loadedEncoding || d.info.bom != d.loadedBom);
}

// ----- 内容 -----

std::int32_t Document::LineCount() const { return m_impl->lines.GetLineCount(); }

Text Document::GetLine(std::int32_t line, bool withEol) const
{
	if (line < 0) return {};
	const CDocLine* p = m_impl->lines.GetLine(CLogicInt(line));
	if (!p) return {};
	return Text(p->GetPtr(), withEol ? p->GetLengthWithEOL() : p->GetLengthWithoutEOL());
}

std::uint64_t Document::ChangeCount() const
{
	return m_impl->changeCount;
}

std::int32_t Document::LineLength(std::int32_t line) const
{
	if (line < 0) return 0;
	const CDocLine* p = m_impl->lines.GetLine(CLogicInt(line));
	return p ? static_cast<std::int32_t>(p->GetLengthWithoutEOL()) : 0;
}

Eol Document::GetLineEol(std::int32_t line) const
{
	if (line < 0) return Eol::None;
	const CDocLine* p = m_impl->lines.GetLine(CLogicInt(line));
	if (!p) return Eol::None;
	return static_cast<Eol>(p->GetEol().GetType());
}

Text Document::GetText() const
{
	// 先算好长度一次申请：边加边长大的话，大文件时会留下好几份中途的内存（500 万行时多出 1 GB 以上）
	Text text;
	text.resize(static_cast<std::size_t>(TextLength()));
	CopyText(text.data(), text.size());
	return text;
}

std::size_t Document::CopyText(char16_t* dst, std::size_t capacity) const
{
	std::size_t written = 0;
	for (const CDocLine* p = m_impl->lines.GetDocLineTop(); p; p = p->GetNextLine()) {
		const auto n = static_cast<std::size_t>(p->GetLengthWithEOL());
		if (written + n > capacity) break;
		std::memcpy(dst + written, p->GetPtr(), n * sizeof(char16_t));
		written += n;
	}
	return written;
}

Text Document::GetText(const Range& range) const
{
	const auto& d = *m_impl;
	if (!d.IsValidPosition(range.from) || !d.IsValidPosition(range.to) || range.to < range.from) return {};
	Text text;
	for (int line = range.from.line; line <= range.to.line && line < d.lines.GetLineCount(); line++) {
		const CDocLine* p = d.lines.GetLine(CLogicInt(line));
		const int begin = (line == range.from.line) ? range.from.column : 0;
		const int end = (line == range.to.line) ? range.to.column : p->GetLengthWithEOL();
		text.append(p->GetPtr() + begin, end - begin);
	}
	return text;
}

// 性能第 5 步：以前这三个都是从第一行数到那一行（100 万行时每次打字要数好几遍）。
// 现在用行的块（CDocLineMgr 的 SDocLineBlock：每块的行数和字数）跳过去，结果相同

std::int64_t Document::TextLength() const
{
	return m_impl->lines.GetTextLength();
}

std::int64_t Document::OffsetOf(const Position& position) const
{
	if (position.line < 0) {
		// 和以前一样：没有这一行，数到最后
		return m_impl->lines.GetTextLength();
	}
	const CDocLine* p = nullptr;
	const std::int64_t offset = m_impl->lines.GetOffsetOfLine(CLogicInt(position.line), &p);
	if (!p) return offset;	// 超过最后一行：文档末尾
	return offset + std::clamp<std::int64_t>(position.column, 0, p->GetLengthWithoutEOL());
}

Position Document::PositionAtOffset(std::int64_t offset) const
{
	CLogicInt line(0);
	long long lineOffset = 0;
	const CDocLine* p = m_impl->lines.GetLineAtOffset(std::max<std::int64_t>(0, offset), &line, &lineOffset);
	if (!p) return EndPosition();
	const std::int64_t rest = std::max<std::int64_t>(0, offset) - lineOffset;
	const int body = p->GetLengthWithoutEOL();
	if (rest <= body) return Position{ static_cast<std::int32_t>(line), static_cast<std::int32_t>(rest) };
	return Position{ static_cast<std::int32_t>(line), body };
}

Position Document::EndPosition() const
{
	const auto& d = *m_impl;
	const int nLines = d.lines.GetLineCount();
	if (nLines == 0) return Position{};
	const CDocLine* pLast = d.lines.GetLine(CLogicInt(nLines - 1));
	if (pLast->GetEol().IsValid()) return Position{ nLines, 0 };
	return Position{ nLines - 1, pLast->GetLengthWithoutEOL() };
}

// ----- 编辑 -----

Result Document::Replace(const Range& range, const Text& text, Position* pNewEnd)
{
	auto& d = *m_impl;
	if (!d.IsValidPosition(range.from) || !d.IsValidPosition(range.to) || range.to < range.from) {
		return Result::InvalidArgument;
	}
	if (range.IsEmpty() && text.empty()) {
		if (pNewEnd) *pNewEnd = range.from;
		return Result::Ok;
	}
	const CLogicRange sRange(ToLogic(range.from), ToLogic(range.to));
	const CLogicPoint ptNew = d.ReplaceWithUndo(sRange, text.data(), static_cast<int>(text.size()));
	if (pNewEnd) *pNewEnd = FromLogic(ptNew);
	return Result::Ok;
}

Result Document::Insert(const Position& at, const Text& text, Position* pNewEnd)
{
	return Replace(Range{ at, at }, text, pNewEnd);
}

Result Document::Delete(const Range& range)
{
	return Replace(range, Text());
}

Position Document::AppendWithoutUndo(const Text& text)
{
	auto& d = *m_impl;
	const Position end = EndPosition();
	if (text.empty()) return end;
	const int opeSeq = d.opeBuf.GetNextSeq();
	COpeLineData insData;
	StringToOpeLineData(text.c_str(), static_cast<int>(text.size()), insData, opeSeq);
	const CLogicPoint at(CLogicInt(end.column), CLogicInt(end.line));
	const CLogicPoint ptNew = d.ReplaceRaw(CLogicRange(at, at), &insData, nullptr, opeSeq, nullptr);
	d.modified = true;
	return Position{ ptNew.GetY2(), ptNew.GetX2() };
}

void Document::SetUnmodified()
{
	auto& d = *m_impl;
	d.modified = false;
	d.opeBuf.SetNoModified();
	++d.changeCount;
}

void Document::BeginEdit()
{
	auto& d = *m_impl;
	if (d.editDepth++ == 0 && !d.pOpeBlk) {
		d.pOpeBlk = new COpeBlk();
	}
}

void Document::EndEdit()
{
	auto& d = *m_impl;
	if (d.editDepth <= 0) return;
	if (--d.editDepth == 0) {
		d.CommitBlock();
	}
}

int Document::EditDepth() const { return m_impl->editDepth; }

void Document::AppendMoveCaret(const Position& caret)
{
	auto& d = *m_impl;
	if (d.editDepth <= 0 || !d.pOpeBlk) return;
	d.pOpeBlk->AppendOpe(new CMoveCaretOpe(ToLogic(caret)));
}

void Document::SetUndoCaret(const Position& caret)
{
	m_impl->undoCaret = ToLogic(caret);
}

void Document::RecordCaretStep(const Position& caret)
{
	auto& d = *m_impl;
	const bool bOwnBlock = (d.pOpeBlk == nullptr);
	if (bOwnBlock) d.pOpeBlk = new COpeBlk();
	d.pOpeBlk->AppendOpe(new CMoveCaretOpe(ToLogic(caret)));
	if (bOwnBlock && d.editDepth <= 0) d.CommitBlock();
}

void Document::MarkModified()
{
	m_impl->modified = true;
}

void Document::InsertEmpty(const Position& at)
{
	auto& d = *m_impl;
	if (!d.IsValidPosition(at)) return;
	const CLogicPoint pt = ToLogic(at);
	d.ReplaceWithUndo(CLogicRange(pt, pt), nullptr, 0);
}

bool Document::CanUndo() const { return m_impl->opeBuf.IsEnableUndo(); }
bool Document::CanRedo() const { return m_impl->opeBuf.IsEnableRedo(); }
bool Document::HasOpenEdit() const { return m_impl->pOpeBlk && 0 < m_impl->pOpeBlk->GetNum(); }

Result Document::Undo(Position* pCaret)
{
	auto& d = *m_impl;
	if (0 < d.editDepth) return Result::InvalidArgument;	// 编辑还没结束
	bool bIsModified = false;
	COpeBlk* pcOpeBlk = d.opeBuf.DoUndo(&bIsModified);
	if (!pcOpeBlk) return Result::InvalidArgument;
	CLogicPoint ptCaret;
	// 1.0.2：すべて置換の取り消し等、置換が多いまとまりはレイアウトを最後に 1 回だけ作り直す
	Impl::BulkScope bulk(d, d.WantsBulkForUndo(pcOpeBlk->GetNum()));
	Impl::LayoutWork work;
	// Command_UNDO：从后面的操作开始撤销
	for (int i = pcOpeBlk->GetNum() - 1; i >= 0; i--) {
		COpe* pcOpe = pcOpeBlk->GetOpe(i);
		switch (pcOpe->GetCode()) {
		case OPE_REPLACE: {
			auto* pcReplaceOpe = static_cast<CReplaceOpe*>(pcOpe);
			const CLogicRange cSelectLogic(pcOpe->m_ptCaretPos_PHY_Before, pcOpe->m_ptCaretPos_PHY_After);
			if (!bulk.use && d.OutweighsWholeLayout(work, cSelectLogic)) bulk.Begin();
			d.ReplaceRaw(cSelectLogic, &pcReplaceOpe->m_pcmemDataDel, &pcReplaceOpe->m_pcmemDataIns,
						 pcReplaceOpe->m_nOrgInsSeq, &pcReplaceOpe->m_nOrgDelSeq);
			pcReplaceOpe->m_pcmemDataDel.clear();
			break;
		}
		default:
			// Mac 版核心库只记录 OPE_REPLACE（原版 2013 年以后的编辑也只记录 ReplaceOpe）
			break;
		}
		ptCaret = pcOpe->m_ptCaretPos_PHY_Before;
	}
	d.modified = bIsModified;
	if (pCaret) *pCaret = d.CaretPosition(ptCaret);
	return Result::Ok;
}

Result Document::Redo(Position* pCaret)
{
	auto& d = *m_impl;
	if (0 < d.editDepth) return Result::InvalidArgument;
	bool bIsModified = false;
	COpeBlk* pcOpeBlk = d.opeBuf.DoRedo(&bIsModified);
	if (!pcOpeBlk) return Result::InvalidArgument;
	CLogicPoint ptCaret;
	Impl::BulkScope bulk(d, d.WantsBulkForUndo(pcOpeBlk->GetNum()));	// 1.0.2
	Impl::LayoutWork work;
	// Command_REDO：从前面的操作开始重做
	for (int i = 0; i < pcOpeBlk->GetNum(); i++) {
		COpe* pcOpe = pcOpeBlk->GetOpe(i);
		switch (pcOpe->GetCode()) {
		case OPE_REPLACE: {
			auto* pcReplaceOpe = static_cast<CReplaceOpe*>(pcOpe);
			const CLogicRange cSelectLogic(pcOpe->m_ptCaretPos_PHY_Before, pcReplaceOpe->m_ptCaretPos_PHY_To);
			if (!bulk.use && d.OutweighsWholeLayout(work, cSelectLogic)) bulk.Begin();
			d.ReplaceRaw(cSelectLogic, &pcReplaceOpe->m_pcmemDataIns, &pcReplaceOpe->m_pcmemDataDel,
						 pcReplaceOpe->m_nOrgDelSeq, &pcReplaceOpe->m_nOrgInsSeq);
			pcReplaceOpe->m_pcmemDataIns.clear();
			break;
		}
		default:
			break;
		}
		ptCaret = pcOpe->m_ptCaretPos_PHY_After;
	}
	d.modified = bIsModified;
	if (pCaret) *pCaret = d.CaretPosition(ptCaret);
	return Result::Ok;
}

Eol Document::GetNewLineEol() const { return static_cast<Eol>(m_impl->newLineEol.GetType()); }

void Document::SetNewLineEol(Eol eol)
{
	// Command_CHGMOD_EOL：只接受有效的换行符
	if (CEol::IsValid(static_cast<EEolType>(eol))) {
		m_impl->newLineEol.SetType(static_cast<EEolType>(eol));
	}
}

// ----- 查找、替换 -----

SSearchOption ToSearchOption(const SearchOptions& o)
{
	return SSearchOption(o.regularExpression, o.matchCase, o.wholeWord);
}

std::optional<Range> Document::Find(const Text& pattern, const Position& from, SearchDirection direction, const SearchOptions& options)
{
	auto& d = *m_impl;
	d.lastSearchError.clear();
	d.lastSearchTimedOut = false;
	if (!d.IsValidPosition(from)) return std::nullopt;
	PreparedPattern prepared(pattern, options);
	if (!prepared.ok) {
		d.lastSearchError = prepared.error;
		return std::nullopt;
	}
	CLogicRange match;
	const ESearchDirection eDir = (direction == SearchDirection::Forward) ? SEARCH_FORWARD : SEARCH_BACKWARD;
	const CRegexTimeLimit limit;	// 1.0.2（卡死测试）
	const bool bFound = CSearchAgent(&d.lines).SearchWord(ToLogic(from), eDir, &match, prepared.pattern);
	d.lastSearchTimedOut = limit.IsTimedOut();
	if (!bFound || d.lastSearchTimedOut) {
		return std::nullopt;
	}
	return Range{ d.NormalizePosition(match.GetFrom()), d.NormalizePosition(match.GetTo()) };
}

std::vector<Range> Document::FindAll(const Text& pattern, const SearchOptions& options)
{
	auto& d = *m_impl;
	d.lastSearchError.clear();
	d.lastSearchTimedOut = false;
	std::vector<Range> result;
	PreparedPattern prepared(pattern, options);
	if (!prepared.ok) {
		d.lastSearchError = prepared.error;
		return result;
	}
	// 逐行从前往后找（与 CSearchAgent::SearchWord 相同，用 CLineMatchFinder）
	const CRegexTimeLimit limit;	// 1.0.2（卡死测试）
	const CLineMatchFinder finder(prepared.pattern, prepared.pattern.GetRegexp());
	int nLine = 0;
	for (const CDocLine* p = d.lines.GetDocLineTop(); p; p = p->GetNextLine(), nLine++) {
		const WCHAR* pLine = p->GetPtr();
		const int nLen = p->GetLengthWithEOL();
		int nStart = 0;
		while (nStart < nLen) {
			const auto m = finder.Find(pLine, nLen, nStart);
			if (!m) break;
			result.push_back(Range{ d.NormalizePosition(CLogicPoint(m->nIndex, nLine)),
									d.NormalizePosition(CLogicPoint(m->nIndex + m->nLength, nLine)) });
			nStart = CLineMatchFinder::GetNextStart(pLine, nLen, *m);
		}
	}
	d.lastSearchTimedOut = limit.IsTimedOut();
	return result;
}

std::int32_t Document::ReplaceAll(const Text& pattern, const Text& replacement, const SearchOptions& options)
{
	// 第 32 步：Command_REPLACE_ALL の移植（下の ReplaceAll）で、ファイル全体・選択文字の置換をする
	auto& d = *m_impl;
	d.lastSearchError.clear();
	if (pattern.empty()) {
		d.lastSearchError = u"empty pattern";
		return -1;
	}
	ReplaceOptions o;
	o.search = options;
	const ReplaceResult r = ReplaceAll(pattern, replacement, o, SearchView{});
	if (r.status == SearchStatus::InvalidPattern) {
		d.lastSearchError = r.error;
		return -1;
	}
	return r.count;
}

Text Document::GetLastSearchError() const { return m_impl->lastSearchError; }
bool Document::LastSearchTimedOut() const { return m_impl->lastSearchTimedOut; }

// ----- 命令 -----

bool Document::IsCommandSupported(FunctionCode code)
{
	switch (code) {
	case F_FILESAVE:
	case F_UNDO:
	case F_REDO:
	case F_CHGMOD_EOL_CRLF:
	case F_CHGMOD_EOL_LF:
	case F_CHGMOD_EOL_CR:
	case F_CHGMOD_EOL_NEL:
	case F_CHGMOD_EOL_PS:
	case F_CHGMOD_EOL_LS:
	case F_CHGMOD_INS:
		return true;
	default:
		return false;
	}
}

bool Document::IsCommandEnabled(FunctionCode code) const
{
	const auto& d = *m_impl;
	switch (code) {
	case F_FILESAVE:
		// IsFuncEnable：有修改时，或者设置了“无修改也覆盖保存”时
		if (d.info.path.empty()) return false;	// 无题文档要“另存为”（界面的步骤）
		return d.modified || GetDllShareData().m_Common.m_sFile.m_bEnableUnmodifiedOverwrite;
	case F_UNDO: return CanUndo();
	case F_REDO: return CanRedo();
	case F_CHGMOD_EOL_CRLF:
	case F_CHGMOD_EOL_LF:
	case F_CHGMOD_EOL_CR:
		return true;
	case F_CHGMOD_EOL_NEL:
	case F_CHGMOD_EOL_PS:
	case F_CHGMOD_EOL_LS:
		return ExtEolEnabled();
	case F_CHGMOD_INS:
		return true;
	default:
		return false;
	}
}

bool Document::IsCommandChecked(FunctionCode code) const
{
	// 原版 IsFuncChecked（func/Funccode.cpp）
	const EEolType eol = m_impl->newLineEol.GetType();
	const ECodeType eDocCode = static_cast<ECodeType>(m_impl->info.encoding);
	switch (code) {
	case F_FILE_REOPEN_SJIS:		return CODE_SJIS == eDocCode;
	case F_FILE_REOPEN_JIS:			return CODE_JIS == eDocCode;
	case F_FILE_REOPEN_EUC:			return CODE_EUC == eDocCode;
	case F_FILE_REOPEN_LATIN1:		return CODE_LATIN1 == eDocCode;
	case F_FILE_REOPEN_UNICODE:		return CODE_UNICODE == eDocCode;
	case F_FILE_REOPEN_UNICODEBE:	return CODE_UNICODEBE == eDocCode;
	case F_FILE_REOPEN_UTF8:		return CODE_UTF8 == eDocCode;
	case F_FILE_REOPEN_CESU8:		return CODE_CESU8 == eDocCode;
	case F_FILE_REOPEN_UTF7:		return CODE_UTF7 == eDocCode;
	case F_CHGMOD_EOL_CRLF: return eol == EEolType::cr_and_lf;
	case F_CHGMOD_EOL_LF:   return eol == EEolType::line_feed;
	case F_CHGMOD_EOL_CR:   return eol == EEolType::carriage_return;
	// NEL、PS、LS 在原版也不打勾
	case F_CHGMOD_INS:      return m_impl->insertMode;
	default:                return false;
	}
}

Result Document::ExecuteCommand(FunctionCode code)
{
	if (!IsCommandSupported(code)) return Result::NotSupported;
	switch (code) {
	case F_FILESAVE:        return Save();
	case F_UNDO:            return Undo();
	case F_REDO:            return Redo();
	case F_CHGMOD_EOL_CRLF: SetNewLineEol(Eol::CRLF); return Result::Ok;
	case F_CHGMOD_EOL_LF:   SetNewLineEol(Eol::LF); return Result::Ok;
	case F_CHGMOD_EOL_CR:   SetNewLineEol(Eol::CR); return Result::Ok;
	case F_CHGMOD_EOL_NEL:  SetNewLineEol(Eol::NEL); return Result::Ok;
	case F_CHGMOD_EOL_PS:   SetNewLineEol(Eol::ParagraphSeparator); return Result::Ok;
	case F_CHGMOD_EOL_LS:   SetNewLineEol(Eol::LineSeparator); return Result::Ok;
	case F_CHGMOD_INS:      SetInsertMode(!IsInsertMode()); return Result::Ok;	// Command_CHGMOD_INS
	default:                return Result::NotSupported;
	}
}

// ----- 排版（第 27 步） -----

ViewSettings Document::GetViewSettings() const
{
	const auto& d = *m_impl;
	const STypeConfig& t = d.typeConfig;
	ViewSettings v;
	v.wrapMethod = static_cast<WrapMethod>(d.wrapMethodCur);
	v.wrapColumns = static_cast<std::int32_t>(d.wrapColumnsCur);
	v.typeWrapColumns = static_cast<std::int32_t>(t.m_nMaxLineKetas);
	v.tabColumns = static_cast<std::int32_t>(d.layout.GetTabSpaceKetas());
	v.columnSpacing = t.m_nColumnSpace;
	v.lineSpacing = t.m_nLineSpace;
	v.showLineNumbers = t.m_ColorInfoArr[COLORIDX_GYOU].m_bDisp;
	v.lineNumberPerLogicalLine = t.m_bLineNumIsCRLF;
	v.lineTermType = t.m_nLineTermType;
	v.lineTermChar = static_cast<char16_t>(t.m_cLineTermChar);
	v.lineNumberMinDigits = t.m_nLineNumWidth;
	v.showTab = t.m_ColorInfoArr[COLORIDX_TAB].m_bDisp;
	v.commaIsSeparator = t.m_nTsvMode == TSV_MODE_CSV;
	v.tabMark = static_cast<TabMark>(t.m_bTabArrow);
	v.tabString = Text(t.m_szTabViewString.c_str());
	v.showSpace = t.m_ColorInfoArr[COLORIDX_SPACE].m_bDisp;
	v.showFullWidthSpace = t.m_ColorInfoArr[COLORIDX_ZENSPACE].m_bDisp;
	v.showEol = t.m_ColorInfoArr[COLORIDX_EOL].m_bDisp;
	v.showWrapMark = t.m_ColorInfoArr[COLORIDX_WRAP].m_bDisp;
	v.showEof = t.m_ColorInfoArr[COLORIDX_EOF].m_bDisp;
	v.hideHanging = t.m_bKinsokuHide;
	v.hangEol = t.m_bKinsokuRet;
	v.hangPunctuation = t.m_bKinsokuKuto;
	for (int k = 0; k < MAX_VERTLINES && t.m_nVertLineIdx[k] != 0; ++k) {
		v.verticalLines.push_back(static_cast<std::int32_t>((Int)t.m_nVertLineIdx[k]));
	}
	v.noteLineOffset = t.m_nNoteLineOffset;
	v.verticalLineOffset = GetDllShareData().m_Common.m_sWindow.m_nVertLineOffset;
	v.backgroundImagePath = Text(t.m_szBackImgPath.c_str());
	v.backgroundImagePosition = static_cast<std::int32_t>(t.m_backImgPos);
	v.backgroundImageRepeatX = t.m_backImgRepeatX;
	v.backgroundImageRepeatY = t.m_backImgRepeatY;
	v.backgroundImageScrollX = t.m_backImgScrollX;
	v.backgroundImageScrollY = t.m_backImgScrollY;
	v.backgroundImageOffsetX = t.m_backImgPosOffset.x;
	v.backgroundImageOffsetY = t.m_backImgPosOffset.y;
	v.backgroundImageOpacity = t.m_backImgOpacity;
	v.imeState = t.m_nImeState;
	v.useDocumentIcon = t.m_bUseDocumentIcon;
	return v;
}

bool Document::SetWrap(WrapMethod method, std::int32_t columns)
{
	return SetWrap(method, columns, nullptr);
}

bool Document::SetWrap(WrapMethod method, std::int32_t columns, const ProgressCallback& progress)
{
	auto& d = *m_impl;
	const int nMethod = static_cast<int>(method);
	if (nMethod < WRAP_NO_TEXT_WRAP || WRAP_WINDOW_WIDTH < nMethod) return false;
	// 折り返し桁数的范围（与 CEditWnd::ChangeLayoutParam、ViewColNumToWrapColNum 相同）
	const CKetaXInt nColumns(std::clamp<std::int32_t>(columns, MINLINEKETAS, MAXLINEKETAS));
	if (nMethod == d.wrapMethodCur && (nMethod == WRAP_NO_TEXT_WRAP || nColumns == d.wrapColumnsCur)) {
		return false;
	}
	const int nOldMethod = d.wrapMethodCur;
	const CKetaXInt nOldColumns = d.wrapColumnsCur;
	d.wrapMethodCur = nMethod;
	if (nMethod != WRAP_NO_TEXT_WRAP) d.wrapColumnsCur = nColumns;
	if (!progress) {
		d.DoLayout();
		return true;
	}
	const std::function<bool(int)> layoutProgress = [&](int percent) { return progress(ProgressPhase::Layout, percent); };
	if (d.DoLayout(&layoutProgress)) return true;
	// 取消了：恢复原来的再排一次（不能取消，进度照样通知）
	d.wrapMethodCur = nOldMethod;
	d.wrapColumnsCur = nOldColumns;
	const std::function<bool(int)> restoreProgress = [&](int percent) { (void)progress(ProgressPhase::Layout, percent); return true; };
	d.DoLayout(&restoreProgress);
	return false;
}

bool Document::ApplyTypeListChange()
{
	auto& d = *m_impl;
	const CTypeConfig type = CDocTypeManager().GetDocumentTypeOfId(d.typeConfig.m_id);
	if (type.IsValidType()) {
		// 原版 CDocType::SetDocumentTypeIdx：番号と名前だけ
		d.info.typeIndex = type.GetIndex();
		d.typeConfig.m_nIdx = type.GetIndex();
		if (const STypeConfigMini* mini = d.TypeMini()) d.info.typeName = Text(mini->m_szTypeName.c_str());
		return false;
	}
	// 削除された：ファイル名で決め直す（原版 PM_CHANGESETTING_ALL → OnChangeSetting）
	d.typeLocked = false;
	d.ResetForType(d.info.path);
	d.ResetWrap();
	d.DoLayout();
	return true;
}

bool Document::ChangeTypeTemporarily(std::int32_t typeIndex)
{
	// 原版 Command_CHANGETYPE：SetDocumentTypeIdx(id, true) → LockDocumentType → OnChangeType
	auto& d = *m_impl;
	const STypeConfigMini* mini = nullptr;
	if (!CDocTypeManager().GetTypeConfigMini(CTypeConfig(typeIndex), &mini)) return false;
	d.ResetForType(d.info.path, mini->m_id);
	d.typeLocked = true;
	d.ResetWrap();
	d.DoLayout();
	// 原版 CEditDoc::OnChangeType「新規で無変更ならデフォルト文字コードを適用する」（第 9 次全面测试 D85）
	SetEncodingWhenCreate(static_cast<Encoding>(mini->m_encoding.m_eDefaultCodetype));
	return true;
}

void Document::SetEncodingWhenCreate(Encoding encoding)
{
	// 原版 CEditWnd::SetDocumentTypeWhenCreate：タイプの既定と同じ文字コードなら BOM・改行コードも既定に、違えばその文字コードの既定の BOM と CRLF
	auto& d = *m_impl;
	const auto eCharSet = static_cast<ECodeType>(encoding);
	if (!d.info.path.empty() || d.modified || d.lines.GetLineCount() != 0 || !IsValidCodeOrCPType(eCharSet)) return;
	const STypeConfigMini* mini = d.TypeMini();
	d.info.encoding = encoding;
	d.info.bom = mini && eCharSet == mini->m_encoding.m_eDefaultCodetype ? mini->m_encoding.m_bDefaultBom : CCodeTypeName(eCharSet).IsBomDefOn();
	d.loadedEncoding = d.info.encoding;
	d.loadedBom = d.info.bom;
	d.ResetNewLineEol();
}

std::int32_t Document::WrapOverhang() const
{
	// CEditView::GetWrapOverhang：折り返し記号和ぶら下げ的宽度
	const STypeConfig& t = m_impl->typeConfig;
	const std::int32_t nCharWidth = CharWidth();
	std::int32_t nMargin = nCharWidth;	// 折り返し記号
	if (!t.m_bKinsokuHide) {
		if (t.m_bKinsokuRet) nMargin += nCharWidth;		// 改行ぶら下げ
		if (t.m_bKinsokuKuto) nMargin += nCharWidth * 2;	// 句読点ぶら下げ
	}
	return nMargin;
}

std::int32_t Document::WrapColumnsForWidth(std::int32_t width) const
{
	// CEditView::ViewColNumToWrapColNum：减去折り返し記号和ぶら下げ的宽度，少于 MINLINEKETAS 时按 MINLINEKETAS
	const std::int32_t nCharWidth = CharWidth();
	return std::max<std::int32_t>(MINLINEKETAS, (width - WrapOverhang()) / std::max<std::int32_t>(1, nCharWidth));
}

std::int32_t Document::RightEdgeForScrollBar(std::int32_t extraRight) const
{
	// 原版 CEditView::GetRightEdgeForScrollBar
	const auto& d = *m_impl;
	std::int32_t nWidth = static_cast<std::int32_t>(d.layout.GetMaxLineLayout()) + WrapOverhang();
	if (d.wrapMethodCur == WRAP_NO_TEXT_WRAP) {
		const std::int32_t nRightEdge = std::max(static_cast<std::int32_t>(d.layout.GetMaxTextWidth()), extraRight);
		nWidth = std::min(nRightEdge + CharWidth() * 3, nWidth);	// 右マージン分（3桁）
	}
	return nWidth;
}

void Document::Relayout()
{
	m_impl->DoLayout();
}

std::optional<TypeFont> Document::GetTypeFont() const
{
	// 原版 CEditWnd::GetLogfont・GetFontPointSize
	const STypeConfig& type = m_impl->typeConfig;
	if (!type.m_bUseTypeFont) return std::nullopt;
	return TypeFont{ Text(type.m_lf.lfFaceName), std::max(1, type.m_nPointSize), 600 <= type.m_lf.lfWeight, type.m_lf.lfItalic != 0 };
}

bool Document::SetOwnLayoutFont(const Text& faceName, std::int32_t size)
{
	auto& d = *m_impl;
	if (faceName.empty()) {
		if (!d.ownFont) return false;
		const auto old = std::move(d.ownFont);	// 使っている間なら、ここで共通のフォントに戻る
		d.ownFont.reset();
		return true;
	}
	const LOGFONT lf = MakeLayoutFont(faceName, size);
	const auto same = [&lf](const LOGFONT& other) {
		return lf.lfHeight == other.lfHeight && lf.lfPitchAndFamily == other.lfPitchAndFamily && 0 == wcscmp(lf.lfFaceName, other.lfFaceName);
	};
	if (d.ownFont && same(d.ownFont->lf)) return false;
	std::erase_if(g_ownFonts, [](const auto& weak) { return weak.expired(); });
	std::shared_ptr<OwnLayoutFont> font;
	for (const auto& weak : g_ownFonts) {
		if (const auto other = weak.lock(); other && same(other->lf)) font = other;
	}
	if (!font) {
		font = std::make_shared<OwnLayoutFont>(lf);
		g_ownFonts.push_back(font);
	}
	d.ownFont = std::move(font);
	UseLayoutFont();
	return true;
}

void Document::UseLayoutFont() const { ActivateLayoutFont(m_impl->ownFont.get()); }

bool Document::ApplyTypeSettingChange(std::int32_t typeIndex)
{
	// 原版 CEditWnd::OnChangeSetting（PM_CHANGESETTING_TYPE）：这个文档的类型，或按文件名决定的类型是改了的类型时
	auto& d = *m_impl;
	const Text& path = d.info.path;
	const int nTypeByPath = path.empty() ? 0 : CDocTypeManager().GetDocumentTypeOfPath(path.c_str()).GetIndex();
	if (d.info.typeIndex != typeIndex && nTypeByPath != typeIndex) return false;

	// 以下与 CEditDoc::OnChangeSetting 相同
	const STypeConfig old = d.typeConfig;
	// 折り返し方法的临时设置（原版 m_bTextWrapMethodCurTemp）：现在的与原来的类型别设置不同
	const bool bWrapTemp = d.wrapMethodCur != old.m_nTextWrapMethod
		|| (d.wrapMethodCur == WRAP_SETTING_WIDTH && d.wrapColumnsCur != old.m_nMaxLineKetas);
	// 文書種別：按文件名重新决定（CDocTypeManager::GetDocumentTypeOfPath）。一時適用中はそのタイプのまま（原版 SetDocumentType の lock）
	if (d.typeLocked && CDocTypeManager().GetDocumentTypeOfId(old.m_id).IsValidType()) {
		d.ResetForType(path, old.m_id);
	} else {
		d.typeLocked = false;
		d.ResetForType(path);
	}
	const STypeConfig& ref = d.typeConfig;
	bool bTemp = bWrapTemp && old.m_id == ref.m_id;	// 类型变了时解除临时设置
	// 折り返し方法的临时设置与类型别设置一致时解除（指定桁で折り返す 的桁数不同时保留）
	if (bTemp && d.wrapMethodCur == ref.m_nTextWrapMethod
		&& !(d.wrapMethodCur == WRAP_SETTING_WIDTH && d.wrapColumnsCur != ref.m_nMaxLineKetas)) {
		bTemp = false;
	}
	if (!bTemp) {
		d.wrapMethodCur = ref.m_nTextWrapMethod;
		// 指定桁で折り返す：类型别设置的桁数。右端で折り返す：暂时用现在的桁数（界面层按窗口宽度再设）
		if (d.wrapMethodCur == WRAP_SETTING_WIDTH) d.wrapColumnsCur = ref.m_nMaxLineKetas;
	}
	// 第 66 步：TAB 幅の一時設定（原版 m_bTabSpaceCurTemp）は同じタイプなら残す
	if (!(d.tabSpaceCurTemp && old.m_id == ref.m_id)) {
		d.tabSpaceCur = ref.m_nTabSpace;
		d.tabSpaceCurTemp = false;
	}
	d.DoLayout();
	return true;
}

std::int32_t Document::TabWidth() const
{
	return static_cast<std::int32_t>(m_impl->tabSpaceCur);
}

std::int32_t Document::ChangeTabWidth(std::int32_t columns)
{
	// 原版 CMacro::HandleFunction の F_CHGTABWIDTH：今の TAB 幅を返し、0 より大きく今と違えば一時的に変える
	auto& d = *m_impl;
	const std::int32_t nTab = static_cast<std::int32_t>(d.tabSpaceCur);
	if (0 < columns && nTab != columns) {
		d.tabSpaceCurTemp = true;
		// 第 70 步（差異表 15）：原版 v2.4.3 は 64 以上を受け付けず、TAB 幅はタイプ別設定の値に戻る（64・65・100 の後は 4）
		d.tabSpaceCur = CKetaXInt(columns < TABSPACE_MAX ? columns : static_cast<int>(d.typeConfig.m_nTabSpace));
		d.DoLayout();
		// 「折り返さない」の最大幅は DoLayout で算出済み
	}
	return nTab;
}

std::int32_t Document::LayoutLineCount() const
{
	return static_cast<std::int32_t>(m_impl->layout.GetLineCount());
}

LayoutLine Document::GetLayoutLine(std::int32_t line) const
{
	const CLayout* pLayout = m_impl->layout.SearchLineByLayoutY(CLayoutInt(line));
	if (line < 0 || !pLayout) return {};
	LayoutLine result;
	result.start = FromLogic(pLayout->GetLogicPos());
	result.length = pLayout->GetLengthWithoutEOL();
	result.eol = static_cast<Eol>(pLayout->GetLayoutEol().GetType());
	result.indent = static_cast<std::int32_t>(pLayout->GetIndent());
	return result;
}

std::vector<std::int32_t> Document::GetLayoutCharPositions(std::int32_t line) const
{
	const CLayout* pLayout = m_impl->layout.SearchLineByLayoutY(CLayoutInt(line));
	if (line < 0 || !pLayout) return { 0 };
	// 与 CEditView 的绘制相同，用 CMemoryIterator 一个字一个字地前进（包括 TAB 的展开、文字间隔）
	const int nLength = pLayout->GetLengthWithoutEOL();
	std::vector<std::int32_t> positions(nLength + 1, 0);
	CMemoryIterator it = m_impl->layout.CreateCMemoryIterator(pLayout);
	while (!it.end() && it.getIndex() < nLength) {
		it.scanNext();
		const int nIndex = it.getIndex();
		const std::int32_t x = static_cast<std::int32_t>(it.getColumn());
		for (int i = nIndex; i < nIndex + it.getIndexDelta() && i < nLength; i++) {
			positions[i] = x;	// 补充平面字符的后一半与前一半位置相同
		}
		it.addDelta();
	}
	positions[nLength] = static_cast<std::int32_t>(it.getColumn());
	return positions;
}

LayoutPosition Document::LogicToLayout(const Position& position) const
{
	CLayoutPoint ptLayout;
	m_impl->layout.LogicToLayout(ToLogic(position), &ptLayout);
	return LayoutPosition{ static_cast<std::int32_t>(ptLayout.GetY2()), static_cast<std::int32_t>(ptLayout.GetX2()) };
}

Position Document::LayoutToLogic(const LayoutPosition& position) const
{
	CLogicPoint ptLogic;
	m_impl->layout.LayoutToLogic(CLayoutPoint(CLayoutInt(position.x), CLayoutInt(position.line)), &ptLogic);
	return FromLogic(ptLogic);
}

LogicPositionEx Document::LayoutToLogicEx(const LayoutPosition& position) const
{
	CLogicPointEx ptLogic;
	m_impl->layout.LayoutToLogicEx(CLayoutPoint(CLayoutInt(position.x), CLayoutInt(position.line)), &ptLogic);
	return LogicPositionEx{ FromLogic(ptLogic), static_cast<std::int32_t>((Int)ptLogic.ext), static_cast<std::int32_t>((Int)ptLogic.haba) };
}

LayoutPosition Document::LogicToLayoutEx(const LogicPositionEx& position) const
{
	CLogicPointEx ptLogic;
	ptLogic.Set(CLogicInt(position.position.column), CLogicInt(position.position.line));
	ptLogic.ext = CLayoutInt(position.ext);
	ptLogic.haba = CLayoutXInt(std::max<std::int32_t>(1, position.haba));
	CLayoutPoint ptLayout;
	m_impl->layout.LogicToLayoutEx(ptLogic, &ptLayout);
	return LayoutPosition{ static_cast<std::int32_t>(ptLayout.GetY2()), static_cast<std::int32_t>(ptLayout.GetX2()) };
}

std::int32_t Document::CharWidth() const
{
	return static_cast<std::int32_t>(m_impl->layout.GetWidthPerKeta());
}

namespace {

//! 文字コードの16進表示（原版 CCaret::ShowCaretPosInfo・ShowCodeBox：失敗したら fallback で）
EConvertResult CaretCharToHex(ECodeType eCodeType, const WCHAR* pLine, int nLen, WCHAR* szDst, const CommonSetting_Statusbar* psStatusbar)
{
	std::unique_ptr<CCodeBase> pCode(CCodeFactory::CreateCodeBase(eCodeType, false));
	return pCode->UnicodeToHex(pLine, nLen, szDst, psStatusbar);
}

} // namespace

/*!
	pcLayout より前の、同じ論理行のレイアウト行の桁数の合計（原版 CCaret::ShowCaretPosInfo の「新レイアウト桁数を計算」）。
	前のレイアウト行が多いとき（長い行）は CaretColumnCache を使う。結果は毎回量り直すのと同じ
*/
int Document::Impl::CaretColumnsBefore(const CLayout* pcLayout, int nLayoutXDefault) const
{
	// 論理行の最初のレイアウト行まで戻る
	std::vector<const CLayout*> rows;
	for (const CLayout* p = pcLayout; p->GetPrevLayout() && p->GetLogicOffset() != 0;) {
		p = p->GetPrevLayout();
		rows.push_back(p);
	}
	const auto measure = [&](const CLayout* p) {
		return static_cast<int>(Int((LineIndexToColumn(layout, p, p->GetLengthWithoutEOL()) - p->GetIndent()) / nLayoutXDefault));
	};
	int nPosX = 0;
	if (rows.size() < CARET_COLUMN_CACHE_MIN_ROWS || !caretColumnCacheEnabled) {
		// 原版と同じ：1 行ずつ量る
		for (const CLayout* p : rows) nPosX += measure(p);
		return nPosX;
	}
	std::reverse(rows.begin(), rows.end());	// 先頭から
	const CDocLine* pDocLine = pcLayout->GetDocLineRef();
	const int nLine = static_cast<int>((Int)pcLayout->GetLogicLineNo());
	const std::u16string_view text(pDocLine->GetPtr(), static_cast<size_t>(pDocLine->GetLengthWithEOL()));
	auto& cache = caretColumnCache;
	// 覚えた文字と今の文字で、先頭から同じ部分の長さ
	size_t nSame = 0;
	const bool usable = cache.line == nLine && cache.epoch == layout.GetLayoutEpoch() && cache.layoutXDefault == nLayoutXDefault;
	if (usable) {
		const size_t n = std::min(cache.text.size(), text.size());
		nSame = static_cast<size_t>(std::mismatch(cache.text.begin(), cache.text.begin() + static_cast<std::ptrdiff_t>(n), text.begin()).first - cache.text.begin());
	}
	std::vector<CaretColumnCache::RowWidth> newRows;
	newRows.reserve(rows.size());
	bool sameSplit = usable;	// ここまでのレイアウト行の分け方が覚えたものと同じ
	for (size_t i = 0; i < rows.size(); i++) {
		const CLayout* p = rows[i];
		CaretColumnCache::RowWidth row{ static_cast<int>((Int)p->GetLogicOffset()), static_cast<int>((Int)p->GetLengthWithoutEOL()),
			static_cast<int>((Int)p->GetIndent()), 0 };
		sameSplit = sameSplit && i < cache.rows.size() && cache.rows[i].offset == row.offset
			&& cache.rows[i].length == row.length && cache.rows[i].indent == row.indent;
		// 幅は行の中の文字で決まる（次の文字を見る合字・異体字セレクタのために、変わった所から少し離れた行だけ使う）
		if (sameSplit && static_cast<size_t>(row.offset + row.length) + CARET_COLUMN_CACHE_MARGIN <= nSame) {
			row.columns = cache.rows[i].columns;
			caretColumnCacheHits++;
		} else {
			row.columns = measure(p);
		}
		nPosX += row.columns;
		newRows.push_back(row);
	}
	cache.line = nLine;
	cache.epoch = layout.GetLayoutEpoch();
	cache.layoutXDefault = nLayoutXDefault;
	// 文字を覚え直す（同じ部分はそのまま）
	if (cache.text.size() != text.size() || nSame < text.size()) {
		cache.text.resize(text.size());
		std::copy(text.begin() + static_cast<std::ptrdiff_t>(nSame), text.end(), cache.text.begin() + static_cast<std::ptrdiff_t>(nSame));
	}
	cache.rows = std::move(newRows);
	return nPosX;
}

CaretStatus Document::GetCaretStatus(const LayoutPosition& caret) const
{
	// 原版 CCaret::ShowCaretPosInfo（ステータスバーを表示しているとき）
	const auto& d = *m_impl;
	const CLayoutMgr* pLayoutMgr = &d.layout;
	const CLayoutPoint ptLayout(CLayoutInt(caret.x), CLayoutInt(caret.line));
	CLogicPoint ptLogic;
	pLayoutMgr->LayoutToLogic(ptLayout, &ptLogic);

	CaretStatus result;
	result.eolName = Text(d.newLineEol.GetName());

	// カーソル位置の文字列を取得
	const CLayout* pcLayout = nullptr;
	CLogicInt nLineLen;
	const WCHAR* pLine = pLayoutMgr->GetLineStr(ptLayout.GetY2(), &nLineLen, &pcLayout);

	// -- -- -- -- キャレット位置 -> ptCaret -- -- -- -- //
	const int nLayoutXDefault = std::max<int>(1, pLayoutMgr->GetWidthPerKeta());	// 原版 GetTextMetrics().GetLayoutXDefault()
	const bool bCaretHabaMode = GetDllShareData().m_Common.m_sStatusbar.m_bDispColByChar == 0;
	std::int32_t x = 0, y = 0;
	//行番号をロジック単位で表示
	if (d.typeConfig.m_bLineNumIsCRLF) {
		if (bCaretHabaMode) {
			y = ptLogic.y;
			if (pcLayout) {
				// 新レイアウト桁数を計算(1行のデータが長いと重い)
				const int nPosX = d.CaretColumnsBefore(pcLayout, nLayoutXDefault);
				x = nPosX + Int(ptLayout.GetX2() - pcLayout->GetIndent()) / nLayoutXDefault;
			}
			else {
				x = 0;
			}
		}
		else {
			x = ptLogic.x;
			y = ptLogic.y;
		}
	}
	//行番号をレイアウト単位で表示
	else {
		if (bCaretHabaMode) {
			// ルーラー基準
			x = Int(ptLayout.GetX2()) / nLayoutXDefault;
		}
		else {
			// 文字単位
			x = pcLayout ? ptLogic.x - Int(pcLayout->GetLogicOffset()) : ptLogic.x;
		}
		y = Int(ptLayout.GetY2());
	}
	//表示値が1から始まるように補正
	result.line = y + 1;
	result.column = x + 1;

	// -- -- -- -- キャレット位置の文字情報 -> szCaretChar -- -- -- -- //
	if (pLine && pcLayout) {
		// 指定された桁に対応する行のデータ内の位置を調べる
		const CLogicInt nIdx = ptLogic.GetX2() - pcLayout->GetLogicOffset();
		if (nIdx < nLineLen) {
			if (nIdx < nLineLen - (pcLayout->GetLayoutEol().GetLen() ? 1 : 0)) {
				//任意の文字コードからUnicodeへ変換する
				WCHAR szCaretChar[32] = {};
				const CommonSetting_Statusbar* psStatusbar = &GetDllShareData().m_Common.m_sStatusbar;
				if (CaretCharToHex(static_cast<ECodeType>(d.info.encoding), &pLine[nIdx], Int(nLineLen - nIdx), szCaretChar, psStatusbar) != RESULT_COMPLETE) {
					// うまくコードが取れなかった(Unicodeで表示)
					CaretCharToHex(CODE_UNICODE, &pLine[nIdx], Int(nLineLen - nIdx), szCaretChar, psStatusbar);
				}
				result.charCode = Text(szCaretChar);
			}
			else {
				result.charCode = Text(pcLayout->GetLayoutEol().GetName());
			}
		}
	}
	return result;
}

std::optional<CharCodes> Document::GetCharCodes(const LayoutPosition& caret) const
{
	// 原版 CEditWnd.cpp の ShowCodeBox
	const auto& d = *m_impl;
	const CLayoutMgr* pLayoutMgr = &d.layout;
	const CLayout* pcLayout = nullptr;
	CLogicInt nLineLen;
	const WCHAR* pLine = pLayoutMgr->GetLineStr(CLayoutInt(caret.line), &nLineLen, &pcLayout);
	if (!pLine || !pcLayout) return std::nullopt;
	// 指定された桁に対応する行のデータ内の位置を調べる（原版 LineColumnToIndex）
	CLogicPoint ptLogic;
	pLayoutMgr->LayoutToLogic(CLayoutPoint(CLayoutInt(caret.x), CLayoutInt(caret.line)), &ptLogic);
	const CLogicInt nIdx = ptLogic.GetX2() - pcLayout->GetLogicOffset();
	if (nIdx < 0 || nIdx >= nLineLen) return std::nullopt;
	if (nIdx >= nLineLen - (pcLayout->GetLayoutEol().GetLen() ? 1 : 0)) return std::nullopt;

	// 一時的に表示方法の設定を変更する
	CommonSetting_Statusbar sStatusbar{};
	sStatusbar.m_bDispUniInSjis = false;
	sStatusbar.m_bDispUniInJis = false;
	sStatusbar.m_bDispUniInEuc = false;
	sStatusbar.m_bDispUtf8Codepoint = false;
	sStatusbar.m_bDispSPCodepoint = false;

	CharCodes codes;
	const int nCharChars = CNativeW::GetSizeOfChar(pLine, nLineLen, nIdx);
	codes.character = Text(&pLine[nIdx], nCharChars);
	auto code = [&](ECodeType eCodeType) {
		WCHAR szCode[32] = {};
		if (CaretCharToHex(eCodeType, &pLine[nIdx], Int(nLineLen - nIdx), szCode, &sStatusbar) != RESULT_COMPLETE) {
			return Text(u"-");	// うまくコードが取れなかった
		}
		return Text(szCode);
	};
	codes.sjis = code(CODE_SJIS);
	codes.jis = code(CODE_JIS);
	codes.euc = code(CODE_EUC);
	codes.latin1 = code(CODE_LATIN1);
	codes.utf16 = code(CODE_UNICODE);
	codes.utf8 = code(CODE_UTF8);
	codes.cesu8 = code(CODE_CESU8);
	// コードポイント部（サロゲートペアも）
	sStatusbar.m_bDispSPCodepoint = true;
	codes.codePoint = code(CODE_UNICODE);
	return codes;
}

void Document::SetCaretColumnCacheEnabled(bool enabled)
{
	m_impl->caretColumnCacheEnabled = enabled;
	m_impl->caretColumnCache = {};
}

std::int32_t Document::CaretColumnCacheHits() const
{
	return m_impl->caretColumnCacheHits;
}

void SetLayoutSelfCheck(bool enabled)
{
	CLayoutMgr::s_bWidthSelfCheck = enabled;
}

LayoutSelfCheckResult LayoutSelfCheck()
{
	LayoutSelfCheckResult r;
	r.mismatches = CLayoutMgr::s_nWidthSelfCheckMismatch;
	r.fastScans = CLayoutMgr::s_nWidthFastScan;
	r.scannedLines = CLayoutMgr::s_nWidthFullScan;
	r.fallbacks = CLayoutMgr::s_nWidthFallback;
	return r;
}

bool Document::VerifyLayoutBlocks(std::int32_t* pBlockCount) const
{
	const auto& d = *m_impl;
	if (pBlockCount) *pBlockCount = d.layout.GetLayoutBlockCount();
	return d.layout.VerifyLayoutBlocks() && d.lines.VerifyBlocks();
}

std::int32_t Document::LayoutWidth() const
{
	const auto& d = *m_impl;
	if (d.wrapMethodCur == WRAP_NO_TEXT_WRAP) {
		return static_cast<std::int32_t>(d.layout.GetMaxTextWidth());
	}
	return static_cast<std::int32_t>(d.layout.GetMaxLineLayout());
}

// ---------------------------------------------------------------------------
// 颜色（第 28 步）
// ---------------------------------------------------------------------------

static_assert(static_cast<int>(ColorIndex::Text) == COLORIDX_TEXT);
static_assert(static_cast<int>(ColorIndex::Caret) == COLORIDX_CARET);
static_assert(static_cast<int>(ColorIndex::CaretIme) == COLORIDX_CARET_IME);
static_assert(static_cast<int>(ColorIndex::CaretLineBackground) == COLORIDX_CARETLINEBG);
static_assert(static_cast<int>(ColorIndex::CaretLineUnderline) == COLORIDX_UNDERLINE);
static_assert(static_cast<int>(ColorIndex::CursorColumnLine) == COLORIDX_CURSORVLINE);
static_assert(static_cast<int>(ColorIndex::LineNumber) == COLORIDX_GYOU);
static_assert(static_cast<int>(ColorIndex::LineNumberModified) == COLORIDX_GYOU_MOD);
static_assert(static_cast<int>(ColorIndex::EvenLineBackground) == COLORIDX_EVENLINEBG);
static_assert(static_cast<int>(ColorIndex::Tab) == COLORIDX_TAB);
static_assert(static_cast<int>(ColorIndex::FullWidthSpace) == COLORIDX_ZENSPACE);
static_assert(static_cast<int>(ColorIndex::Eol) == COLORIDX_EOL);
static_assert(static_cast<int>(ColorIndex::WrapMark) == COLORIDX_WRAP);
static_assert(static_cast<int>(ColorIndex::Eof) == COLORIDX_EOF);
static_assert(static_cast<int>(ColorIndex::Select) == COLORIDX_SELECT);
static_assert(static_cast<int>(ColorIndex::Search) == COLORIDX_SEARCH && static_cast<int>(ColorIndex::Search5) == COLORIDX_SEARCH5);

namespace {

//! COLORREF（0x00BBGGRR）→ 0xRRGGBB
std::uint32_t ToRgb(COLORREF c)
{
	const auto v = static_cast<std::uint32_t>(c);
	return ((v & 0xFFu) << 16) | (v & 0xFF00u) | ((v >> 16) & 0xFFu);
}

} // namespace

ColorSetting Document::GetColor(ColorIndex index) const
{
	const int i = static_cast<int>(index);
	if (i < 0 || COLORIDX_LAST <= i) return {};
	const ColorInfo& info = m_impl->typeConfig.m_ColorInfoArr[i];
	ColorSetting c;
	c.display = info.m_bDisp;
	c.bold = info.m_sFontAttr.m_bBoldFont;
	c.underline = info.m_sFontAttr.m_bUnderLine;
	c.text = ToRgb(info.m_sColorAttr.m_cTEXT);
	c.back = ToRgb(info.m_sColorAttr.m_cBACK);
	return c;
}

bool Document::IsLineModified(std::int32_t line) const
{
	const auto& d = *m_impl;
	// 原版 CTextDrawer::DispLineNumber：文档没有修改时一律不算
	if (!d.modified) return false;
	const CDocLine* pDocLine = d.lines.GetLine(CLogicInt(line));
	if (pDocLine == nullptr) return false;
	return CModifyVisitor().IsLineModified(pDocLine, d.opeBuf.GetNoModifiedSeq());
}

} // namespace sakura::core
