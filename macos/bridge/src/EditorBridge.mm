/*! @file
	@brief 核心库的 Objective-C 接口（计划第 24 步）的实现

	只是把 sakura::core（macos/core/include/sakura_core/SakuraCore.h）的调用换成 Objective-C：
	NSString 和 std::u16string 都是 UTF-16，逐个 UTF-16 单位复制，不做编码转换。

	另外，排版用的文字宽度在这里用 Core Text 测量（第 27 步，原版用 GDI 的 GetTextExtentPoint32）。
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#import "EditorBridge.h"
#import <CoreText/CoreText.h>

#include "sakura_core/SakuraCore.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <iterator>
#include <map>
#include <memory>
#include <mutex>
#include <set>
#include <string>
#include <tuple>
#include <string_view>
#include <thread>
#include <type_traits>
#include <unordered_set>
#include <vector>
#include <CommonCrypto/CommonDigest.h>
#include <pthread.h>

namespace core = sakura::core;

// 公开的数值与核心库相同
static_assert(static_cast<NSInteger>(ECResultSuccess) == static_cast<NSInteger>(core::Result::Ok));
static_assert(static_cast<NSInteger>(ECResultLostSome) == static_cast<NSInteger>(core::Result::LostSome));
static_assert(static_cast<NSInteger>(ECResultFailed) == static_cast<NSInteger>(core::Result::Failed));
static_assert(static_cast<NSInteger>(ECMigemoStatusReady) == static_cast<NSInteger>(core::MigemoStatus::Ready));
static_assert(static_cast<NSInteger>(ECDiffResultMarked) == static_cast<NSInteger>(core::Document::DiffResult::Marked));
static_assert(static_cast<NSInteger>(ECDiffResultNoDiff) == static_cast<NSInteger>(core::Document::DiffResult::NoDiff));
static_assert(static_cast<NSInteger>(ECDiffResultBinary) == static_cast<NSInteger>(core::Document::DiffResult::Binary));
static_assert(static_cast<NSInteger>(ECMigemoStatusNoLibrary) == static_cast<NSInteger>(core::MigemoStatus::NoLibrary));
static_assert(static_cast<NSInteger>(ECMigemoStatusNoDictionary) == static_cast<NSInteger>(core::MigemoStatus::NoDictionary));
static_assert(static_cast<NSInteger>(ECResultInvalidArgument) == static_cast<NSInteger>(core::Result::InvalidArgument));
static_assert(static_cast<NSInteger>(ECResultNotFound) == static_cast<NSInteger>(core::Result::NotFound));
static_assert(static_cast<NSInteger>(ECResultNotSupported) == static_cast<NSInteger>(core::Result::NotSupported));
static_assert(static_cast<NSInteger>(ECResultLineTooLong) == static_cast<NSInteger>(core::Result::LineTooLong));
static_assert(static_cast<NSInteger>(ECSearchStatusTimedOut) == static_cast<NSInteger>(core::SearchStatus::TimedOut));
static_assert(ECEolCRLF == static_cast<NSInteger>(core::Eol::CRLF) && ECEolLF == static_cast<NSInteger>(core::Eol::LF));
static_assert(ECEolCR == static_cast<NSInteger>(core::Eol::CR) && ECEolNEL == static_cast<NSInteger>(core::Eol::NEL));
static_assert(ECEolLineSeparator == static_cast<NSInteger>(core::Eol::LineSeparator));
static_assert(ECEolParagraphSeparator == static_cast<NSInteger>(core::Eol::ParagraphSeparator));
static_assert(ECColorIndexSearch5 == static_cast<NSInteger>(core::ColorIndex::Search5));
static_assert(ECColorIndexComment == static_cast<NSInteger>(core::ColorIndex::Comment));		// 第 33 步
static_assert(ECColorIndexKeyword1 == static_cast<NSInteger>(core::ColorIndex::Keyword1));
static_assert(ECColorIndexRegex1 == static_cast<NSInteger>(core::ColorIndex::Regex1));
static_assert(ECColorIndexPageView == static_cast<NSInteger>(core::ColorIndex::PageView));
static_assert(ECEncodingSJIS == core::encoding::SJIS && ECEncodingUTF8 == core::encoding::UTF8);
static_assert(ECEncodingUTF16LE == core::encoding::UTF16LE && ECEncodingUTF16BE == core::encoding::UTF16BE);
static_assert(ECEncodingUTF32LE == core::encoding::UTF32LE && ECEncodingAutoDetect == core::encoding::AutoDetect);
static_assert(ECCommandFileSave == core::command::FileSave && ECCommandUndo == core::command::Undo);
static_assert(ECCommandRedo == core::command::Redo && ECCommandNewLineCRLF == core::command::NewLineCRLF);
static_assert(ECCommandNewLineLF == core::command::NewLineLF && ECCommandNewLineCR == core::command::NewLineCR);
static_assert(sizeof(unichar) == sizeof(char16_t), "NSString 和核心库都是 UTF-16");
static_assert(ECWrapMethodNone == static_cast<NSInteger>(core::WrapMethod::None));
static_assert(ECWrapMethodSettingWidth == static_cast<NSInteger>(core::WrapMethod::SettingWidth));
static_assert(ECWrapMethodWindowWidth == static_cast<NSInteger>(core::WrapMethod::WindowWidth));
static_assert(ECTabMarkString == static_cast<NSInteger>(core::TabMark::String));
static_assert(ECTabMarkShortArrow == static_cast<NSInteger>(core::TabMark::ShortArrow));
static_assert(ECTabMarkLongArrow == static_cast<NSInteger>(core::TabMark::LongArrow));
static_assert(ECColorIndexText == static_cast<NSInteger>(core::ColorIndex::Text));
static_assert(ECColorIndexLineNumber == static_cast<NSInteger>(core::ColorIndex::LineNumber));
static_assert(ECColorIndexEof == static_cast<NSInteger>(core::ColorIndex::Eof));
static_assert(ECColorIndexSelect == static_cast<NSInteger>(core::ColorIndex::Select));
static_assert(ECIndentKindNone == static_cast<NSInteger>(core::IndentKind::None));
static_assert(ECIndentKindTab == static_cast<NSInteger>(core::IndentKind::Tab));
static_assert(ECIndentKindSpace == static_cast<NSInteger>(core::IndentKind::Space));

namespace {

core::Text ToText(NSString *s)
{
	core::Text t;
	if (!s) return t;
	t.resize(s.length);
	[s getCharacters:reinterpret_cast<unichar *>(t.data()) range:NSMakeRange(0, s.length)];
	return t;
}

// 第 70 步（差異表 51）：/private/var・/private/tmp・/private/etc の文書は /var 等のパスで持つ（Finder・NSTemporaryDirectory と同じ。
// 開き方で /var と /private/var が混ざると「最近使ったファイル・フォルダー」に同じものが 2 つ並ぶ）
NSString *DocumentPath(NSString *path)
{
	for (NSString *top in @[ @"/private/var/", @"/private/tmp/", @"/private/etc/" ]) {
		if ([path hasPrefix:top]) return [path substringFromIndex:8];	// "/private" を外す
	}
	return path;
}

NSString *ToNSString(const core::Text& t)
{
	return [NSString stringWithCharacters:reinterpret_cast<const unichar *>(t.data()) length:t.size()];
}

core::Position ToCore(ECPosition p)
{
	return core::Position{ static_cast<std::int32_t>(p.line), static_cast<std::int32_t>(p.column) };
}

ECPosition FromCore(const core::Position& p)
{
	return ECPosition{ p.line, p.column };
}

core::Range ToCore(ECRange r)
{
	return core::Range{ ToCore(r.from), ToCore(r.to) };
}

ECRange FromCore(const core::Range& r)
{
	return ECRange{ FromCore(r.from), FromCore(r.to) };
}

ECResult FromCore(core::Result r)
{
	return static_cast<ECResult>(r);
}

core::SearchOptions ToCore(ECSearchOptions o)
{
	core::SearchOptions so;
	so.regularExpression = (o & ECSearchOptionsRegularExpression) != 0;
	so.matchCase = (o & ECSearchOptionsMatchCase) != 0;
	so.wholeWord = (o & ECSearchOptionsWholeWord) != 0;
	return so;
}

ECSearchOptions FromCore(const core::SearchOptions& o)
{
	ECSearchOptions r = 0;
	if (o.regularExpression) r |= ECSearchOptionsRegularExpression;
	if (o.matchCase) r |= ECSearchOptionsMatchCase;
	if (o.wholeWord) r |= ECSearchOptionsWholeWord;
	return r;
}

//! 第 32 步：查找命令的光标和选择
core::SearchView ToCore(const ECSearchView& v)
{
	core::SearchView r;
	r.caret = ToCore(v.caret);
	if (v.hasSelection) r.selection = ToCore(v.selection);
	return r;
}

ECSearchView FromCore(const core::SearchView& v)
{
	ECSearchView r{};
	r.caret = FromCore(v.caret);
	r.hasSelection = v.selection.has_value();
	r.selection = v.selection ? FromCore(*v.selection) : ECRange{ r.caret, r.caret };
	return r;
}

core::ReplaceOptions ToCore(const ECReplaceOptions& o)
{
	core::ReplaceOptions r;
	r.search = ToCore(o.search);
	if (ECReplaceTargetSelection <= o.target && o.target <= ECReplaceTargetDeleteLine) {
		r.target = static_cast<core::ReplaceTarget>(o.target);
	}
	r.paste = o.paste;
	r.searchAll = o.searchAll;
	r.consecutiveAll = o.consecutiveAll;
	r.selectedArea = o.selectedArea;
	return r;
}

//! 超出 int32 的值（Swift 的 Int 是 64 位）当作无效的位置
bool FitsInt32(NSInteger v)
{
	return INT32_MIN <= v && v <= INT32_MAX;
}

bool FitsInt32(ECRange r)
{
	return FitsInt32(r.from.line) && FitsInt32(r.from.column) && FitsInt32(r.to.line) && FitsInt32(r.to.column);
}

// ----- Core Text 的文字宽度（第 27 步） -----

//! 最近用的字体。排版可能在多个线程里进行（大文件），用锁保护
std::mutex g_fontMutex;
CTFontRef g_font = nullptr;
std::u16string g_fontFace;
std::int32_t g_fontSize = 0;

//! 字体名和大小对应的 CTFont（调用方 CFRelease）
/*!
	名前のフォント。PostScript 名・フルネームのほか、ファミリー名（印刷の「Hiragino Mincho ProN」など。第 47 步）でも探す。
	CTFontCreateWithName は見つからないとき別のフォントを返すので、名前が合わないときはファミリー名で作り直す
*/
CTFontRef CreateFontByName(CFStringRef name, CGFloat size)
{
	CTFontRef font = CTFontCreateWithName(name, size, nullptr);
	auto matches = [&](CFStringRef attribute) {
		CFStringRef value = static_cast<CFStringRef>(CTFontCopyAttribute(font, attribute));
		const bool same = value && CFStringCompare(value, name, kCFCompareCaseInsensitive) == kCFCompareEqualTo;
		if (value) CFRelease(value);
		return same;
	};
	if (matches(kCTFontNameAttribute) || matches(kCTFontDisplayNameAttribute) || matches(kCTFontFamilyNameAttribute)) {
		return font;
	}
	const void* keys[] = { kCTFontFamilyNameAttribute };
	const void* values[] = { name };
	CFDictionaryRef attributes = CFDictionaryCreate(nullptr, keys, values, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
	CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithAttributes(attributes);
	CFRelease(attributes);
	// ファミリーにあるとき（mandatory 属性で照合）だけ使う。ないときは初めのまま（Core Text の代わりのフォント）
	CFSetRef mandatory = CFSetCreate(nullptr, keys, 1, &kCFTypeSetCallBacks);
	CTFontDescriptorRef matched = CTFontDescriptorCreateMatchingFontDescriptor(descriptor, mandatory);
	CFRelease(mandatory);
	CFRelease(descriptor);
	if (matched) {
		CFRelease(font);
		font = CTFontCreateWithFontDescriptor(matched, size, nullptr);
		CFRelease(matched);
	}
	return font;
}

CTFontRef CopyFont(const char16_t* faceName, std::int32_t size)
{
	std::lock_guard lock(g_fontMutex);
	if (!g_font || g_fontFace != faceName || g_fontSize != size) {
		if (g_font) CFRelease(g_font);
		g_fontFace = faceName;
		g_fontSize = size;
		CFStringRef name = CFStringCreateWithCharacters(nullptr, reinterpret_cast<const UniChar *>(g_fontFace.data()), static_cast<CFIndex>(g_fontFace.size()));
		g_font = CreateFontByName(name, size);
		CFRelease(name);
	}
	return static_cast<CTFontRef>(CFRetain(g_font));
}

//! sakura.ini に書く内容が変わったとき（第 8 次全面测试 D4）：App が登録した block（+setSettingsChangeHandler:）
static void (^g_settingsChangeHandler)(void) = nil;

//! 履歴・設定を変えたあとに呼ぶ
void SettingsChanged()
{
	if (void (^handler)(void) = g_settingsChangeHandler) handler();
}

//! 変えた結果が changed（本当に変わった）のときだけ知らせて、結果をそのまま返す
BOOL SettingsChangedIf(bool changed)
{
	if (changed) SettingsChanged();
	return changed ? YES : NO;
}

//! 核心库的消息框（第 58 步）：App 登记的 block（+setMessageBoxHandler:）
static NSInteger (^g_messageBoxHandler)(NSString *, NSString *, NSUInteger) = nil;

std::int32_t ShowMessageWithHandler(const char16_t* text, const char16_t* caption, std::uint32_t type)
{
	NSInteger (^handler)(NSString *, NSString *, NSUInteger) = g_messageBoxHandler;
	if (!handler) return 1;	// IDOK（登记被取消的瞬间）
	auto str = [](const char16_t* p) {
		return p ? ToNSString(core::Text(p)) : @"";
	};
	return static_cast<std::int32_t>(handler(str(text), str(caption), type));
}

/*!
	原版の既定のフォント「ＭＳ ゴシック」で表示したときの字の桁数（0〜2。幅 0 の書式文字は 0）。
	第 76 步：ＭＳ ゴシックにない BMP の字も、Windows が代わりのフォントで描いた幅の桁数が入っている。表にない字（私用領域等）は -1。
	表は Windows で測った結果から作る（macos/tools/charwidth/make_table.py。CI の charwidth-windows で確認）
*/
struct MSGothicWidthRange { char16_t first; char16_t last; std::uint8_t cells; };
constexpr MSGothicWidthRange kMSGothicWidths[] = {
#include "MSGothicFullWidth.inc"
};

int MSGothicCells(char16_t c)
{
	const auto it = std::upper_bound(std::begin(kMSGothicWidths), std::end(kMSGothicWidths), c,
		[](char16_t value, const MSGothicWidthRange& range) { return value < range.first; });
	if (it == std::begin(kMSGothicWidths)) return -1;
	const auto& range = *std::prev(it);
	return c <= range.last ? range.cells : -1;
}

/*!
	原版のＭＳ ゴシックの代わりの字体（App 同梱の更紗黒体）か。
	这个字体里有的字（罫線、×°±、ギリシャ・キリル文字、“”‘’、∀∈≠ など）的字形是半角，ＭＳ ゴシック里是全角：
	测宽度时按ＭＳ ゴシック的桁数算，Windows 上做的文件的表和桁对齐（2026-12-01，shin 决定）。
	别的字体（用户选的 Menlo 等）照实际的宽度，与原版换字体时相同
*/
bool EmulatesMSGothic(const char16_t* faceName)
{
	return faceName && std::u16string_view(faceName).starts_with(u"Sarasa-Mono-");
}

bool LearnMissingCharacters(CTLineRef line, CFAttributedStringRef attributed);

//! TypographicWidth の回数（EditorCore.measuredTextCount）
std::atomic<NSInteger> g_measuredTextCount{ 0 };

/*!
	Core Text で測った幅（点）。このフォントにない字（Menlo の漢字など）は、Core Text がほかのフォント（Hiragino など）に
	替えて測る（描くときと同じ）
*/
double TypographicWidth(const char16_t* faceName, std::int32_t size, const char16_t* text, std::size_t length)
{
	g_measuredTextCount.fetch_add(1, std::memory_order_relaxed);
	CTFontRef font = CopyFont(faceName, size);
	CFStringRef string = CFStringCreateWithCharactersNoCopy(nullptr, reinterpret_cast<const UniChar *>(text), static_cast<CFIndex>(length), kCFAllocatorNull);
	// 连字不用（绘制时也关掉。更纱黑体的 == -> 等。2026-12-01）
	int zero = 0;
	CFNumberRef noLigature = CFNumberCreate(nullptr, kCFNumberIntType, &zero);
	const void* keys[] = { kCTFontAttributeName, kCTLigatureAttributeName };
	const void* values[] = { font, noLigature };
	CFDictionaryRef attributes = CFDictionaryCreate(nullptr, keys, values, 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
	CFRelease(noLigature);
	CFAttributedStringRef attributed = CFAttributedStringCreate(nullptr, string, attributes);
	CTLineRef line = CTLineCreateWithAttributedString(attributed);
	const double width = CTLineGetTypographicBounds(line, nullptr, nullptr, nullptr);
	LearnMissingCharacters(line, attributed);
	CFRelease(line);
	CFRelease(attributed);
	CFRelease(attributes);
	CFRelease(string);
	CFRelease(font);
	return width;
}

/*!
	Core Text が使うフォントのファイル：使えるフォントの一覧（隠しフォント・App が登録したものも）と、一覧に出ない macOS のフォント。
	楔形文字・ヒエログリフ・ジャワ文字などの Noto Sans は、代わりのフォントとしてだけ使われ、一覧に出ない（macOS 27 で約 160 個）
*/
NSArray<NSURL *>* FontURLs()
{
	NSArray<NSURL *>* listed = CFBridgingRelease(CTFontManagerCopyAvailableFontURLs()) ?: @[];
	NSMutableSet<NSString *>* paths = [NSMutableSet setWithCapacity:listed.count];
	for (NSURL* url in listed) [paths addObject:url.URLByStandardizingPath.path ?: @""];
	NSMutableArray<NSURL *>* urls = [listed mutableCopy];
	NSURL* system = [NSURL fileURLWithPath:@"/System/Library/Fonts" isDirectory:YES];
	for (NSURL* url in [NSFileManager.defaultManager enumeratorAtURL:system includingPropertiesForKeys:nil options:0 errorHandler:nil]) {
		if ([@[ @"ttf", @"ttc", @"otf", @"otc" ] containsObject:url.pathExtension.lowercaseString]
			&& ![paths containsObject:url.URLByStandardizingPath.path ?: @""]) [urls addObject:url];
	}
	return urls;
}

/*!
	どれかのフォントにある字（使う側が CFRelease）。
	字の一覧を取り出すのに 1 つ平均 1 ms（漢字のフォントは 40 ms）かかるので、文字と字形の対応表（cmap）が同じ分は 1 回だけにする：
	可変フォントの太さなどの違い（SFNS.ttf は 369 個）、1 つずつ一覧に出る同じファイルの中の書体など。macOS 27 の 2,773 個のうち、違うのは 548 個
*/
CFCharacterSetRef CopyCharactersOfAllFonts()
{
	using Digest = std::array<unsigned char, CC_SHA256_DIGEST_LENGTH>;
	NSArray<NSURL *>* urls = FontURLs();
	const std::size_t count = urls.count;
	std::vector<CFMutableCharacterSetRef> sets(count, nullptr);
	CFMutableCharacterSetRef* const found = sets.data();
	std::mutex mutex;
	std::set<Digest> digests;
	std::mutex* const pMutex = &mutex;
	std::set<Digest>* const pDigests = &digests;
	dispatch_apply(count, DISPATCH_APPLY_AUTO, ^(std::size_t i) {
		CFArrayRef descriptors = CTFontManagerCreateFontDescriptorsFromURL((__bridge CFURLRef)urls[i]);
		if (!descriptors) return;
		for (CFIndex n = 0; n < CFArrayGetCount(descriptors); ++n) {
			const auto descriptor = static_cast<CTFontDescriptorRef>(CFArrayGetValueAtIndex(descriptors, n));
			NSString* name = CFBridgingRelease(CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute));
			if ([name hasSuffix:@"LastResort"]) continue;	// 全部の字の枠を持つ
			CTFontRef font = CTFontCreateWithFontDescriptor(descriptor, 0, nullptr);
			bool same = false;
			if (CFDataRef cmap = CTFontCopyTable(font, kCTFontTableCmap, kCTFontTableOptionNoOptions)) {
				Digest digest;
				CC_SHA256(CFDataGetBytePtr(cmap), static_cast<CC_LONG>(CFDataGetLength(cmap)), digest.data());
				CFRelease(cmap);
				std::lock_guard lock(*pMutex);
				same = !pDigests->insert(digest).second;
			}
			if (!same) {
				if (CFCharacterSetRef characters = CTFontCopyCharacterSet(font)) {
					if (!found[i]) found[i] = CFCharacterSetCreateMutable(nullptr);
					CFCharacterSetUnion(found[i], characters);
					CFRelease(characters);
				}
			}
			CFRelease(font);
		}
		CFRelease(descriptors);
	});
	CFMutableCharacterSetRef all = CFCharacterSetCreateMutable(nullptr);
	for (CFMutableCharacterSetRef characters : sets) {
		if (!characters) continue;
		CFCharacterSetUnion(all, characters);
		CFRelease(characters);
	}
	return all;
}

/*!
	どのフォントにもない字の判定（割り当てのない補助平面の字、珍しい漢字など）。
	新しい Unicode の字や珍しい漢字を持つフォントを入れていることもあるので、フォントの字を実際に調べて決める。
	Core Text が 1 度 LastResort で組んだ字は覚えておく（1 種類につき 1 回しか探させない）。種類が増えてきたら、全部のフォントの字の表を
	別のスレッドで作る（0.2〜0.3 秒）。できるまでは、まだ覚えていない字は Core Text に任せる。
	表を待つことはしない：1 種類ずつ任せていても、種類が多ければ表ができた所で終わり、少なければその前に終わる
	（前は同じ字の繰り返しも数えて表を作り始め、要らないときも主スレッドが 1 秒待っていた）
*/
class MissingCharacters {
public:
	/*!
		フォントを入れた・外した知らせを聞く（ユーザー・システムの分は分散通知、この App だけの分は App の中の通知）。
		起動したときに作る（useCoreTextMeasurement）：初めてこういう字が出てきたときからでは、その前に入れたフォントを知らないまま、
		Core Text がまだ見つけない字を覚えてしまうことがある
	*/
	MissingCharacters()
	{
		for (CFNotificationCenterRef center : { CFNotificationCenterGetLocalCenter(), CFNotificationCenterGetDistributedCenter() }) {
			CFNotificationCenterAddObserver(center, this, &FontsChanged, kCTFontManagerRegisteredFontsChangedNotification, nullptr,
											CFNotificationSuspensionBehaviorDeliverImmediately);
		}
	}

	//! Core Text が c を LastResort で組んだ
	void Found(UTF32Char c)
	{
		std::lock_guard lock(m_mutex);
		CheckFonts();
		if (m_ready || !m_found.insert(c).second) return;
		m_hasFound = true;
		if (m_fontsWereChanged || kKindsBeforeTable <= m_found.size()) StartBuilding();
	}
	//! そういう字が 1 つでもあったか（安い）
	bool HasFound() const { return m_hasFound.load(std::memory_order_relaxed); }
	//! 表がある（もう覚えなくてよい）
	bool IsReady() const { return m_ready; }

	bool Contains(UTF32Char c)
	{
		if (!HasFound()) return false;
		std::lock_guard lock(m_mutex);
		CheckFonts();
		return m_ready ? !CFCharacterSetIsLongCharacterMember(m_characters, c) : m_found.contains(c);
	}

	//! テスト用：何も見つけていないところからやり直す
	void Reset()
	{
		std::lock_guard lock(m_mutex);
		m_ready = false;
		m_hasFound = false;
		m_fontsChanged = false;
		m_fontsWereChanged = false;
		m_found.clear();
		++m_generation;
	}
	std::atomic<bool> m_holdsTable{ false };	//!< テスト用：true の間は表を作り終えない（作っている途中の動きを確かめる）
	bool IsBuildingForTesting()
	{
		std::lock_guard lock(m_mutex);
		return m_building;
	}

private:
	//! フォントを入れた・外した知らせが来ていたら、覚えた字を捨てて、表があれば作り直す（m_mutex を持って呼ぶ）
	void CheckFonts()
	{
		if (!m_fontsChanged.exchange(false)) return;
		const bool hadTable = m_ready;
		m_fontsWereChanged = true;
		m_ready = false;
		m_found.clear();
		++m_generation;		// 作っている途中なら、調べ直す
		if (hadTable) StartBuilding();
	}

	//! m_mutex を持って呼ぶ
	void StartBuilding()
	{
		if (m_building) return;
		m_building = true;
		std::thread([this] { Build(); }).detach();
	}

	//! 表を作る（別のスレッド）。調べている間に変わって（m_generation）いたら調べ直す
	void Build()
	{
		pthread_set_qos_class_self_np(QOS_CLASS_USER_INITIATED, 0);
		for (int generation = 0;;) {
			{
				std::lock_guard lock(m_mutex);
				generation = m_generation;
			}
			CFCharacterSetRef characters = nullptr;
			@autoreleasepool { characters = CopyCharactersOfAllFonts(); }
			while (m_holdsTable) std::this_thread::sleep_for(std::chrono::milliseconds(1));
			std::lock_guard lock(m_mutex);
			std::swap(m_characters, characters);
			if (characters) CFRelease(characters);
			if (generation == m_generation) {
				m_building = false;
				m_ready = true;
				m_hasFound = true;
				m_found.clear();
				break;
			}
		}
	}

	//! 印だけ付ける：フォントの関数の中（m_mutex を持っているスレッド）から知らせが来ることがあるし、調べ終わるまでメインスレッドを待たせない
	static void FontsChanged(CFNotificationCenterRef, void* observer, CFNotificationName, const void*, CFDictionaryRef)
	{
		static_cast<MissingCharacters*>(observer)->m_fontsChanged = true;
	}

	static constexpr std::size_t kKindsBeforeTable = 4;	//!< 表を作り始めるまでに見つける種類の数（1 種類 11〜25 ms。表は約 0.3 秒）
	std::mutex m_mutex;
	std::unordered_set<UTF32Char> m_found;		//!< Core Text が LastResort で組んだ字（表ができるまで）
	std::atomic<bool> m_hasFound{ false };
	std::atomic<bool> m_fontsChanged{ false };
	//! 起動してからフォントが変わったことがある。Core Text は入れたばかりのフォントをすぐには見つけないことがあるので、覚えた字だけに頼らないで、1 種類でも表を作る
	bool m_fontsWereChanged = false;
	int m_generation = 0;
	bool m_building = false;
	std::atomic<bool> m_ready{ false };
	CFCharacterSetRef m_characters = nullptr;
};

//! App が終わるときに表を作っていることもあるので、解放しない
MissingCharacters& Missing()
{
	static MissingCharacters& missing = *new MissingCharacters;
	return missing;
}

/*!
	どのフォントにもないことがある字か：漢字・ハングルなど、BMP の U+3400 以降と補助平面の字。
	見えない字・結合する字（枠ではなく幅 0 になる）と、異体字セレクタなど（U+FA00〜FFFF、U+E0000〜E0FFF）は除く
*/
bool MayBeMissing(UTF32Char c)
{
	if (c < 0x3400 || (0xD800 <= c && c <= 0xDFFF) || (0xFA00 <= c && c <= 0xFFFF) || (0xE0000 <= c && c <= 0xE0FFF)) return false;
	// 割り当てのない範囲。macOS 26 までの CFCharacterSet は、第 14 面では下の 1 バイトしか見ないで、タグ（U+E0001、U+E0020〜E007F）と同じ形の字も制御文字だと答える
	if (0xE1000 <= c && c <= 0xEFFFF) return true;
	static const CFCharacterSetRef nonBase = CFCharacterSetGetPredefined(kCFCharacterSetNonBase);
	static const CFCharacterSetRef control = CFCharacterSetGetPredefined(kCFCharacterSetControl);
	return !CFCharacterSetIsLongCharacterMember(nonBase, c) && !CFCharacterSetIsLongCharacterMember(control, c);
}

/*!
	BMP の私用領域。Core Text は入っているフォントを探さないで LastResort にするので（1 種類 0.01〜1 ms。ほかの字は 11〜25 ms）、覚えない。
	違う文字コードで開いたファイル（UTF-8 の日本語を UTF-16 で読むなど）にはこの字が多く、数えると要らない表を作り、その間は画面を描くのも遅くなった。
	ほかの字のために表ができていれば、表で答える：バイナリファイルには何千種類もあって、任せると 1 秒長くかかった
*/
bool IsPrivateUse(UTF32Char c) { return 0xE000 <= c && c <= 0xF8FF; }

bool IsLastResort(CTFontRef font)
{
	CFStringRef name = CTFontCopyPostScriptName(font);
	const bool same = name && CFEqual(name, CFSTR("LastResort"));
	if (name) CFRelease(name);
	return same;
}

/*!
	Core Text が LastResort で組んだ字を覚える（MissingCharacters）。line は attributed を組んだ行。
	ほかの字と一緒に組んだときは、その字だけでもう一度確かめる：つながったまとまりは、フォントにある字もまとめて LastResort になるかもしれない。
	そのときはフォントだけを指す：言語（kCTLanguageAttributeName）も付けると、Core Text は行ごとに代わりのフォントの一覧を作り直す（1 字 2.5 ms。付けなければ 0.03 ms）
	対にならないサロゲートは覚えない（App は初めから LastResort を指して組む、幅も 1 回しか測らないので、遅くない）
	@return 新しく覚えた字がある
*/
bool LearnMissingCharacters(CTLineRef line, CFAttributedStringRef attributed)
{
	if (Missing().IsReady()) return false;
	CFStringRef string = CFAttributedStringGetString(attributed);
	CFArrayRef runs = CTLineGetGlyphRuns(line);
	bool learned = false;
	for (CFIndex i = 0; i < CFArrayGetCount(runs); ++i) {
		const auto run = static_cast<CTRunRef>(CFArrayGetValueAtIndex(runs, i));
		const auto font = static_cast<CTFontRef>(CFDictionaryGetValue(CTRunGetAttributes(run), kCTFontAttributeName));
		if (!font || !IsLastResort(font)) continue;
		const CFRange range = CTRunGetStringRange(run);
		const CFIndex end = range.location + range.length;
		for (CFIndex k = range.location, next; k < end; k = next) {
			UTF32Char c = CFStringGetCharacterAtIndex(string, k);
			next = k + 1;
			if (CFStringIsSurrogateHighCharacter(c) && next < end && CFStringIsSurrogateLowCharacter(CFStringGetCharacterAtIndex(string, next))) {
				c = CFStringGetLongCharacterForSurrogatePair(c, CFStringGetCharacterAtIndex(string, next));
				++next;
			}
			if (IsPrivateUse(c) || !MayBeMissing(c) || Missing().Contains(c)) continue;
			if (CFStringGetLength(string) != next - k) {
				CFStringRef character = CFStringCreateWithSubstring(nullptr, string, CFRangeMake(k, next - k));
				const void* key = kCTFontAttributeName;
				const void* value = CFAttributedStringGetAttribute(attributed, k, kCTFontAttributeName, nullptr);
				CFDictionaryRef attributes = CFDictionaryCreate(nullptr, &key, &value, value ? 1 : 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
				CFAttributedStringRef alone = CFAttributedStringCreate(nullptr, character, attributes);
				CTLineRef lineAlone = CTLineCreateWithAttributedString(alone);
				if (LearnMissingCharacters(lineAlone, alone)) learned = true;
				CFRelease(lineAlone);
				CFRelease(alone);
				CFRelease(attributes);
				CFRelease(character);
				continue;
			}
			Missing().Found(c);
			learned = true;
		}
	}
	return learned;
}

//! このフォント自身に字形があるか
bool HasGlyph(const char16_t* faceName, std::int32_t size, const char16_t* text, std::size_t length)
{
	CGGlyph glyphs[2] = {};
	CTFontRef font = CopyFont(faceName, size);
	const bool has = length <= std::size(glyphs) && CTFontGetGlyphsForCharacters(font, reinterpret_cast<const UniChar *>(text), glyphs, static_cast<CFIndex>(length));
	CFRelease(font);
	return has;
}

/*!
	どのフォントにもない字か（Core Text は LastResort の枠で描く）。対にならないサロゲート（文字コードで読めなかったバイト等）は true。
	ほかの字は MissingCharacters で調べる（まだ分からないときは false）。
	使っているフォント自身は毎回直接調べる：入れたばかりのフォントは、MissingCharacters への知らせがまだ来ていないことがある
*/
bool IsInNoFont(const char16_t* faceName, std::int32_t size, const char16_t* text, std::size_t length)
{
	UTF32Char c;
	if (length == 1) {
		if ((text[0] & 0xF800) == 0xD800) return true;
		c = text[0];
	} else if (length == 2 && (text[0] & 0xFC00) == 0xD800 && (text[1] & 0xFC00) == 0xDC00) {
		c = 0x10000 + ((static_cast<UTF32Char>(text[0]) & 0x3FF) << 10) + (static_cast<UTF32Char>(text[1]) & 0x3FF);
	} else {
		return false;
	}
	return Missing().HasFound() && MayBeMissing(c) && !HasGlyph(faceName, size, text, length) && Missing().Contains(c);
}

//! どのフォントにもない字の幅（点）。LastResort の枠はどの字も同じ幅なので、フォントと大きさごとに 1 回だけ測る
double WidthOfMissingCharacter(const char16_t* faceName, std::int32_t size)
{
	static std::mutex mutex;
	static std::map<std::pair<std::u16string, std::int32_t>, double> widths;
	std::lock_guard lock(mutex);
	const auto [it, inserted] = widths.try_emplace({ faceName ? faceName : u"", size }, 0.0);
	if (inserted) {
		static constexpr char16_t kLoneSurrogate[] = { 0xD800 };
		it->second = TypographicWidth(faceName, size, kLoneSurrogate, 1);
	}
	return it->second;
}

/*!
	文字宽度（点）。与 GetTextExtentPoint32 相同，返回整数（四舍五入）。
	这个字体里没有的字符（例如 Menlo 的汉字）由 Core Text 换成其他字体（Hiragino 等）来测，
	与绘制时相同。

	哪个字体里都没有的字，Core Text 每测一个都要把装着的字体全部找一遍（13～21 ms）。用错文字コード打开文件、打开二进制文件时
	这样的字会有几千种，所以只测一次就记住（IsInNoFont、WidthOfMissingCharacter）
*/
std::int32_t MeasureWithCoreText(const char16_t* faceName, std::int32_t size, const char16_t* text, std::size_t length)
{
	if (length == 0) return 0;
	// 更紗黒体（半角＝字号的一半）：表にある字（ＭＳ ゴシックの字と、Windows が代わりのフォントで描く BMP の字）は
	// その桁数ちょうど（字形の幅によらないので、測らない）
	const bool emulatesMSGothic = EmulatesMSGothic(faceName);
	if (emulatesMSGothic && length == 1) {
		// 第 101 步（第 100 步差異表 6）：U+0001 は原版（ＭＳ ゴシック 13 px、半角 7 px）で 13 px。全角（14 px）ちょうどではないので半角の 13/7
		if (text[0] == 0x0001) return static_cast<std::int32_t>(std::lround(size * 0.5 * 13.0 / 7.0));
		if (const int cells = MSGothicCells(text[0]); cells >= 0) {
			return static_cast<std::int32_t>(std::lround(size * 0.5 * cells));
		}
	}
	const double width = IsInNoFont(faceName, size, text, length) ? WidthOfMissingCharacter(faceName, size) : TypographicWidth(faceName, size, text, length);
	// 表にない補助平面の字（emoji 等）で半角より広いものは全角ちょうど
	if (emulatesMSGothic && length == 2 && 0xD800 <= text[0] && text[0] <= 0xDBFF && width > size * 0.75) return size;
	return static_cast<std::int32_t>(std::lround(width));
}

} // namespace

// ---------------------------------------------------------------------------

@interface ECViewSettings ()
- (instancetype)initWithSettings:(const core::ViewSettings&)v;
@end

// ----- 查找、替换（第 32 步） -----

@interface ECSearchResult ()
- (instancetype)initWithStatus:(core::SearchStatus)status next:(core::SearchStatus)next count:(std::int32_t)count
						  view:(const core::SearchView&)view error:(const core::Text&)error;
@property (readwrite) BOOL canceled;
@property (readwrite) BOOL timedOut;
@property (readwrite) ECReplaceLayoutView layoutView;
@property (readwrite) ECPosition searchedFrom;
@property (readwrite) ECPosition searchedAgainFrom;
@end

@implementation ECSearchResult

- (instancetype)initWithStatus:(core::SearchStatus)status next:(core::SearchStatus)next count:(std::int32_t)count
						  view:(const core::SearchView&)view error:(const core::Text&)error
{
	self = [super init];
	if (self) {
		_status = static_cast<ECSearchStatus>(status);
		_next = static_cast<ECSearchStatus>(next);
		_count = count;
		_view = FromCore(view);
		_error = ToNSString(error);
	}
	return self;
}

@end

@interface ECSearchMark ()
- (instancetype)initWithMark:(const core::SearchMark&)m;
@end

@implementation ECSearchMark

- (instancetype)initWithMark:(const core::SearchMark&)m
{
	self = [super init];
	if (self) {
		_from = m.from;
		_to = m.to;
		_color = static_cast<ECColorIndex>(m.color);
	}
	return self;
}

@end

@interface ECSyntaxColorRun ()
- (instancetype)initWithRun:(const core::SyntaxColorRun&)run;
@end

@implementation ECSyntaxColorRun

- (instancetype)initWithRun:(const core::SyntaxColorRun&)run
{
	self = [super init];
	if (self) {
		_from = run.from;
		_to = run.to;
		_color = static_cast<ECColorIndex>(run.color);
	}
	return self;
}

@end

@implementation ECSearchSettings
@end

@implementation ECTypeSetting

- (instancetype)initWithInfo:(const core::TypeSettingInfo&)info
{
	self = [super init];
	if (self) {
		_index = info.index;
		_name = ToNSString(info.name);
		_extensions = ToNSString(info.extensions);
	}
	return self;
}

@end

@implementation ECTypeSettingFileInfo

- (instancetype)initWithInfo:(const core::TypeSettingFileInfo&)info
{
	self = [super init];
	if (self) {
		_succeeded = info.succeeded;
		_message = ToNSString(info.message);
		_typeName = ToNSString(info.typeName);
		_version = ToNSString(info.version);
		_structureVersion = info.structureVersion;
		_versionDiffers = info.versionDiffers;
		NSMutableArray<NSString *> *files = [NSMutableArray array];
		for (const auto& f : info.colorFiles) [files addObject:ToNSString(f)];
		_colorFiles = files;
		NSMutableArray<NSString *> *keywords = [NSMutableArray array];
		for (const auto& f : info.keywordFiles) [keywords addObject:ToNSString(f)];
		_keywordFiles = keywords;
	}
	return self;
}

@end

@implementation ECTypeSettingImportResult

- (instancetype)initWithResult:(const core::TypeSettingImportResult&)r
{
	self = [super init];
	if (self) {
		_succeeded = r.succeeded;
		_message = ToNSString(r.message);
		_index = r.index;
		_added = r.added;
	}
	return self;
}

@end

@implementation ECColorItem

- (instancetype)initWithInfo:(const core::ColorItemInfo&)info
{
	self = [super init];
	if (self) {
		_index = info.index;
		_name = ToNSString(info.name);
		_key = ToNSString(info.key);
		_forceDisplay = info.forceDisplay;
		_noText = info.noText;
		_noBack = info.noBack;
		_noBold = info.noBold;
		_noUnderline = info.noUnderline;
	}
	return self;
}

@end

@implementation ECTypeSettingFileResult

- (instancetype)initWithResult:(const core::TypeSettingFileResult&)r
{
	self = [super init];
	if (self) {
		_succeeded = r.succeeded;
		_message = ToNSString(r.message);
		NSMutableDictionary<NSString *, NSString *> *values = [NSMutableDictionary dictionary];
		for (const auto& [key, value] : r.values) values[ToNSString(key)] = ToNSString(value);
		_values = values;
	}
	return self;
}

@end

@implementation ECEncodingChoice

- (instancetype)initWithChoice:(const core::EncodingChoice&)c
{
	self = [super init];
	if (self) {
		_encoding = c.code;
		_name = ToNSString(c.name);
	}
	return self;
}

@end

@implementation ECCaretStatus

- (instancetype)initWithStatus:(const core::CaretStatus&)c
{
	self = [super init];
	if (self) {
		_line = c.line;
		_column = c.column;
		_charCode = ToNSString(c.charCode);
		_eolName = ToNSString(c.eolName);
	}
	return self;
}

@end

@implementation ECCharCodes

- (instancetype)initWithCodes:(const core::CharCodes&)c
{
	self = [super init];
	if (self) {
		_character = ToNSString(c.character);
		_codePoint = ToNSString(c.codePoint);
		_sjis = ToNSString(c.sjis);
		_jis = ToNSString(c.jis);
		_euc = ToNSString(c.euc);
		_latin1 = ToNSString(c.latin1);
		_utf16 = ToNSString(c.utf16);
		_utf8 = ToNSString(c.utf8);
		_cesu8 = ToNSString(c.cesu8);
	}
	return self;
}

@end

@implementation ECTypeFont

- (instancetype)initWithFont:(const core::TypeFont&)f
{
	self = [super init];
	if (self) {
		_faceName = ToNSString(f.faceName);
		_pointSize = f.pointSize;
		_bold = f.bold;
		_italic = f.italic;
	}
	return self;
}

- (BOOL)isEqual:(id)object
{
	if (![object isKindOfClass:[ECTypeFont class]]) return NO;
	ECTypeFont *other = object;
	return [_faceName isEqualToString:other.faceName] && _pointSize == other.pointSize && _bold == other.bold && _italic == other.italic;
}

- (NSUInteger)hash { return _faceName.hash ^ static_cast<NSUInteger>(_pointSize); }

@end

@implementation ECSaveCheck

- (instancetype)initWithCheck:(const core::SaveCheck&)c
{
	self = [super init];
	if (self) {
		_eolMixed = c.eolMixed ? YES : NO;
		_lostSome = c.lostSome ? YES : NO;
		_lostLine = c.lostAt.line;
		_lostColumn = c.lostAt.column;
		_lostCharacter = ToNSString(c.lostChar);
		_lostCharCode = ToNSString(c.lostCharCode);
	}
	return self;
}

@end

@implementation ECRecentFile

- (instancetype)initWithRecent:(const core::RecentFile&)r
{
	self = [super init];
	if (self) {
		_path = ToNSString(r.path);
		_encoding = r.encoding;
		_caret = FromCore(r.caret);
		_viewTopLine = r.viewTopLine;
		_typeId = r.typeId;
		_bookmarks = ToNSString(r.marks);
		_favorite = r.favorite ? YES : NO;
		_menuLabel = ToNSString(r.menuLabel);
	}
	return self;
}

@end

@implementation ECMenuItem

- (instancetype)initWithItem:(const core::MenuItem&)m
{
	self = [super init];
	if (self) {
		_level = m.level;
		_type = static_cast<ECMenuItemType>(m.type);
		_command = m.code;
		_name = ToNSString(m.name);
		_accessKey = ToNSString(m.accessKey);
	}
	return self;
}

@end

@implementation ECKeyBinding

- (instancetype)initWithBinding:(const core::KeyBinding&)k
{
	self = [super init];
	if (self) {
		_keyCode = k.keyCode;
		_modifiers = k.modifiers;
		_command = k.code;
		_keyName = ToNSString(k.keyName);
	}
	return self;
}

@end

@implementation ECRecentFolder

- (instancetype)initWithRecent:(const core::RecentFolder&)r
{
	self = [super init];
	if (self) {
		_path = ToNSString(r.path);
		_favorite = r.favorite ? YES : NO;
		_menuLabel = ToNSString(r.menuLabel);
	}
	return self;
}

@end

@implementation ECRestoredView

- (instancetype)initWithView:(const core::RestoredView&)v
{
	self = [super init];
	if (self) {
		_caret = FromCore(v.caret);
		_viewTopLine = v.viewTopLine;
		_toEnd = v.toEnd ? YES : NO;
	}
	return self;
}

@end

namespace {

NSArray<ECEncodingChoice *> *ToChoices(const std::vector<core::EncodingChoice>& list)
{
	NSMutableArray<ECEncodingChoice *> *result = [NSMutableArray arrayWithCapacity:list.size()];
	for (const auto& c : list) {
		[result addObject:[[ECEncodingChoice alloc] initWithChoice:c]];
	}
	return result;
}

} // namespace

// タイプ別設定的导入・导出的文件（第 40 步）
static_assert(static_cast<NSInteger>(core::TypeSettingFile::Colors) == ECTypeSettingFileColors);
static_assert(static_cast<NSInteger>(core::TypeSettingFile::RegexKeywords) == ECTypeSettingFileRegexKeywords);
static_assert(static_cast<NSInteger>(core::TypeSettingFile::KeywordHelp) == ECTypeSettingFileKeywordHelp);

// 导入设置的结果（第 35 步）
static_assert(static_cast<NSInteger>(core::ImportResult::Imported) == ECImportResultImported);
static_assert(static_cast<NSInteger>(core::ImportResult::NotSettingsFile) == ECImportResultNotSettingsFile);
static_assert(static_cast<NSInteger>(core::ImportResult::ReadFailed) == ECImportResultReadFailed);
static_assert(static_cast<NSInteger>(core::ImportResult::WriteFailed) == ECImportResultWriteFailed);

@implementation ECCore

//! 第 81 步：設定が変わり得たときに増やす（commonSettingsGeneration。setCommonSetting(s)・起動・終了）
static NSInteger g_commonSettingsGeneration = 0;

+ (BOOL)startup
{
	++g_commonSettingsGeneration;
	return core::Startup() ? YES : NO;
}

+ (void)shutdownSavingSettings:(BOOL)save
{
	++g_commonSettingsGeneration;
	core::Shutdown(save);
}

+ (void)prepareForExitSavingSettings:(BOOL)save
{
	core::PrepareForExit(save);
}

+ (BOOL)isStarted
{
	return core::IsStarted() ? YES : NO;
}

+ (ECUILanguage)uiLanguage
{
	return static_cast<ECUILanguage>(core::GetUILanguage());
}

+ (void)setUiLanguage:(ECUILanguage)language
{
	core::SetUILanguage(static_cast<core::UILanguage>(language));
}

+ (NSString *)resourceString:(NSInteger)resourceID
{
	return ToNSString(core::ResourceString(static_cast<std::uint32_t>(resourceID)));
}

+ (nullable NSData *)base64Decode:(NSString *)text
{
	const auto data = core::Base64Decode(ToText(text));
	if (!data) return nil;
	return [NSData dataWithBytes:data->data() length:data->size()];
}

+ (nullable NSData *)uudecode:(NSString *)text fileName:(NSString * _Nullable * _Nullable)fileName
{
	const auto result = core::UuDecode(ToText(text));
	if (!result) return nil;
	if (fileName) *fileName = ToNSString(result->fileName);
	return [NSData dataWithBytes:result->data.data() length:result->data.size()];
}

+ (NSString *)keyBindListText
{
	return ToNSString(core::KeyBindListText());
}

+ (NSData *)cfHtmlFromFragment:(NSString *)html
{
	const auto data = core::CfHtmlFromFragment(ToText(html));
	return [NSData dataWithBytes:data.data() length:data.size()];
}

+ (NSString *)fragmentFromCfHtml:(NSData *)data
{
	return ToNSString(core::FragmentFromCfHtml(std::string(static_cast<const char*>(data.bytes), data.length)));
}

+ (nullable NSData *)clipboardEncode:(NSString *)text mode:(NSInteger)mode endMode:(NSInteger)endMode
{
	const auto clamp = [](NSInteger v) { return static_cast<std::int32_t>(std::clamp<NSInteger>(v, INT32_MIN, INT32_MAX)); };
	const auto data = core::ClipboardEncode(ToText(text), clamp(mode), clamp(endMode));
	if (!data) return nil;
	return [NSData dataWithBytes:data->data() length:data->size()];
}

+ (NSString *)settingsFilePath
{
	return ToNSString(core::SettingsFilePath());
}

+ (ECImportResult)checkSettingsFile:(NSString *)path
{
	return static_cast<ECImportResult>(core::CheckSettingsFile(ToText(path)));
}

+ (ECImportResult)importSettings:(NSString *)path
{
	++g_commonSettingsGeneration;	// 設定が全部入れ替わる（覚えた値を捨てる。性能第 4 步：バーの表示設定も覚えた値で読む）
	return static_cast<ECImportResult>(core::ImportSettings(ToText(path)));
}

+ (BOOL)isSettingsImportPending
{
	return core::IsSettingsImportPending() ? YES : NO;
}

+ (NSString *)settingsBackupPath
{
	return ToNSString(core::SettingsBackupPath());
}

+ (BOOL)resetAllSettingsWithBackupPath:(NSString *)backupPath
{
	++g_commonSettingsGeneration;
	return core::ResetAllSettings(ToText(backupPath)) ? YES : NO;
}

+ (NSString *)commonSettingInSection:(NSString *)section key:(NSString *)key
{
	const auto value = core::GetCommonSetting(ToText(section), ToText(key));
	return value ? ToNSString(*value) : nil;
}

+ (NSInteger)commonSettingsGeneration
{
	return g_commonSettingsGeneration;
}

+ (NSInteger)measuredTextCount
{
	return g_measuredTextCount.load(std::memory_order_relaxed);
}

+ (void)setProgressIntervalForTesting:(NSInteger)milliseconds
{
	core::Document::SetProgressIntervalForTest(static_cast<std::int32_t>(milliseconds));
}

+ (void)setRegexTimeLimitForTesting:(NSInteger)milliseconds
{
	core::Document::SetRegexTimeLimitForTest(static_cast<std::int32_t>(milliseconds));
}

+ (void)setMaxLineBytesForTesting:(NSInteger)bytes
{
	core::Document::SetMaxLineBytesForTest(bytes);
}

+ (void)setSettingsChangeHandler:(nullable void (^)(void))handler
{
	g_settingsChangeHandler = [handler copy];
}

+ (BOOL)setCommonSetting:(NSString *)value section:(NSString *)section key:(NSString *)key
{
	++g_commonSettingsGeneration;
	return SettingsChangedIf(core::SetCommonSetting(ToText(section), ToText(key), ToText(value)));
}

+ (BOOL)setCommonSettings:(NSDictionary<NSString *, NSString *> *)values section:(NSString *)section
{
	++g_commonSettingsGeneration;
	std::vector<std::pair<core::Text, core::Text>> items;
	items.reserve(values.count);
	for (NSString *key in values) {
		items.emplace_back(ToText(key), ToText(values[key]));
	}
	return SettingsChangedIf(core::SetCommonSettings(ToText(section), items));
}

+ (BOOL)saveSettings
{
	return core::SaveSettings() ? YES : NO;
}

+ (NSString *)nameOfEncoding:(ECEncoding)encoding
{
	if (!FitsInt32(encoding)) return @"";
	return ToNSString(core::EncodingName(static_cast<core::Encoding>(encoding)));
}

+ (NSString *)shortNameOfEncoding:(ECEncoding)encoding
{
	if (!FitsInt32(encoding)) return @"";
	return ToNSString(core::EncodingShortName(static_cast<core::Encoding>(encoding)));
}

+ (NSString *)nameOfCommand:(ECCommand)command
{
	if (!FitsInt32(command)) return @"";
	return ToNSString(core::CommandName(static_cast<core::FunctionCode>(command)));
}

+ (BOOL)isHiddenFunction:(ECCommand)command
{
	return FitsInt32(command) && core::IsHiddenFunction(static_cast<core::FunctionCode>(command)) ? YES : NO;
}

+ (NSString *)textOfEol:(ECEol)eol
{
	if (eol < ECEolNone || ECEolParagraphSeparator < eol) return @"";
	return ToNSString(core::EolText(static_cast<core::Eol>(eol)));
}

+ (NSArray<ECTypeSetting *> *)typeSettings
{
	const auto list = core::TypeSettings();
	NSMutableArray<ECTypeSetting *> *result = [NSMutableArray arrayWithCapacity:list.size()];
	for (const auto& info : list) {
		[result addObject:[[ECTypeSetting alloc] initWithInfo:info]];
	}
	return result;
}

+ (NSInteger)maxTypeSettings { return core::MaxTypeSettings(); }
+ (NSInteger)addTypeSetting
{
	const auto added = core::AddTypeSetting();
	SettingsChanged();
	return added;
}
+ (NSInteger)copyTypeSetting:(NSInteger)index
{
	const auto added = core::CopyTypeSetting(static_cast<std::int32_t>(index));
	SettingsChanged();
	return added;
}
+ (BOOL)deleteTypeSetting:(NSInteger)index { return SettingsChangedIf(core::DeleteTypeSetting(static_cast<std::int32_t>(index))); }
+ (NSInteger)moveTypeSetting:(NSInteger)index up:(BOOL)up
{
	const auto moved = core::MoveTypeSetting(static_cast<std::int32_t>(index), up);
	SettingsChanged();
	return moved;
}
+ (NSString *)initializeTypeSetting:(NSInteger)index
{
	const auto name = core::InitializeTypeSetting(static_cast<std::int32_t>(index));
	SettingsChanged();
	return ToNSString(name);
}

+ (ECTypeSettingFileInfo *)checkTypeSettingFile:(NSString *)path
{
	return [[ECTypeSettingFileInfo alloc] initWithInfo:core::CheckTypeSettingFile(ToText(path))];
}

+ (ECTypeSettingImportResult *)importTypeSetting:(NSString *)path index:(NSInteger)index addNew:(BOOL)addNew
	colorType:(NSInteger)colorType colorFile:(NSString *)colorFile
{
	core::TypeSettingImportChoice choice;
	choice.addNew = addNew;
	choice.colorType = static_cast<std::int32_t>(colorType);
	choice.colorFile = ToText(colorFile);
	const auto result = core::ImportTypeSetting(ToText(path), static_cast<std::int32_t>(index), choice);
	SettingsChanged();
	return [[ECTypeSettingImportResult alloc] initWithResult:result];
}

+ (ECTypeSettingFileResult *)exportTypeSetting:(NSInteger)index path:(NSString *)path
{
	return [[ECTypeSettingFileResult alloc] initWithResult:core::ExportTypeSetting(static_cast<std::int32_t>(index), ToText(path))];
}

+ (BOOL)typeSettingHasKeywordFiles:(NSInteger)index
{
	return core::TypeSettingHasKeywordFiles(static_cast<std::int32_t>(index));
}

+ (NSArray<ECColorItem *> *)colorItems
{
	NSMutableArray<ECColorItem *> *result = [NSMutableArray array];
	for (const auto& item : core::ColorItems()) [result addObject:[[ECColorItem alloc] initWithInfo:item]];
	return result;
}

+ (NSArray<NSString *> *)keywordSetNames
{
	NSMutableArray<NSString *> *result = [NSMutableArray array];
	for (const auto& name : core::KeywordSetNames()) [result addObject:ToNSString(name)];
	return result;
}

static std::vector<std::pair<core::Text, core::Text>> ToPairs(NSDictionary<NSString *, NSString *> *values)
{
	std::vector<std::pair<core::Text, core::Text>> items;
	for (NSString *key in [values.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
		items.emplace_back(ToText(key), ToText(values[key]));
	}
	return items;
}

+ (ECTypeSettingFileResult *)importTypeSettingFile:(ECTypeSettingFile)kind typeIndex:(NSInteger)typeIndex
	pending:(NSDictionary<NSString *, NSString *> *)pending path:(NSString *)path
{
	return [[ECTypeSettingFileResult alloc] initWithResult:core::ImportTypeSettingFile(
		static_cast<core::TypeSettingFile>(kind), static_cast<std::int32_t>(typeIndex), ToPairs(pending), ToText(path))];
}

+ (ECTypeSettingFileResult *)exportTypeSettingFile:(ECTypeSettingFile)kind typeIndex:(NSInteger)typeIndex
	pending:(NSDictionary<NSString *, NSString *> *)pending path:(NSString *)path
{
	return [[ECTypeSettingFileResult alloc] initWithResult:core::ExportTypeSettingFile(
		static_cast<core::TypeSettingFile>(kind), static_cast<std::int32_t>(typeIndex), ToPairs(pending), ToText(path))];
}

+ (BOOL)regexKeywordHasDelimiters:(NSString *)keyword
{
	return core::CheckRegexKeyword(ToText(keyword)).hasDelimiters ? YES : NO;
}

+ (BOOL)regexKeywordSyntaxOK:(NSString *)keyword
{
	return core::CheckRegexKeyword(ToText(keyword)).syntaxOK ? YES : NO;
}

+ (NSString *)keywordHelpDictionaryAbout:(NSString *)path
{
	const auto about = core::KeywordHelpDictionaryAbout(ToText(path));
	return about ? ToNSString(*about) : nil;
}

+ (BOOL)encodingCanBeDefault:(ECEncoding)encoding
{
	return core::EncodingCanBeDefault(static_cast<core::Encoding>(encoding)) ? YES : NO;
}

+ (NSArray<ECEncodingChoice *> *)encodingChoices
{
	return ToChoices(core::EncodingChoices());
}

+ (NSArray<ECEncodingChoice *> *)codePageChoices
{
	return ToChoices(core::CodePageChoices());
}

+ (BOOL)encodingCanHaveBOM:(ECEncoding)encoding
{
	if (!FitsInt32(encoding)) return NO;
	return core::EncodingCanHaveBom(static_cast<core::Encoding>(encoding)) ? YES : NO;
}

+ (BOOL)isValidEncoding:(ECEncoding)encoding
{
	if (!FitsInt32(encoding)) return NO;
	return core::IsValidEncoding(static_cast<core::Encoding>(encoding)) ? YES : NO;
}

+ (BOOL)encodingBOMDefault:(ECEncoding)encoding
{
	if (!FitsInt32(encoding)) return NO;
	return core::EncodingBomDefault(static_cast<core::Encoding>(encoding)) ? YES : NO;
}

+ (NSArray<ECRecentFile *> *)recentFiles
{
	NSMutableArray<ECRecentFile *> *result = [NSMutableArray array];
	for (const auto& r : core::RecentFiles()) {
		[result addObject:[[ECRecentFile alloc] initWithRecent:r]];
	}
	return result;
}

+ (NSArray<ECMenuItem *> *)mainMenu
{
	NSMutableArray<ECMenuItem *> *result = [NSMutableArray array];
	for (const auto& m : core::MainMenu()) {
		[result addObject:[[ECMenuItem alloc] initWithItem:m]];
	}
	return result;
}

+ (NSArray<ECKeyBinding *> *)keyBindings
{
	NSMutableArray<ECKeyBinding *> *result = [NSMutableArray array];
	for (const auto& k : core::KeyBindings()) {
		[result addObject:[[ECKeyBinding alloc] initWithBinding:k]];
	}
	return result;
}

+ (ECCommand)commandForKeyCode:(NSInteger)keyCode modifiers:(ECKeyModifiers)modifiers
{
	if (keyCode < 0 || keyCode > 0xFFFF) return 0;
	return core::FunctionForKey(static_cast<std::uint16_t>(keyCode), static_cast<std::uint8_t>(modifiers & 7));
}

+ (ECCommand)defaultCommandForKeyCode:(NSInteger)keyCode modifiers:(ECKeyModifiers)modifiers
{
	if (keyCode < 0 || keyCode > 0xFFFF) return 0;
	return core::DefaultFunctionForKey(static_cast<std::uint16_t>(keyCode), static_cast<std::uint8_t>(modifiers & 7));
}

+ (ECCommand)commandForMouseButton:(NSInteger)button modifiers:(ECKeyModifiers)modifiers
{
	if (!FitsInt32(button)) return 0;
	return core::FunctionForMouse(static_cast<std::int32_t>(button), static_cast<std::uint8_t>(modifiers & 7));
}

+ (NSInteger)typeIndexOfExtension:(NSString *)extension
{
	return core::TypeIndexOfExtension(ToText(extension));
}

+ (NSArray<ECRecentFolder *> *)recentFolders
{
	NSMutableArray<ECRecentFolder *> *result = [NSMutableArray array];
	for (const auto& r : core::RecentFolders()) {
		[result addObject:[[ECRecentFolder alloc] initWithRecent:r]];
	}
	return result;
}

+ (nullable ECRecentFile *)recentFileForPath:(NSString *)path
{
	const auto r = core::FindRecentFile(ToText(DocumentPath(path)));
	return r ? [[ECRecentFile alloc] initWithRecent:*r] : nil;
}

+ (void)addRecentFileAtPath:(NSString *)path encoding:(ECEncoding)encoding typeId:(NSInteger)typeId caret:(ECPosition)caret
	viewTopLine:(NSInteger)viewTopLine bookmarks:(NSString *)bookmarks
{
	if (!FitsInt32(encoding) || !FitsInt32(typeId) || !FitsInt32(viewTopLine)) return;
	core::RecentFile file;
	file.path = ToText(path);
	file.encoding = static_cast<core::Encoding>(encoding);
	file.typeId = static_cast<std::int32_t>(typeId);
	file.caret = ToCore(caret);
	file.viewTopLine = static_cast<std::int32_t>(viewTopLine);
	file.marks = ToText(bookmarks);
	core::AddRecentFile(file);
	SettingsChanged();
}

+ (void)removeRecentFileAtPath:(NSString *)path
{
	core::RemoveRecentFile(ToText(path));
	SettingsChanged();
}

+ (void)clearRecentFiles
{
	core::ClearRecentFiles();
	SettingsChanged();
}

+ (void)clearRecentFolders
{
	core::ClearRecentFolders();
	SettingsChanged();
}

+ (NSString *)expandMetaToFolder:(NSString *)path
{
	return ToNSString(core::ExpandMetaToFolder(ToText(path)));
}

// ----- 第 63 步：プロファイル -----

+ (NSString *)profileName { return ToNSString(core::ProfileName()); }
+ (void)setProfileName:(NSString *)name { core::SetProfileName(ToText(name)); }
+ (NSString *)profileSettingsFilePath { return ToNSString(core::ProfileSettingsFilePath()); }

+ (nullable ECProfileSettings *)readProfileSettings
{
	const auto s = core::ReadProfileSettings();
	if (!s) return nil;
	ECProfileSettings *r = [[ECProfileSettings alloc] init];
	NSMutableArray<NSString *> *names = [NSMutableArray array];
	for (const auto& n : s->profiles) [names addObject:ToNSString(n)];
	r.profiles = names;
	r.defaultIndex = s->defaultIndex;
	r.dllLanguage = ToNSString(s->dllLanguage);
	r.defaultSelect = s->defaultSelect ? YES : NO;
	return r;
}

+ (BOOL)writeProfileSettings:(ECProfileSettings *)settings
{
	core::ProfileSettings s;
	for (NSString *n in settings.profiles) s.profiles.push_back(ToText(n));
	s.defaultIndex = FitsInt32(settings.defaultIndex) ? static_cast<std::int32_t>(settings.defaultIndex) : -1;
	s.dllLanguage = ToText(settings.dllLanguage ?: @"");
	s.defaultSelect = settings.defaultSelect == YES;
	return core::WriteProfileSettings(s) ? YES : NO;
}


+ (nullable NSString *)selectStartupProfileShowingManager:(BOOL)showManager profileArgument:(nullable NSString *)profileArgument
{
	std::optional<core::Text> arg;
	if (profileArgument) arg = ToText(profileArgument);
	const auto r = core::SelectStartupProfile(showManager == YES, arg);
	return r ? ToNSString(*r) : nil;
}

static std::vector<core::Text> ToTexts(NSArray<NSString *> *names)
{
	std::vector<core::Text> v;
	for (NSString *n in names) v.push_back(ToText(n));
	return v;
}

+ (ECProfileNameResult)checkProfileName:(NSString *)name names:(NSArray<NSString *> *)names skipIndex:(NSInteger)skipIndex
{
	const auto skip = FitsInt32(skipIndex) ? static_cast<std::int32_t>(skipIndex) : -1;
	return static_cast<ECProfileNameResult>(core::CheckProfileName(ToText(name), ToTexts(names), skip));
}

+ (BOOL)isProfileNameTooLong:(NSString *)name
{
	return core::IsProfileNameTooLong(ToText(name)) ? YES : NO;
}

+ (ECProfileNameResult)renameProfile:(NSString *)oldName to:(NSString *)newName names:(NSArray<NSString *> *)names index:(NSInteger)index
{
	const auto i = FitsInt32(index) ? static_cast<std::int32_t>(index) : -1;
	return static_cast<ECProfileNameResult>(core::RenameProfile(ToText(oldName), ToText(newName), ToTexts(names), i));
}

+ (void)useCoreTextMeasurement
{
	core::SetTextMeasureFunction(&MeasureWithCoreText);
	Missing();	// フォントを入れた・外した知らせを、ここから聞く
}

+ (BOOL)hasFoundMissingCharacters
{
	return Missing().HasFound() ? YES : NO;
}

+ (BOOL)isMissingCharacter:(uint32_t)character
{
	return Missing().HasFound() && MayBeMissing(character) && Missing().Contains(character) ? YES : NO;
}

+ (BOOL)learnMissingCharactersInLine:(CTLineRef)line text:(NSAttributedString *)text
{
	return LearnMissingCharacters(line, (__bridge CFAttributedStringRef)text) ? YES : NO;
}

+ (void)resetMissingCharactersForTesting
{
	Missing().Reset();
}

+ (BOOL)holdsMissingCharacterTableForTesting
{
	return Missing().m_holdsTable ? YES : NO;
}

+ (void)setHoldsMissingCharacterTableForTesting:(BOOL)holds
{
	Missing().m_holdsTable = holds;
}

+ (BOOL)isBuildingMissingCharacterTableForTesting
{
	return Missing().IsBuildingForTesting() ? YES : NO;
}

+ (BOOL)hasMissingCharacterTable
{
	return Missing().IsReady() ? YES : NO;
}

+ (void)setMessageBoxHandler:(nullable NSInteger (^)(NSString *, NSString *, NSUInteger))handler
{
	g_messageBoxHandler = [handler copy];
	core::SetMessageBoxFunction(handler ? &ShowMessageWithHandler : nullptr);
}

+ (void)setLayoutFontName:(NSString *)name size:(NSInteger)size
{
	if (!FitsInt32(size)) return;
	core::SetLayoutFont(ToText(name), static_cast<std::int32_t>(size));
}

+ (BOOL)zoomFontSize:(double)base zoom:(double)zoom steps:(NSInteger)steps unit:(double)unit
	size:(double *)outSize newZoom:(double *)outZoom
{
	if (!FitsInt32(steps)) return NO;
	const auto r = core::ZoomFontSize(base, zoom, static_cast<std::int32_t>(steps), unit);
	if (!r) return NO;
	if (outSize) *outSize = r->pointSize;
	if (outZoom) *outZoom = r->zoom;
	return YES;
}

// ----- 查找、替换（第 32 步） -----

+ (ECSearchSettings *)searchSettings
{
	const core::SearchSettings v = core::GetSearchSettings();
	ECSearchSettings *r = [[ECSearchSettings alloc] init];
	r.options = FromCore(v.options);
	r.notifyNotFound = v.notifyNotFound;
	r.autoCloseFind = v.autoCloseFind;
	r.autoCloseReplace = v.autoCloseReplace;
	r.searchAll = v.searchAll;
	r.consecutiveAll = v.consecutiveAll;
	r.selectedArea = v.selectedArea;
	r.caretTextForSearch = v.caretTextForSearch;
	r.inheritKeyOtherView = v.inheritKeyOtherView;
	r.jumpLineNumIsCRLF = v.jumpLineNumIsCRLF;
	return r;
}

+ (void)setSearchSettings:(ECSearchSettings *)s
{
	core::SearchSettings v;
	v.options = ToCore(s.options);
	v.notifyNotFound = s.notifyNotFound;
	v.autoCloseFind = s.autoCloseFind;
	v.autoCloseReplace = s.autoCloseReplace;
	v.searchAll = s.searchAll;
	v.consecutiveAll = s.consecutiveAll;
	v.selectedArea = s.selectedArea;
	v.caretTextForSearch = s.caretTextForSearch;
	v.inheritKeyOtherView = s.inheritKeyOtherView;
	v.jumpLineNumIsCRLF = s.jumpLineNumIsCRLF;
	core::SetSearchSettings(v);
	SettingsChanged();
}

+ (NSArray<NSString *> *)searchKeyHistory
{
	NSMutableArray<NSString *> *r = [NSMutableArray array];
	for (const auto& t : core::SearchKeyHistory()) [r addObject:ToNSString(t)];
	return r;
}

+ (NSArray<NSString *> *)replaceKeyHistory
{
	NSMutableArray<NSString *> *r = [NSMutableArray array];
	for (const auto& t : core::ReplaceKeyHistory()) [r addObject:ToNSString(t)];
	return r;
}

+ (void)addSearchKey:(NSString *)key { core::AddSearchKey(ToText(key)); SettingsChanged(); }
+ (ECMigemoStatus)prepareMigemo { return static_cast<ECMigemoStatus>(core::PrepareMigemo()); }

+ (NSArray<NSString *> *)tagJumpKeywordHistory
{
	NSMutableArray<NSString *> *result = [NSMutableArray array];
	for (const auto& k : core::TagJumpKeywordHistory()) [result addObject:ToNSString(k)];
	return result;
}
+ (void)addTagJumpKeyword:(NSString *)keyword { core::AddTagJumpKeyword(ToText(keyword)); SettingsChanged(); }

+ (NSString *)windowListLabelForPath:(NSString *)path untitledId:(NSInteger)untitledId modified:(BOOL)modified
	encoding:(ECEncoding)encoding grepKey:(nullable NSString *)grepKey index:(NSInteger)index
{
	core::WindowListEntry e;
	e.path = ToText(path);
	e.untitledId = static_cast<std::int32_t>(std::clamp<NSInteger>(untitledId, -1, INT32_MAX));
	e.modified = modified == YES;
	e.encoding = static_cast<core::Encoding>(encoding);
	e.grep = grepKey != nil;
	if (grepKey) e.grepKey = ToText(grepKey);
	return ToNSString(core::WindowListLabel(e, static_cast<std::int32_t>(std::clamp<NSInteger>(index, -1, INT32_MAX))));
}

+ (NSInteger)fileMatchScore:(NSString *)file1 with:(NSString *)file2 { return core::FileMatchScore(ToText(file1), ToText(file2)); }
+ (NSInteger)helpContextIDOfFunction:(NSInteger)code { return core::HelpContextID(static_cast<core::FunctionCode>(code)); }
+ (void)resetMigemo { core::ResetMigemo(); }
+ (void)addReplaceKey:(NSString *)key { core::AddReplaceKey(ToText(key)); SettingsChanged(); }
+ (NSInteger)searchKeySequence { return core::SearchKeySequence(); }
+ (NSInteger)replaceKeySequence { return core::ReplaceKeySequence(); }

+ (NSString *)regexpVersion { return ToNSString(core::RegexpVersion()); }

+ (NSString *)regexpSyntaxErrorForPattern:(NSString *)pattern matchCase:(BOOL)matchCase
{
	const auto error = core::RegexpSyntaxError(ToText(pattern), matchCase == YES);
	return error ? ToNSString(*error) : nil;
}

@end

// ---------------------------------------------------------------------------

@implementation ECViewSettings {
	core::ViewSettings _v;
}

- (instancetype)initWithSettings:(const core::ViewSettings&)v
{
	self = [super init];
	if (self) _v = v;
	return self;
}

- (ECWrapMethod)wrapMethod { return static_cast<ECWrapMethod>(_v.wrapMethod); }
- (NSInteger)wrapColumns { return _v.wrapColumns; }
- (NSInteger)typeWrapColumns { return _v.typeWrapColumns; }
- (NSInteger)tabColumns { return _v.tabColumns; }
- (NSInteger)columnSpacing { return _v.columnSpacing; }
- (NSInteger)lineSpacing { return _v.lineSpacing; }
- (BOOL)showLineNumbers { return _v.showLineNumbers ? YES : NO; }
- (BOOL)lineNumberPerLogicalLine { return _v.lineNumberPerLogicalLine ? YES : NO; }
- (NSInteger)lineTermType { return _v.lineTermType; }
- (unichar)lineTermChar { return _v.lineTermChar; }
- (NSInteger)lineNumberMinDigits { return _v.lineNumberMinDigits; }
- (BOOL)showTab { return _v.showTab ? YES : NO; }
- (ECTabMark)tabMark { return static_cast<ECTabMark>(_v.tabMark); }
- (NSString *)tabString { return ToNSString(_v.tabString); }
- (BOOL)commaIsSeparator { return _v.commaIsSeparator ? YES : NO; }
- (BOOL)showSpace { return _v.showSpace ? YES : NO; }
- (BOOL)showFullWidthSpace { return _v.showFullWidthSpace ? YES : NO; }
- (BOOL)showEol { return _v.showEol ? YES : NO; }
- (BOOL)showWrapMark { return _v.showWrapMark ? YES : NO; }
- (BOOL)showEof { return _v.showEof ? YES : NO; }
- (BOOL)hideHanging { return _v.hideHanging ? YES : NO; }
- (BOOL)hangEol { return _v.hangEol ? YES : NO; }
- (BOOL)hangPunctuation { return _v.hangPunctuation ? YES : NO; }
- (NSArray<NSNumber *> *)verticalLines
{
	NSMutableArray<NSNumber *> *result = [NSMutableArray arrayWithCapacity:_v.verticalLines.size()];
	for (std::int32_t value : _v.verticalLines) [result addObject:@(value)];
	return result;
}
- (NSInteger)noteLineOffset { return _v.noteLineOffset; }
- (NSInteger)verticalLineOffset { return _v.verticalLineOffset; }
- (NSString *)backgroundImagePath { return ToNSString(_v.backgroundImagePath); }
- (NSInteger)backgroundImagePosition { return _v.backgroundImagePosition; }
- (BOOL)backgroundImageRepeatX { return _v.backgroundImageRepeatX ? YES : NO; }
- (BOOL)backgroundImageRepeatY { return _v.backgroundImageRepeatY ? YES : NO; }
- (BOOL)backgroundImageScrollX { return _v.backgroundImageScrollX ? YES : NO; }
- (BOOL)backgroundImageScrollY { return _v.backgroundImageScrollY ? YES : NO; }
- (NSInteger)backgroundImageOffsetX { return _v.backgroundImageOffsetX; }
- (NSInteger)backgroundImageOffsetY { return _v.backgroundImageOffsetY; }
- (NSInteger)backgroundImageOpacity { return _v.backgroundImageOpacity; }
- (NSInteger)imeState { return _v.imeState; }
- (BOOL)useDocumentIcon { return _v.useDocumentIcon ? YES : NO; }

@end

// ---------------------------------------------------------------------------

// 第 29 步的编辑命令用
namespace {

std::int32_t ClampInt32(NSInteger v)
{
	return static_cast<std::int32_t>(std::clamp<NSInteger>(v, INT32_MIN / 2, INT32_MAX / 2));
}

core::BoxRange ToCore(ECBoxRange b)
{
	return core::BoxRange{ ClampInt32(b.top), ClampInt32(b.bottom), ClampInt32(b.left), ClampInt32(b.right) };
}

core::LayoutPosition ToCore(ECLayoutPosition p)
{
	return core::LayoutPosition{ ClampInt32(p.line), ClampInt32(p.x) };
}

} // namespace

@implementation ECKeywordSetEditor {
	std::unique_ptr<core::KeywordSetEditor> _editor;
}

- (instancetype)init
{
	self = [super init];
	if (self) {
		_editor = core::KeywordSetEditor::Create();
		if (!_editor) return nil;
	}
	return self;
}

- (NSInteger)setCount { return _editor->SetCount(); }
- (NSString *)nameOfSet:(NSInteger)set { return ToNSString(_editor->SetName(static_cast<std::int32_t>(set))); }
- (BOOL)isCaseSensitive:(NSInteger)set { return _editor->IsCaseSensitive(static_cast<std::int32_t>(set)) ? YES : NO; }
- (NSInteger)currentSet { return _editor->CurrentSet(); }
- (void)setCurrentSet:(NSInteger)set { _editor->SetCurrentSet(static_cast<std::int32_t>(set)); }

- (NSArray<NSString *> *)keywordsOfSet:(NSInteger)set
{
	NSMutableArray<NSString *> *result = [NSMutableArray array];
	for (const auto& k : _editor->Keywords(static_cast<std::int32_t>(set))) [result addObject:ToNSString(k.text)];
	return result;
}

- (NSArray<NSNumber *> *)keywordIndicesOfSet:(NSInteger)set
{
	NSMutableArray<NSNumber *> *result = [NSMutableArray array];
	for (const auto& k : _editor->Keywords(static_cast<std::int32_t>(set))) [result addObject:@(k.index)];
	return result;
}

- (NSInteger)freeCountOfSet:(NSInteger)set { return _editor->FreeCount(static_cast<std::int32_t>(set)); }
- (BOOL)canAddKeywordToSet:(NSInteger)set { return _editor->CanAddKeyword(static_cast<std::int32_t>(set)) ? YES : NO; }
- (BOOL)addSet:(NSString *)name { return _editor->AddSet(ToText(name)) ? YES : NO; }
- (BOOL)deleteSet:(NSInteger)set { return _editor->DeleteSet(static_cast<std::int32_t>(set)) ? YES : NO; }
- (void)renameSet:(NSInteger)set to:(NSString *)name { _editor->RenameSet(static_cast<std::int32_t>(set), ToText(name)); }
- (void)setCaseSensitive:(BOOL)on ofSet:(NSInteger)set { _editor->SetCaseSensitive(static_cast<std::int32_t>(set), on); }
- (NSInteger)addKeyword:(NSString *)keyword toSet:(NSInteger)set { return _editor->AddKeyword(static_cast<std::int32_t>(set), ToText(keyword)); }
- (BOOL)updateKeyword:(NSInteger)index ofSet:(NSInteger)set to:(NSString *)keyword
{
	return _editor->UpdateKeyword(static_cast<std::int32_t>(set), static_cast<std::int32_t>(index), ToText(keyword)) ? YES : NO;
}
- (void)deleteKeyword:(NSInteger)index ofSet:(NSInteger)set { _editor->DeleteKeyword(static_cast<std::int32_t>(set), static_cast<std::int32_t>(index)); }
- (NSInteger)cleanSet:(NSInteger)set { return _editor->Clean(static_cast<std::int32_t>(set)); }

- (BOOL)importToSet:(NSInteger)set path:(NSString *)path message:(NSString **)message
{
	core::Text text;
	const bool ok = _editor->Import(static_cast<std::int32_t>(set), ToText(path), text);
	if (message) *message = ToNSString(text);
	return ok ? YES : NO;
}

- (BOOL)exportSet:(NSInteger)set path:(NSString *)path message:(NSString **)message
{
	core::Text text;
	const bool ok = _editor->Export(static_cast<std::int32_t>(set), ToText(path), text);
	if (message) *message = ToNSString(text);
	return ok ? YES : NO;
}

- (NSDictionary<NSString *, NSString *> *)iniValues
{
	NSMutableDictionary<NSString *, NSString *> *result = [NSMutableDictionary dictionary];
	for (const auto& [key, value] : _editor->IniValues()) result[ToNSString(key)] = ToNSString(value);
	return result;
}

@end

@implementation ECMainMenuEntry
- (instancetype)initWithLevel:(NSInteger)level isNode:(BOOL)isNode code:(NSInteger)code name:(NSString *)name accessKey:(NSString *)accessKey
{
	self = [super init];
	if (self) {
		_level = level;
		_isNode = isNode;
		_code = code;
		_name = [name copy];
		_accessKey = [accessKey copy];
	}
	return self;
}
@end

@implementation ECCommandSettingsEditor {
	std::unique_ptr<core::CommandSettingsEditor> _editor;
}

- (instancetype)init
{
	self = [super init];
	if (self) {
		_editor = core::CommandSettingsEditor::Create();
		if (!_editor) return nil;
	}
	return self;
}

- (NSArray<NSString *> *)functionCategories
{
	NSMutableArray<NSString *> *result = [NSMutableArray array];
	for (const auto& name : _editor->FunctionCategories()) [result addObject:ToNSString(name)];
	return result;
}

- (NSArray<NSNumber *> *)functionCodesInCategory:(NSInteger)category
{
	NSMutableArray<NSNumber *> *result = [NSMutableArray array];
	for (const auto& f : _editor->Functions(ClampInt32(category))) [result addObject:@(f.code)];
	return result;
}

- (NSArray<NSString *> *)functionNamesInCategory:(NSInteger)category
{
	NSMutableArray<NSString *> *result = [NSMutableArray array];
	for (const auto& f : _editor->Functions(ClampInt32(category))) [result addObject:ToNSString(f.name)];
	return result;
}

- (NSString *)nameOfFunction:(NSInteger)code { return ToNSString(_editor->FunctionName(ClampInt32(code))); }
- (NSInteger)keyCount { return _editor->KeyCount(); }
- (NSString *)nameOfKey:(NSInteger)key { return ToNSString(_editor->KeyName(ClampInt32(key))); }

- (NSInteger)functionOfKey:(NSInteger)key modifiers:(NSInteger)modifiers
{
	if (modifiers < 0 || 8 <= modifiers) return 0;
	return _editor->KeyFunction(ClampInt32(key), static_cast<std::uint8_t>(modifiers));
}

- (void)setFunction:(NSInteger)code ofKey:(NSInteger)key modifiers:(NSInteger)modifiers
{
	if (modifiers < 0 || 8 <= modifiers) return;
	_editor->SetKeyFunction(ClampInt32(key), static_cast<std::uint8_t>(modifiers), ClampInt32(code));
}

- (NSArray<NSString *> *)keysAssignedToFunction:(NSInteger)code
{
	NSMutableArray<NSString *> *result = [NSMutableArray array];
	for (const auto& name : _editor->AssignedKeys(ClampInt32(code))) [result addObject:ToNSString(name)];
	return result;
}

- (BOOL)importKeyBindFromPath:(NSString *)path message:(NSString **)message
{
	core::Text text;
	const bool ok = _editor->ImportKeyBind(ToText(path), text);
	if (message) *message = ToNSString(text);
	return ok ? YES : NO;
}

- (BOOL)exportKeyBindToPath:(NSString *)path message:(NSString **)message
{
	core::Text text;
	const bool ok = _editor->ExportKeyBind(ToText(path), text);
	if (message) *message = ToNSString(text);
	return ok ? YES : NO;
}

- (NSArray<ECMainMenuEntry *> *)mainMenuEntries
{
	NSMutableArray<ECMainMenuEntry *> *result = [NSMutableArray array];
	for (const auto& e : _editor->MainMenuEntries()) {
		[result addObject:[[ECMainMenuEntry alloc] initWithLevel:e.level isNode:e.isNode code:e.code
			name:ToNSString(e.name) accessKey:ToNSString(e.accessKey)]];
	}
	return result;
}

- (BOOL)mainMenuKeyParentheses { return _editor->MainMenuKeyParentheses() ? YES : NO; }

- (BOOL)setMainMenu:(NSArray<ECMainMenuEntry *> *)entries keyParentheses:(BOOL)keyParentheses
{
	std::vector<core::CommandSettingsEditor::MainMenuEntry> list;
	for (ECMainMenuEntry *e in entries) {
		list.push_back({ ClampInt32(e.level), e.isNode ? true : false, ClampInt32(e.code), ToText(e.name), ToText(e.accessKey) });
	}
	return _editor->SetMainMenu(list, keyParentheses) ? YES : NO;
}

- (void)initializeMainMenu { _editor->InitializeMainMenu(); }
- (NSString *)specialFunctionCategory { return ToNSString(_editor->SpecialFunctionCategory()); }

- (NSArray<NSNumber *> *)specialFunctionCodes
{
	NSMutableArray<NSNumber *> *result = [NSMutableArray array];
	for (const auto& f : _editor->SpecialFunctions()) [result addObject:@(f.code)];
	return result;
}

- (NSArray<NSString *> *)specialFunctionNames
{
	NSMutableArray<NSString *> *result = [NSMutableArray array];
	for (const auto& f : _editor->SpecialFunctions()) [result addObject:ToNSString(f.name)];
	return result;
}

- (BOOL)importMainMenuFromPath:(NSString *)path message:(NSString **)message
{
	core::Text text;
	const bool ok = _editor->ImportMainMenu(ToText(path), text);
	if (message) *message = ToNSString(text);
	return ok ? YES : NO;
}

- (BOOL)exportMainMenuToPath:(NSString *)path message:(NSString **)message
{
	core::Text text;
	const bool ok = _editor->ExportMainMenu(ToText(path), text);
	if (message) *message = ToNSString(text);
	return ok ? YES : NO;
}

- (NSInteger)customMenuCount { return _editor->CustomMenuCount(); }
- (NSInteger)maxCustomMenuItems { return _editor->MaxCustomMenuItems(); }
- (NSString *)displayNameOfCustomMenu:(NSInteger)menu { return ToNSString(_editor->CustomMenuDisplayName(ClampInt32(menu))); }
- (NSString *)nameOfCustomMenu:(NSInteger)menu { return ToNSString(_editor->CustomMenuName(ClampInt32(menu))); }
- (void)setName:(NSString *)name ofCustomMenu:(NSInteger)menu { _editor->SetCustomMenuName(ClampInt32(menu), ToText(name)); }
- (BOOL)customMenuIsSubmenu:(NSInteger)menu { return _editor->CustomMenuIsSubmenu(ClampInt32(menu)) ? YES : NO; }
- (void)setCustomMenu:(NSInteger)menu isSubmenu:(BOOL)on { _editor->SetCustomMenuIsSubmenu(ClampInt32(menu), on); }

- (NSArray<NSNumber *> *)codesOfCustomMenu:(NSInteger)menu
{
	NSMutableArray<NSNumber *> *result = [NSMutableArray array];
	for (const auto& item : _editor->CustomMenuItems(ClampInt32(menu))) [result addObject:@(item.code)];
	return result;
}

- (NSArray<NSString *> *)accessKeysOfCustomMenu:(NSInteger)menu
{
	NSMutableArray<NSString *> *result = [NSMutableArray array];
	for (const auto& item : _editor->CustomMenuItems(ClampInt32(menu))) {
		[result addObject:item.accessKey ? ToNSString(core::Text(1, item.accessKey)) : @""];
	}
	return result;
}

- (NSString *)menuLabelForFunction:(NSInteger)code name:(NSString *)name accessKey:(NSString *)accessKey withKeyString:(BOOL)withKeyString
{
	const core::Text key = ToText(accessKey);
	return ToNSString(_editor->MenuLabel(ClampInt32(code), ToText(name), key.empty() ? u'\0' : key[0], withKeyString == YES));
}

- (void)setCustomMenu:(NSInteger)menu codes:(NSArray<NSNumber *> *)codes accessKeys:(NSArray<NSString *> *)keys
{
	std::vector<core::CommandSettingsEditor::CustomMenuItem> items;
	for (NSUInteger i = 0; i < codes.count; ++i) {
		const core::Text key = i < keys.count ? ToText(keys[i]) : core::Text();
		items.push_back({ ClampInt32(codes[i].integerValue), key.empty() ? char16_t(0) : key[0] });
	}
	_editor->SetCustomMenuItems(ClampInt32(menu), items);
}

- (BOOL)importCustomMenuFromPath:(NSString *)path message:(NSString **)message
{
	core::Text text;
	const bool ok = _editor->ImportCustomMenu(ToText(path), text);
	if (message) *message = ToNSString(text);
	return ok ? YES : NO;
}

- (BOOL)exportCustomMenuToPath:(NSString *)path message:(NSString **)message
{
	core::Text text;
	const bool ok = _editor->ExportCustomMenu(ToText(path), text);
	if (message) *message = ToNSString(text);
	return ok ? YES : NO;
}

- (NSArray<NSNumber *> *)toolbarButtons
{
	NSMutableArray<NSNumber *> *result = [NSMutableArray array];
	for (const auto n : _editor->ToolbarButtons()) [result addObject:@(n)];
	return result;
}

- (BOOL)toolbarIsFlat { return _editor->ToolbarIsFlat() ? YES : NO; }

- (void)setToolbarButtons:(NSArray<NSNumber *> *)buttons flat:(BOOL)flat
{
	std::vector<std::int32_t> list;
	for (NSNumber *n in buttons) list.push_back(ClampInt32(n.integerValue));
	_editor->SetToolbar(list, flat);
}

- (NSInteger)kindOfToolbarButton:(NSInteger)number { return static_cast<NSInteger>(_editor->ToolbarButton(ClampInt32(number)).kind); }
- (NSInteger)functionOfToolbarButton:(NSInteger)number { return _editor->ToolbarButton(ClampInt32(number)).code; }
- (NSInteger)iconOfToolbarButton:(NSInteger)number { return _editor->ToolbarButton(ClampInt32(number)).icon; }
- (NSInteger)toolbarButtonForFunction:(NSInteger)code { return _editor->ToolbarButtonNumber(ClampInt32(code)); }
- (NSInteger)toolbarSeparatorButton { return _editor->ToolbarSeparatorNumber(); }
- (NSInteger)toolbarWrapButton { return _editor->ToolbarWrapNumber(); }

- (NSDictionary<NSString *, NSString *> *)iniValuesOfSection:(NSString *)section
{
	NSMutableDictionary<NSString *, NSString *> *result = [NSMutableDictionary dictionary];
	for (const auto& [key, value] : _editor->IniValues(ToText(section))) result[ToNSString(key)] = ToNSString(value);
	return result;
}

@end

// ---------------------------------------------------------------------------
// アウトライン解析（第 42 步）
// ---------------------------------------------------------------------------

static_assert(ECOutlineTypeDefault == static_cast<NSInteger>(core::OutlineType::Default));
static_assert(ECOutlineTypeCpp == static_cast<NSInteger>(core::OutlineType::Cpp));
static_assert(ECOutlineTypeBookmark == static_cast<NSInteger>(core::OutlineType::Bookmark));
static_assert(ECOutlineTypeList == static_cast<NSInteger>(core::OutlineType::List));
static_assert(ECOutlineSortZtoA == static_cast<NSInteger>(core::OutlineSort::ZtoA));

@implementation ECOutlineItem

- (instancetype)initWithItem:(const core::OutlineItem&)item
{
	self = [super init];
	if (self) {
		_line = item.line;
		_column = item.column;
		_layoutLine = item.layoutLine;
		_layoutColumn = item.layoutColumn;
		_name = ToNSString(item.name);
		_fileName = ToNSString(item.fileName);
		_info = item.info;
		_depth = item.depth;
	}
	return self;
}

@end

@implementation ECOutlineNode

- (instancetype)initWithNode:(const core::OutlineNode&)node
{
	self = [super init];
	if (self) {
		_label = ToNSString(node.label);
		_item = node.item;
		_order = node.order;
		_expanded = node.expanded ? YES : NO;
		NSMutableArray<ECOutlineNode *> *children = [NSMutableArray arrayWithCapacity:node.children.size()];
		for (const auto& child : node.children) [children addObject:[[ECOutlineNode alloc] initWithNode:child]];
		_children = children;
	}
	return self;
}

@end

@implementation ECOutlineRow

- (instancetype)initWithRow:(const core::OutlineRow&)row
{
	self = [super init];
	if (self) {
		_item = row.item;
		_line = row.line;
		_column = row.column;
		_name = ToNSString(row.name);
		_remark = ToNSString(row.remark);
	}
	return self;
}

@end

@implementation ECOutlineResult {
	core::OutlineResult _result;
}

- (instancetype)initWithResult:(core::OutlineResult)result
{
	self = [super init];
	if (self) {
		_result = std::move(result);
		NSMutableArray<ECOutlineItem *> *items = [NSMutableArray arrayWithCapacity:_result.items.size()];
		for (const auto& item : _result.items) [items addObject:[[ECOutlineItem alloc] initWithItem:item]];
		_items = items;
		[self update];
	}
	return self;
}

//! 并べ替えた後のツリー・リスト
- (void)update
{
	NSMutableArray<ECOutlineNode *> *tree = [NSMutableArray arrayWithCapacity:_result.tree.size()];
	for (const auto& node : _result.tree) [tree addObject:[[ECOutlineNode alloc] initWithNode:node]];
	_tree = tree;
	NSMutableArray<ECOutlineRow *> *rows = [NSMutableArray arrayWithCapacity:_result.rows.size()];
	for (const auto& row : _result.rows) [rows addObject:[[ECOutlineRow alloc] initWithRow:row]];
	_rows = rows;
	_columnTitles = @[ ToNSString(_result.columnTitles[0]), ToNSString(_result.columnTitles[1]),
					   ToNSString(_result.columnTitles[2]), ToNSString(_result.columnTitles[3]) ];
}

- (ECOutlineType)type { return static_cast<ECOutlineType>(_result.type); }
- (ECOutlineType)listType { return static_cast<ECOutlineType>(_result.listType); }
- (NSString *)title { return ToNSString(_result.title); }
- (NSString *)filePath { return ToNSString(_result.filePath); }
- (BOOL)isTree { return _result.isTree ? YES : NO; }
- (NSString *)clipText { return ToNSString(_result.clipText); }
- (ECOutlineSort)sort { return static_cast<ECOutlineSort>(_result.sort); }
- (NSInteger)sortColumn { return _result.sortColumn; }
- (BOOL)sortDescending { return _result.sortDescending ? YES : NO; }
- (BOOL)lineNumIsCRLF { return _result.lineNumIsCRLF ? YES : NO; }
- (BOOL)timedOut { return _result.timedOut ? YES : NO; }

- (void)sortTree:(ECOutlineSort)sort
{
	if (sort < ECOutlineSortDefault || ECOutlineSortZtoA < sort) return;
	core::SortOutlineTree(_result, static_cast<core::OutlineSort>(sort));
	[self update];
}

- (void)sortRowsByColumn:(NSInteger)column descending:(BOOL)descending
{
	core::SortOutlineRows(_result, ClampInt32(column), descending == YES);
	[self update];
}

- (NSInteger)itemAtLayoutLine:(NSInteger)layoutLine column:(NSInteger)layoutColumn
{
	return core::OutlineItemAt(_result, ClampInt32(layoutLine), ClampInt32(layoutColumn));
}

- (NSArray<NSNumber *> *)nodePathForItem:(NSInteger)item
{
	NSMutableArray<NSNumber *> *path = [NSMutableArray array];
	for (std::int32_t i : core::OutlineNodePath(_result, ClampInt32(item))) [path addObject:@(i)];
	return path;
}

@end

// ---------------------------------------------------------------------------
// Grep・Grep置換（第 43 步）
// ---------------------------------------------------------------------------

static_assert(ECGrepHistoryFile == static_cast<NSInteger>(core::GrepHistory::File));
static_assert(ECGrepHistoryExcludeFolder == static_cast<NSInteger>(core::GrepHistory::ExcludeFolder));

@interface ECGrepOptions ()
- (core::GrepOptions)coreOptions;
@end

@interface ECGrepSourceText ()
- (core::GrepSourceText)coreSource;
@end

@interface ECGrepResult ()
- (instancetype)initWithResult:(const core::GrepResult&)result;
@end

@interface ECGrepSession ()
- (core::Text)takeCoreOutput;
@end

@interface ECGrepDialogCheck ()
- (instancetype)initWithCheck:(const core::GrepDialogCheck&)check;
@end

@interface ECTagJumpTarget ()
- (instancetype)initWithTarget:(const core::TagJumpTarget&)target;
@end

@interface ECExpandParameterView ()
- (core::ExpandParameterView)coreView;
@end

@interface ECPrintSetting ()
- (instancetype)initWithCore:(const core::PrintSetting&)setting;
- (core::PrintSetting)coreSetting;
@end

@interface ECPrintLayout ()
//! layout の持ち主になる。owner（文書）は排版より長く持っておく
- (instancetype)initWithLayout:(core::PrintLayout *)layout owner:(id)owner;
@end

@interface ECFileTreeRoot ()
- (instancetype)initWithRoot:(const core::FileTreeRoot&)root;
@end

@interface ECFileTreeListing ()
- (instancetype)initWithListing:(const core::FileTreeListing&)listing;
@end

@implementation ECGrepOptions

- (instancetype)init
{
	self = [super init];
	if (self) {
		const core::GrepOptions defaults;
		_key = @"";
		_replacement = @"";
		_files = @"";
		_folders = @"";
		_charSet = defaults.charSet;
		_outputStyle = defaults.outputStyle;
		_outputLineType = defaults.outputLineType;
		_header = YES;
	}
	return self;
}

- (core::GrepOptions)coreOptions
{
	core::GrepOptions o;
	o.key = ToText(_key);
	o.replacement = ToText(_replacement);
	o.files = ToText(_files);
	o.folders = ToText(_folders);
	o.search.regularExpression = _regularExpression == YES;
	o.search.matchCase = _matchCase == YES;
	o.search.wholeWord = _wholeWord == YES;
	o.subFolder = _subFolder == YES;
	o.charSet = static_cast<core::Encoding>(_charSet);
	o.outputStyle = ClampInt32(_outputStyle);
	o.outputLineType = ClampInt32(_outputLineType);
	o.fileOnly = _fileOnly == YES;
	o.baseFolder = _baseFolder == YES;
	o.separateFolder = _separateFolder == YES;
	o.exceptFileRegexp = _exceptFileRegexp == YES;
	o.header = _header == YES;
	o.replace = _replace == YES;
	o.paste = _paste == YES;
	o.backup = _backup == YES;
	if (_pasteText) o.pasteText = ToText(_pasteText);
	return o;
}

@end

@implementation ECGrepSourceText

- (instancetype)init
{
	self = [super init];
	if (self) {
		_filePath = @"";
		_windowLabel = @"";
		_encoding = ECEncodingUTF8;
		_lines = @[];
	}
	return self;
}

- (core::GrepSourceText)coreSource
{
	core::GrepSourceText source;
	source.id = _sourceID;
	source.filePath = ToText(_filePath);
	source.windowLabel = ToText(_windowLabel);
	source.isGrep = _isGrep == YES;
	source.encoding = static_cast<core::Encoding>(_encoding);
	source.lines.reserve(_lines.count);
	for (NSString *line in _lines) source.lines.push_back(ToText(line));
	return source;
}

@end

@implementation ECGrepResult

- (instancetype)initWithResult:(const core::GrepResult&)result
{
	self = [super init];
	if (self) {
		_hitCount = result.hitCount;
		_cancelled = result.cancelled ? YES : NO;
		_errorMessage = ToNSString(result.errorMessage);
	}
	return self;
}

@end

@implementation ECGrepSession {
	std::unique_ptr<core::GrepSession> _session;
}

- (instancetype)initWithOptions:(ECGrepOptions *)options sources:(NSArray<ECGrepSourceText *> *)sources
{
	self = [super init];
	if (self) {
		std::vector<core::GrepSourceText> coreSources;
		for (ECGrepSourceText *source in sources) coreSources.push_back([source coreSource]);
		_session = std::make_unique<core::GrepSession>([options coreOptions], std::move(coreSources));
	}
	return self;
}

- (ECGrepResult *)run { return [[ECGrepResult alloc] initWithResult:_session->Run()]; }
- (void)cancel { _session->Cancel(); }
- (BOOL)realTimeView { return _session->IsRealTimeView() ? YES : NO; }
- (void)setRealTimeView:(BOOL)realTimeView { _session->SetRealTimeView(realTimeView == YES); }
- (BOOL)isRunning { return _session->IsRunning() ? YES : NO; }
- (NSString *)takeOutput { return ToNSString(_session->TakeOutput()); }
- (core::Text)takeCoreOutput { return _session->TakeOutput(); }
- (NSInteger)progressHitCount { return _session->Progress().hitCount; }
- (NSString *)progressFile { return ToNSString(_session->Progress().file); }
- (NSString *)progressFolder { return ToNSString(_session->Progress().folder); }

@end

@implementation ECGrepDialogCheck

- (instancetype)initWithCheck:(const core::GrepDialogCheck&)check
{
	self = [super init];
	if (self) {
		_error = ToNSString(check.error);
		_file = ToNSString(check.file);
		_folders = ToNSString(check.folders);
	}
	return self;
}

@end

@implementation ECTagJumpTarget

- (instancetype)initWithTarget:(const core::TagJumpTarget&)target
{
	self = [super init];
	if (self) {
		_path = ToNSString(target.path);
		_hasSourceID = target.sourceId ? YES : NO;
		_sourceID = target.sourceId.value_or(0);
		_line = target.line;
		_column = target.column;
	}
	return self;
}

@end

// ----- ファイルツリー -----

@implementation ECFileTreeItem

- (instancetype)init
{
	self = [super init];
	if (self) {
		_type = ECFileTreeItemTypeGrep;
		_path = @"";
		_label = @"";
		_file = @"*.*";
		_ignoreHidden = YES;
	}
	return self;
}

- (id)copyWithZone:(NSZone *)zone
{
	ECFileTreeItem *item = [[ECFileTreeItem allocWithZone:zone] init];
	item.type = _type;
	item.path = _path;
	item.label = _label;
	item.depth = _depth;
	item.file = _file;
	item.ignoreHidden = _ignoreHidden;
	item.ignoreReadOnly = _ignoreReadOnly;
	item.ignoreSystem = _ignoreSystem;
	return item;
}

@end

namespace {

ECFileTreeItem *ToFileTreeItem(const core::FileTreeItem& item)
{
	ECFileTreeItem *result = [[ECFileTreeItem alloc] init];
	result.type = static_cast<ECFileTreeItemType>(item.type);
	result.path = ToNSString(item.path);
	result.label = ToNSString(item.label);
	result.depth = item.depth;
	result.file = ToNSString(item.file);
	result.ignoreHidden = item.ignoreHidden;
	result.ignoreReadOnly = item.ignoreReadOnly;
	result.ignoreSystem = item.ignoreSystem;
	return result;
}

core::FileTreeItem FromFileTreeItem(ECFileTreeItem *item)
{
	core::FileTreeItem result;
	result.type = static_cast<core::FileTreeItemType>(item.type);
	result.path = ToText(item.path);
	result.label = ToText(item.label);
	result.depth = static_cast<std::int32_t>(item.depth);
	result.file = ToText(item.file);
	result.ignoreHidden = item.ignoreHidden;
	result.ignoreReadOnly = item.ignoreReadOnly;
	result.ignoreSystem = item.ignoreSystem;
	return result;
}

NSArray<ECFileTreeItem *> *ToFileTreeItems(const std::vector<core::FileTreeItem>& items)
{
	NSMutableArray<ECFileTreeItem *> *result = [NSMutableArray array];
	for (const auto& item : items) [result addObject:ToFileTreeItem(item)];
	return result;
}

std::vector<core::FileTreeItem> FromFileTreeItems(NSArray<ECFileTreeItem *> *items)
{
	std::vector<core::FileTreeItem> result;
	for (ECFileTreeItem *item in items) result.push_back(FromFileTreeItem(item));
	return result;
}

} // namespace

@interface ECFileTreeSetting ()
- (instancetype)initWithSetting:(const core::FileTreeSetting&)setting;
- (void)assign:(const core::FileTreeSetting&)setting;
- (core::FileTreeSetting)coreSetting;
@end

@implementation ECFileTreeSetting

- (instancetype)init
{
	self = [super init];
	if (self) {
		_project = YES;
		_defaultProjectIni = @"";
		_loadedIni = @"";
		_iniFolder = @"";
		_items = @[];
	}
	return self;
}

- (instancetype)initWithSetting:(const core::FileTreeSetting&)setting
{
	self = [super init];
	if (self) {
		[self assign:setting];
	}
	return self;
}

- (void)assign:(const core::FileTreeSetting&)setting
{
	_origin = static_cast<ECFileTreeSettingFrom>(setting.origin);
	_loadedFrom = static_cast<ECFileTreeSettingFrom>(setting.loadedFrom);
	_project = setting.project;
	_defaultProjectIni = ToNSString(setting.defaultProjectIni);
	_loadedIni = ToNSString(setting.loadedIni);
	_iniFolder = ToNSString(setting.iniFolder);
	_items = ToFileTreeItems(setting.items);
}

- (core::FileTreeSetting)coreSetting
{
	core::FileTreeSetting setting;
	setting.origin = static_cast<core::FileTreeSettingFrom>(_origin);
	setting.loadedFrom = static_cast<core::FileTreeSettingFrom>(_loadedFrom);
	setting.project = _project;
	setting.defaultProjectIni = ToText(_defaultProjectIni);
	setting.loadedIni = ToText(_loadedIni);
	setting.iniFolder = ToText(_iniFolder);
	setting.items = FromFileTreeItems(_items);
	return setting;
}

@end

@implementation ECFileTreeRoot

- (instancetype)initWithRoot:(const core::FileTreeRoot&)root
{
	self = [super init];
	if (self) {
		_itemIndex = root.itemIndex;
		_type = static_cast<ECFileTreeItemType>(root.type);
		_label = ToNSString(root.label);
		_path = ToNSString(root.path);
		_depth = root.depth;
	}
	return self;
}

@end

@implementation ECFileTreeListing

- (instancetype)initWithListing:(const core::FileTreeListing&)listing
{
	self = [super init];
	if (self) {
		_wildcardError = listing.wildcardError;
		NSMutableArray<NSString *> *folders = [NSMutableArray array];
		for (const auto& name : listing.folders) [folders addObject:ToNSString(name)];
		NSMutableArray<NSString *> *files = [NSMutableArray array];
		for (const auto& name : listing.files) [files addObject:ToNSString(name)];
		_folders = folders;
		_files = files;
	}
	return self;
}

@end

@implementation ECFileTree

+ (NSInteger)maxItems
{
	return core::kFileTreeMaxItems;
}

+ (ECFileTreeSetting *)loadSettingForType:(NSInteger)typeIndex folder:(NSString *)folder
{
	return [[ECFileTreeSetting alloc] initWithSetting:core::LoadFileTreeSetting(static_cast<std::int32_t>(typeIndex), ToText(folder))];
}

+ (BOOL)loadDefaultIni:(NSString *)path into:(ECFileTreeSetting *)setting
{
	core::FileTreeSetting s = [setting coreSetting];
	const bool ok = core::LoadFileTreeDefaultIni(s, ToText(path));
	[setting assign:s];
	return ok;
}

+ (NSArray<ECFileTreeRoot *> *)rootsOf:(ECFileTreeSetting *)setting folder:(NSString *)folder
{
	NSMutableArray<ECFileTreeRoot *> *roots = [NSMutableArray array];
	for (const auto& root : core::FileTreeRoots([setting coreSetting], ToText(folder))) {
		[roots addObject:[[ECFileTreeRoot alloc] initWithRoot:root]];
	}
	return roots;
}

+ (ECFileTreeListing *)listItem:(ECFileTreeItem *)item folder:(NSString *)folder
{
	return [[ECFileTreeListing alloc] initWithListing:core::ListFileTree(FromFileTreeItem(item), ToText(folder))];
}

+ (NSString *)saveSetting:(ECFileTreeSetting *)setting typeIndex:(NSInteger)typeIndex truncated:(BOOL *)truncated
{
	bool t = false;
	const auto error = core::SaveFileTreeSetting([setting coreSetting], static_cast<std::int32_t>(typeIndex), t);
	if (truncated) *truncated = t;
	return ToNSString(error);
}

+ (NSArray<ECFileTreeItem *> *)importFromPath:(NSString *)path
{
	const auto items = core::ImportFileTree(ToText(path));
	return items ? ToFileTreeItems(*items) : nil;
}

+ (NSString *)exportItems:(NSArray<ECFileTreeItem *> *)items toPath:(NSString *)path
{
	return ToNSString(core::ExportFileTree(ToText(path), FromFileTreeItems(items)));
}

@end

@implementation ECGrep

+ (NSArray<NSString *> *)historyOf:(ECGrepHistory)kind
{
	NSMutableArray<NSString *> *items = [NSMutableArray array];
	for (const auto& item : core::GrepHistoryItems(static_cast<core::GrepHistory>(kind))) [items addObject:ToNSString(item)];
	return items;
}

+ (void)addHistory:(NSString *)text kind:(ECGrepHistory)kind
{
	core::AddGrepHistory(static_cast<core::GrepHistory>(kind), ToText(text));
	SettingsChanged();
}

+ (NSDictionary<NSString *, NSString *> *)dialogDefaults
{
	const auto d = core::GetGrepDialogDefaults();
	return @{ @"file": ToNSString(d.file), @"folder": ToNSString(d.folder),
			  @"excludeFile": ToNSString(d.excludeFile), @"excludeFolder": ToNSString(d.excludeFolder) };
}

+ (NSString *)packFiles:(NSString *)file excludeFile:(NSString *)excludeFile excludeFolder:(NSString *)excludeFolder
{
	return ToNSString(core::PackGrepFiles(ToText(file), ToText(excludeFile), ToText(excludeFolder)));
}

+ (NSArray<NSString *> *)splitFolders:(NSString *)folders base:(NSString *)base
{
	NSMutableArray<NSString *> *items = [NSMutableArray array];
	for (const auto& item : core::SplitGrepFolders(ToText(folders), ToText(base))) [items addObject:ToNSString(item)];
	return items;
}

+ (NSString *)joinFolders:(NSArray<NSString *> *)folders
{
	std::vector<core::Text> items;
	for (NSString *folder in folders) items.push_back(ToText(folder));
	return ToNSString(core::JoinGrepFolders(items));
}

+ (nullable NSString *)foldersUp:(NSString *)folders base:(NSString *)base
{
	const auto up = core::GrepFoldersUp(ToText(folders), ToText(base));
	return up ? ToNSString(*up) : nil;
}

+ (ECGrepDialogCheck *)checkDialogFile:(NSString *)file excludeFile:(NSString *)excludeFile excludeFolder:(NSString *)excludeFolder
	folders:(NSString *)folders base:(NSString *)base fromThisText:(BOOL)fromThisText exceptFileRegexp:(BOOL)exceptFileRegexp
{
	return [[ECGrepDialogCheck alloc] initWithCheck:core::CheckGrepDialog(ToText(file), ToText(excludeFile), ToText(excludeFolder),
		ToText(folders), ToText(base), fromThisText == YES, exceptFileRegexp == YES)];
}

+ (NSString *)sourceToken:(uint64_t)sourceID { return ToNSString(core::GrepSourceToken(sourceID)); }
+ (NSInteger)outputTypeIndex { return core::GrepOutputTypeIndex(); }

@end

@implementation ECTagJumpListItem
- (instancetype)initWithItem:(const core::TagJumpListItem&)i
{
	if ((self = [super init])) {
		_keyword = ToNSString(i.keyword);
		_file = ToNSString(i.file);
		_line = i.line;
		_kind = ToNSString(i.kind);
		_note = ToNSString(i.note);
		_depth = i.depth;
		_hasBaseDir = i.hasBaseDir ? YES : NO;
	}
	return self;
}
@end

@implementation ECTagJumpList {
	std::unique_ptr<core::TagJumpList> _list;
}
- (instancetype)initWithBaseFilePath:(NSString *)path direct:(BOOL)direct
{
	if ((self = [super init])) {
		_list = std::make_unique<core::TagJumpList>(ToText(path), direct == YES);
	}
	return self;
}
- (NSInteger)findDirect:(NSString *)keyword { return _list->FindDirect(ToText(keyword)); }
- (void)find:(NSString *)keyword ignoreCase:(BOOL)icase partialMatch:(BOOL)partial newFind:(BOOL)newFind
{
	_list->Find(ToText(keyword), icase == YES, partial == YES, newFind == YES);
}
- (void)nextPage:(NSString *)keyword ignoreCase:(BOOL)icase partialMatch:(BOOL)partial { _list->NextPage(ToText(keyword), icase == YES, partial == YES); }
- (void)prevPage:(NSString *)keyword ignoreCase:(BOOL)icase partialMatch:(BOOL)partial { _list->PrevPage(ToText(keyword), icase == YES, partial == YES); }
- (NSArray<ECTagJumpListItem *> *)items
{
	NSMutableArray<ECTagJumpListItem *> *result = [NSMutableArray array];
	for (const auto& i : _list->Items()) [result addObject:[[ECTagJumpListItem alloc] initWithItem:i]];
	return result;
}
- (NSInteger)bestIndex { return _list->BestIndex(); }
- (BOOL)hasNextPage { return _list->HasNextPage() ? YES : NO; }
- (BOOL)hasPrevPage { return _list->HasPrevPage() ? YES : NO; }
- (NSString *)baseDirectory { return ToNSString(_list->BaseDirectory()); }
- (nullable NSString *)fullPathAtIndex:(NSInteger)index line:(NSInteger *)line
{
	if (!FitsInt32(index)) return nil;
	const auto t = _list->FullPathAndLine(static_cast<std::int32_t>(index));
	if (!t) return nil;
	if (line) *line = t->line;
	return ToNSString(t->path);
}
@end

@implementation ECKeywordHelp
- (instancetype)initWithHelp:(const core::Document::KeywordHelp&)h
{
	if ((self = [super init])) {
		_info = ToNSString(h.info);
		_dictionary = h.dictionary;
		_dictionaryPath = ToNSString(h.dictionaryPath);
		_line = h.line;
	}
	return self;
}
@end

static std::atomic<NSInteger> g_documentAliveCount{0};

namespace {

/*!
	文書。使うたびに、文字の幅をその文書のフォントで測るようにする（第 8 次全面测试 C9：タイプ別フォント。
	フォントが違う文書が一つのプロセスに混ざるため。もう切り替わっていれば比べるだけ）
*/
class DocumentHolder {
public:
	DocumentHolder& operator=(std::unique_ptr<core::Document> doc)
	{
		m_doc = std::move(doc);
		return *this;
	}
	core::Document* operator->() const
	{
		m_doc->UseLayoutFont();
		return m_doc.get();
	}
	core::Document& operator*() const { return *operator->(); }
	explicit operator bool() const { return m_doc != nullptr; }

private:
	std::unique_ptr<core::Document> m_doc;
};

} // namespace

@implementation ECDocument {
	DocumentHolder _doc;
}

- (nullable instancetype)init
{
	self = [super init];
	if (!self) return nil;
	_doc = core::Document::Create();
	if (!_doc) return nil;	// 核心库还没有启动
	++g_documentAliveCount;
	return self;
}

- (void)dealloc
{
	if (_doc) --g_documentAliveCount;
}

+ (NSInteger)aliveCountForTesting
{
	return g_documentAliveCount.load();
}

// ----- 打开、保存 -----

- (ECResult)openFileAtPath:(NSString *)path encoding:(ECEncoding)encoding
{
	return [self openFileAtPath:path encoding:encoding askUsePreviousEncoding:nil];
}

- (ECResult)openFileAtPath:(NSString *)path encoding:(ECEncoding)encoding
	askUsePreviousEncoding:(nullable BOOL (NS_NOESCAPE ^)(ECEncoding current, ECEncoding previous))ask
{
	if (!FitsInt32(encoding)) return ECResultInvalidArgument;
	core::OpenOptions options;
	options.encoding = static_cast<core::Encoding>(encoding);
	if (ask) {
		options.askUsePreviousEncoding = [ask](core::Encoding current, core::Encoding previous) {
			return ask(current, previous) == YES;
		};
	}
	options.progress = [self coreProgress];
	const auto result = _doc->Open(ToText(DocumentPath(path)), options);
	SettingsChanged();	// 核心库が「最近使ったファイル」に入れる
	return FromCore(result);
}

- (nullable ECRestoredView *)restoredView
{
	const auto v = _doc->GetRestoredView();
	return v ? [[ECRestoredView alloc] initWithView:*v] : nil;
}

- (void)addToRecentWithCaret:(ECPosition)caret viewTopLine:(NSInteger)viewTopLine
{
	if (!FitsInt32(viewTopLine)) return;
	_doc->AddToRecent(ToCore(caret), static_cast<std::int32_t>(viewTopLine));
	SettingsChanged();
}

- (void)fileMovedToPath:(NSString *)path caret:(ECPosition)caret viewTopLine:(NSInteger)viewTopLine updateHistory:(BOOL)updateHistory
{
	if (!FitsInt32(viewTopLine)) return;
	_doc->FileMoved(ToText(DocumentPath(path)), ToCore(caret), static_cast<std::int32_t>(viewTopLine), updateHistory == YES);
	if (updateHistory) SettingsChanged();
}

- (ECResult)openFileAtPath:(NSString *)path
{
	return [self openFileAtPath:path encoding:ECEncodingAutoDetect];
}

- (ECResult)saveToPath:(NSString *)path encoding:(ECEncoding)encoding bom:(BOOL)bom eol:(ECEol)eol
{
	if (!FitsInt32(encoding) || eol < ECEolNone || ECEolParagraphSeparator < eol) return ECResultInvalidArgument;
	core::SaveOptions options;
	options.encoding = static_cast<core::Encoding>(encoding);
	options.bom = (bom == YES);
	options.eol = static_cast<core::Eol>(eol);
	options.progress = [self coreProgress];
	[self setBackgroundSave:options];
	// 保存的写出交给别的线程、主线程处理事件的期间，这个对象（和核心库的文档）不能被释放
	__attribute__((objc_precise_lifetime)) ECDocument *keepAlive = self;
	return FromCore(keepAlive->_doc->SaveAs(ToText(DocumentPath(path)), options));
}

- (ECResult)saveToPath:(NSString *)path
{
	core::SaveOptions options;
	options.progress = [self coreProgress];
	[self setBackgroundSave:options];
	// 保存的写出交给别的线程、主线程处理事件的期间，这个对象（和核心库的文档）不能被释放
	__attribute__((objc_precise_lifetime)) ECDocument *keepAlive = self;
	return FromCore(keepAlive->_doc->SaveAs(ToText(DocumentPath(path)), options));
}

static NSInteger g_backgroundSaveAfterMs = 50;

+ (NSInteger)backgroundSaveAfterMs
{
	return g_backgroundSaveAfterMs;
}

+ (void)setBackgroundSaveAfterMs:(NSInteger)value
{
	g_backgroundSaveAfterMs = value;
}

//! backgroundSaveHandler → 核心库的 SaveOptions::background（没有设置时不交出去）
- (void)setBackgroundSave:(core::SaveOptions&)options
{
	void (^handler)(void (^)(void), NSInteger (^)(void)) = self.backgroundSaveHandler;
	if (!handler) return;
	options.backgroundAfterMs = static_cast<int>(g_backgroundSaveAfterMs);
	options.background = [handler](const std::function<void()>& work, const std::function<int()>& percent) {
		// 复制一份交给 block：handler 返回以后（例如只排了队还没有跑）再调用也安全（那时什么也不做）
		const std::function<void()> workCopy = work;
		const std::function<int()> percentCopy = percent;
		handler(^{ workCopy(); }, ^NSInteger { return percentCopy(); });
	};
}

//! progressHandler → 核心库的回调（没有设置时是空的）
- (core::ProgressCallback)coreProgress
{
	BOOL (^handler)(ECProgressPhase, NSInteger) = self.progressHandler;
	if (!handler) return nullptr;
	return [handler](core::ProgressPhase phase, int percent) {
		return handler(static_cast<ECProgressPhase>(phase), percent) == YES;
	};
}

- (ECResult)save
{
	return FromCore(_doc->Save());
}

- (ECSaveCheck *)checkSaveWithEncoding:(ECEncoding)encoding eol:(ECEol)eol
{
	core::SaveOptions options;
	if (FitsInt32(encoding)) options.encoding = static_cast<core::Encoding>(encoding);
	if (ECEolNone <= eol && eol <= ECEolParagraphSeparator) options.eol = static_cast<core::Eol>(eol);
	return [[ECSaveCheck alloc] initWithCheck:_doc->CheckSave(options)];
}

- (NSString *)path { return ToNSString(_doc->GetFileInfo().path); }
- (ECEncoding)encoding { return _doc->GetFileInfo().encoding; }
- (BOOL)hasBOM { return _doc->GetFileInfo().bom ? YES : NO; }
- (NSInteger)typeIndex { return _doc->GetFileInfo().typeIndex; }
- (NSString *)typeName { return ToNSString(_doc->GetFileInfo().typeName); }
- (BOOL)isModified { return _doc->IsModified() ? YES : NO; }
- (void)closeToUntitled { _doc->CloseToUntitled(); }
- (void)setEncoding:(ECEncoding)encoding bom:(BOOL)bom { _doc->SetEncoding(encoding, bom == YES); }
- (BOOL)isEncodingChanged { return _doc->IsEncodingChanged() ? YES : NO; }

// ----- 内容 -----

- (NSInteger)lineCount { return _doc->LineCount(); }
- (NSString *)text
{
	// 全文只复制一份：直接写进 NSString 自己拿走的内存（经过 core::Text 再转的话是两份，500 万行时多 0.9 GB）
	const std::size_t length = static_cast<std::size_t>(_doc->TextLength());
	if (length == 0) return @"";
	unichar *buffer = static_cast<unichar *>(malloc(length * sizeof(unichar)));
	if (!buffer) return @"";
	const std::size_t written = _doc->CopyText(reinterpret_cast<char16_t *>(buffer), length);
	return [[NSString alloc] initWithCharactersNoCopy:buffer length:written freeWhenDone:YES];
}

- (NSString *)lineAtIndex:(NSInteger)line
{
	return [self lineAtIndex:line withEol:NO];
}

- (NSString *)lineAtIndex:(NSInteger)line withEol:(BOOL)withEol
{
	if (!FitsInt32(line)) return @"";
	return ToNSString(_doc->GetLine(static_cast<std::int32_t>(line), withEol == YES));
}

- (NSUInteger)changeCount
{
	return static_cast<NSUInteger>(_doc->ChangeCount());
}

- (NSInteger)lengthOfLineAtIndex:(NSInteger)line
{
	if (!FitsInt32(line)) return 0;
	return _doc->LineLength(static_cast<std::int32_t>(line));
}

- (ECEol)eolOfLineAtIndex:(NSInteger)line
{
	if (!FitsInt32(line)) return ECEolNone;
	return static_cast<ECEol>(_doc->GetLineEol(static_cast<std::int32_t>(line)));
}

- (NSString *)textInRange:(ECRange)range
{
	if (!FitsInt32(range)) return @"";
	return ToNSString(_doc->GetText(ToCore(range)));
}

- (ECPosition)endPosition { return FromCore(_doc->EndPosition()); }
- (NSInteger)textLength { return static_cast<NSInteger>(_doc->TextLength()); }
- (NSInteger)offsetOfPosition:(ECPosition)position
{
	// 超出 int32 的行：文档末尾；超出的列：行末（核心库收到范围内）
	if (!FitsInt32(position.line)) return position.line < 0 ? 0 : static_cast<NSInteger>(_doc->TextLength());
	const core::Position p{ static_cast<std::int32_t>(position.line),
		static_cast<std::int32_t>(std::clamp<NSInteger>(position.column, 0, INT32_MAX)) };
	return static_cast<NSInteger>(_doc->OffsetOf(p));
}
- (ECPosition)positionAtOffset:(NSInteger)offset { return FromCore(_doc->PositionAtOffset(offset)); }

// ----- 编辑 -----

- (ECResult)replaceRange:(ECRange)range withText:(NSString *)text newEnd:(nullable ECPosition *)newEnd
{
	if (!FitsInt32(range)) return ECResultInvalidArgument;
	core::Position end;
	const core::Result r = _doc->Replace(ToCore(range), ToText(text), &end);
	if (newEnd && r == core::Result::Ok) *newEnd = FromCore(end);
	return FromCore(r);
}

- (ECResult)replaceRange:(ECRange)range withText:(NSString *)text
{
	return [self replaceRange:range withText:text newEnd:NULL];
}

- (ECResult)insertText:(NSString *)text at:(ECPosition)position
{
	return [self replaceRange:ECRange{ position, position } withText:text newEnd:NULL];
}

- (ECResult)deleteRange:(ECRange)range
{
	return [self replaceRange:range withText:@"" newEnd:NULL];
}

- (void)beginEdit { _doc->BeginEdit(); }
- (void)endEdit { _doc->EndEdit(); }
- (NSInteger)editDepth { return _doc->EditDepth(); }
- (void)appendMoveCaret:(ECPosition)caret { _doc->AppendMoveCaret(ToCore(caret)); }
- (void)setUndoCaret:(ECPosition)caret { _doc->SetUndoCaret(ToCore(caret)); }
- (void)recordCaretStep:(ECPosition)caret { _doc->RecordCaretStep(ToCore(caret)); }
- (void)markModified { _doc->MarkModified(); }
- (void)insertEmptyAt:(ECPosition)position { _doc->InsertEmpty(ToCore(position)); }
- (BOOL)canUndo { return _doc->CanUndo() ? YES : NO; }
- (BOOL)canRedo { return _doc->CanRedo() ? YES : NO; }
- (BOOL)hasOpenEdit { return _doc->HasOpenEdit() ? YES : NO; }
- (ECResult)undo { return FromCore(_doc->Undo()); }
- (ECResult)redo { return FromCore(_doc->Redo()); }

- (ECResult)undoReturningCaret:(ECPosition *)caret
{
	core::Position p{};
	const auto r = _doc->Undo(&p);
	if (caret) *caret = FromCore(p);
	return FromCore(r);
}

- (ECResult)redoReturningCaret:(ECPosition *)caret
{
	core::Position p{};
	const auto r = _doc->Redo(&p);
	if (caret) *caret = FromCore(p);
	return FromCore(r);
}

- (ECEol)newLineEol { return static_cast<ECEol>(_doc->GetNewLineEol()); }

- (void)setNewLineEol:(ECEol)eol
{
	if (eol < ECEolNone || ECEolParagraphSeparator < eol) return;
	_doc->SetNewLineEol(static_cast<core::Eol>(eol));
}

// ----- 查找、替换 -----

- (BOOL)findPattern:(NSString *)pattern from:(ECPosition)from backward:(BOOL)backward options:(ECSearchOptions)options range:(ECRange *)outRange
{
	if (!FitsInt32(from.line) || !FitsInt32(from.column)) return NO;
	const auto found = _doc->Find(ToText(pattern), ToCore(from),
								  backward ? core::SearchDirection::Backward : core::SearchDirection::Forward,
								  ToCore(options));
	if (!found) return NO;
	if (outRange) *outRange = FromCore(*found);
	return YES;
}

- (NSInteger)replaceAllPattern:(NSString *)pattern with:(NSString *)replacement options:(ECSearchOptions)options
{
	return _doc->ReplaceAll(ToText(pattern), ToText(replacement), ToCore(options));
}

- (NSString *)lastSearchError { return ToNSString(_doc->GetLastSearchError()); }
- (BOOL)lastSearchTimedOut { return _doc->LastSearchTimedOut() ? YES : NO; }

static ECSearchResult *MakeResult(const core::SearchResult& r)
{
	return [[ECSearchResult alloc] initWithStatus:r.status next:core::SearchStatus::NotFound count:0 view:r.view error:r.error];
}

static ECSearchResult *MakeResult(const core::ReplaceResult& r)
{
	ECSearchResult *result = [[ECSearchResult alloc] initWithStatus:r.status next:r.next count:r.count view:r.view error:r.error];
	result.canceled = r.canceled;
	result.timedOut = r.timedOut;
	return result;
}

static bool FitsInt32(const ECSearchView& v)
{
	return FitsInt32(v.caret.line) && FitsInt32(v.caret.column) && (!v.hasSelection || FitsInt32(v.selection));
}

static ECSearchResult *InvalidViewResult()
{
	return [[ECSearchResult alloc] initWithStatus:core::SearchStatus::NotFound next:core::SearchStatus::NotFound count:0
											 view:core::SearchView{} error:core::Text()];
}

- (ECSearchResult *)searchNext:(NSString *)key options:(ECSearchOptions)options view:(ECSearchView)view searchAll:(BOOL)searchAll
{
	if (!FitsInt32(view)) return InvalidViewResult();
	return MakeResult(_doc->SearchNext(ToText(key), ToCore(options), ToCore(view), searchAll == YES));
}

- (ECSearchResult *)searchPrev:(NSString *)key options:(ECSearchOptions)options view:(ECSearchView)view searchAll:(BOOL)searchAll
{
	if (!FitsInt32(view)) return InvalidViewResult();
	return MakeResult(_doc->SearchPrev(ToText(key), ToCore(options), ToCore(view), searchAll == YES));
}

- (ECSearchResult *)replaceNext:(NSString *)key with:(NSString *)replacement options:(ECReplaceOptions)options view:(ECSearchView)view
{
	if (!FitsInt32(view)) return InvalidViewResult();
	return MakeResult(_doc->ReplaceNext(ToText(key), ToText(replacement), ToCore(options), ToCore(view)));
}

- (ECSearchResult *)replaceAll:(NSString *)key with:(NSString *)replacement options:(ECReplaceOptions)options view:(ECSearchView)view
{
	if (!FitsInt32(view)) return InvalidViewResult();
	return MakeResult(_doc->ReplaceAll(ToText(key), ToText(replacement), ToCore(options), ToCore(view)));
}

- (ECSearchResult *)replaceAll:(NSString *)key with:(NSString *)replacement options:(ECReplaceOptions)options view:(ECSearchView)view
					  progress:(BOOL (NS_NOESCAPE ^)(NSInteger count, NSInteger line, NSInteger lineCount))progress
{
	if (!FitsInt32(view)) return InvalidViewResult();
	core::ReplaceOptions o = ToCore(options);
	if (progress) {
		o.progress = [progress](std::int32_t count, std::int32_t line, std::int32_t lineCount) {
			return progress(count, line, lineCount) == YES;
		};
	}
	return MakeResult(_doc->ReplaceAll(ToText(key), ToText(replacement), o, ToCore(view)));
}

+ (void)setReplaceAllPathForTest:(NSInteger)path
{
	core::Document::SetReplaceAllPathForTest(path == 1 ? core::Document::ReplaceAllPath::Slow
											 : path == 2 ? core::Document::ReplaceAllPath::Fast : core::Document::ReplaceAllPath::Auto);
}

+ (NSInteger)lastReplaceAllFastCountForTest
{
	return core::Document::LastReplaceAllFastCountForTest();
}

static core::ReplaceLayoutView ToCore(const ECReplaceLayoutView& v)
{
	core::ReplaceLayoutView r;
	r.caret = ToCore(v.caret);
	r.caretLogic = ToCore(v.caretLogic);
	r.selected = v.selected;
	r.box = v.box;
	r.selectFrom = ToCore(v.selectFrom);
	r.selectTo = ToCore(v.selectTo);
	return r;
}

static ECReplaceLayoutView FromCore(const core::ReplaceLayoutView& v)
{
	ECReplaceLayoutView r;
	r.caret = ECLayoutPosition{ v.caret.line, v.caret.x };
	r.caretLogic = FromCore(v.caretLogic);
	r.selected = v.selected;
	r.box = v.box;
	r.selectFrom = ECLayoutPosition{ v.selectFrom.line, v.selectFrom.x };
	r.selectTo = ECLayoutPosition{ v.selectTo.line, v.selectTo.x };
	return r;
}

static ECSearchResult *MakeResult(const core::ReplaceLayoutResult& r)
{
	core::SearchView view;	// 使わない（layoutView を使う）
	view.caret = r.view.caretLogic;
	ECSearchResult *result = [[ECSearchResult alloc] initWithStatus:r.status next:r.next count:r.count view:view error:r.error];
	result.canceled = r.canceled;
	result.timedOut = r.timedOut;
	result.layoutView = FromCore(r.view);
	result.searchedFrom = FromCore(r.searchedFrom);
	result.searchedAgainFrom = FromCore(r.searchedAgainFrom);
	return result;
}

- (ECSearchResult *)replaceAllLayout:(NSString *)key with:(NSString *)replacement options:(ECReplaceOptions)options
								view:(ECReplaceLayoutView)view clip:(ECClipboardKind)clip
							progress:(BOOL (NS_NOESCAPE ^)(NSInteger count, NSInteger line, NSInteger lineCount))progress
{
	core::ReplaceOptions o = ToCore(options);
	if (progress) {
		o.progress = [progress](std::int32_t count, std::int32_t line, std::int32_t lineCount) {
			return progress(count, line, lineCount) == YES;
		};
	}
	return MakeResult(_doc->ReplaceAllLayout(ToText(key), ToText(replacement), o, ToCore(view), static_cast<core::ClipboardKind>(clip)));
}

- (ECSearchResult *)replaceNextLayout:(NSString *)key with:(NSString *)replacement options:(ECReplaceOptions)options
								 view:(ECReplaceLayoutView)view clip:(ECClipboardKind)clip
{
	return MakeResult(_doc->ReplaceNextLayout(ToText(key), ToText(replacement), ToCore(options), ToCore(view),
											  static_cast<core::ClipboardKind>(clip)));
}

- (BOOL)jumpPosition:(ECJumpOptions)options position:(ECPosition *)outPosition
{
	core::JumpOptions o;
	o.lineNumber = static_cast<std::int32_t>(std::clamp<NSInteger>(options.lineNumber, INT32_MIN, INT32_MAX));
	o.lineNumIsCRLF = options.lineNumIsCRLF;
	o.plsql = options.plsql;
	o.plsqlBlockFirstLine = static_cast<std::int32_t>(std::clamp<NSInteger>(options.plsqlBlockFirstLine, INT32_MIN, INT32_MAX));
	const auto p = _doc->JumpPosition(o);
	if (!p) return NO;
	if (outPosition) *outPosition = FromCore(*p);
	return YES;
}

- (BOOL)wordRangeAt:(ECPosition)position range:(ECRange *)outRange
{
	if (!FitsInt32(position.line) || !FitsInt32(position.column)) return NO;
	const auto r = _doc->WordRangeAt(ToCore(position));
	if (!r) return NO;
	if (outRange) *outRange = FromCore(*r);
	return YES;
}

- (nullable NSString *)urlAt:(ECPosition)position range:(nullable ECRange *)outRange
{
	if (!FitsInt32(position.line) || !FitsInt32(position.column)) return nil;
	core::Text open;
	const auto r = _doc->UrlRangeAt(ToCore(position), &open);
	if (!r) return nil;
	if (outRange) *outRange = FromCore(*r);
	return ToNSString(open);
}

- (BOOL)wordMoveTargetFrom:(ECPosition)position left:(BOOL)left position:(ECPosition *)outPosition
{
	if (!FitsInt32(position.line) || !FitsInt32(position.column)) return NO;
	const auto p = _doc->WordMoveTarget(ToCore(position), left == YES);
	if (!p) return NO;
	if (outPosition) *outPosition = FromCore(*p);
	return YES;
}

- (NSInteger)paragraphTargetFromLine:(NSInteger)line next:(BOOL)next
{
	if (!FitsInt32(line)) return -1;
	const auto y = _doc->ParagraphTarget(static_cast<std::int32_t>(line), next == YES);
	return y ? *y : -1;
}

- (BOOL)modifiedLineTargetFrom:(ECPosition)position next:(BOOL)next position:(ECPosition *)outPosition wrapped:(BOOL *)outWrapped
{
	if (!FitsInt32(position.line) || !FitsInt32(position.column)) return NO;
	const auto j = _doc->ModifiedLineTarget(ToCore(position), next == YES);
	if (!j) return NO;
	if (outPosition) *outPosition = FromCore(j->position);
	if (outWrapped) *outWrapped = j->wrapped ? YES : NO;
	return YES;
}

- (NSInteger)indentEndInLine:(NSInteger)line from:(NSInteger)from to:(NSInteger)to
{
	if (!FitsInt32(line) || !FitsInt32(from) || !FitsInt32(to)) return from;
	return _doc->IndentEnd(static_cast<std::int32_t>(line), static_cast<std::int32_t>(from), static_cast<std::int32_t>(to));
}

// ----- 模式（第 34 步） -----

- (BOOL)insertMode { return _doc->IsInsertMode() ? YES : NO; }
- (void)setInsertMode:(BOOL)insertMode { _doc->SetInsertMode(insertMode == YES); }

- (ECResult)overwriteText:(NSString *)text at:(ECPosition)position newCaret:(ECPosition *)newCaret
{
	if (!FitsInt32(position.line) || !FitsInt32(position.column)) return ECResultInvalidArgument;
	core::Position caret{};
	const core::Result r = _doc->OverwriteText(ToCore(position), ToText(text), &caret);
	if (newCaret) *newCaret = FromCore(caret);
	return FromCore(r);
}

- (NSInteger)wrapWindowWidthColumnsForWidth:(NSInteger)width
{
	const auto columns = _doc->WrapWindowWidthColumns(static_cast<std::int32_t>(std::clamp<NSInteger>(width, 0, INT32_MAX)));
	return columns ? *columns : -1;
}

- (NSInteger)wrapWindowWidthActionForWidth:(NSInteger)width columns:(NSInteger *)columns
{
	const auto action = _doc->WrapWindowWidthAction(static_cast<std::int32_t>(std::clamp<NSInteger>(width, 0, INT32_MAX)));
	if (columns) *columns = action.columns;
	return action.kind;
}

- (NSArray<ECSearchMark *> *)searchMarksInLine:(NSInteger)line key:(NSString *)key options:(ECSearchOptions)options
{
	if (!FitsInt32(line)) return @[];
	const auto marks = _doc->SearchMarks(static_cast<std::int32_t>(line), ToText(key), ToCore(options));
	NSMutableArray<ECSearchMark *> *r = [NSMutableArray arrayWithCapacity:marks.size()];
	for (const auto& m : marks) [r addObject:[[ECSearchMark alloc] initWithMark:m]];
	return r;
}

- (NSArray<ECSyntaxColorRun *> *)syntaxColorsInLine:(NSInteger)line
{
	if (!FitsInt32(line)) return @[];
	const auto runs = _doc->SyntaxColors(static_cast<std::int32_t>(line));
	NSMutableArray<ECSyntaxColorRun *> *r = [NSMutableArray arrayWithCapacity:runs.size()];
	for (const auto& run : runs) [r addObject:[[ECSyntaxColorRun alloc] initWithRun:run]];
	return r;
}

- (NSArray<ECSyntaxColorRun *> *)syntaxColorsInLine:(NSInteger)line limit:(NSInteger)limit scannedTo:(NSInteger *)scannedTo
{
	if (scannedTo) *scannedTo = NSIntegerMax;
	if (!FitsInt32(line)) return @[];
	const std::int32_t coreLimit = (limit < 0 || !FitsInt32(limit)) ? -1 : static_cast<std::int32_t>(limit);
	std::int32_t scanned = 0;
	const auto runs = _doc->SyntaxColors(static_cast<std::int32_t>(line), coreLimit, &scanned);
	// 整行都算了（算到的位置不小于要求的位置时可能正好是行尾：再问一次行长太贵，用「没到 limit」判断）
	if (scannedTo) *scannedTo = (coreLimit < 0 || scanned < coreLimit) ? NSIntegerMax : scanned;
	NSMutableArray<ECSyntaxColorRun *> *r = [NSMutableArray arrayWithCapacity:runs.size()];
	for (const auto& run : runs) [r addObject:[[ECSyntaxColorRun alloc] initWithRun:run]];
	return r;
}

- (void)beginColoring { _doc->BeginColoring(); }

- (BOOL)hasSlowRegexKeyword { return _doc->HasSlowRegexKeyword() ? YES : NO; }

// ----- 命令 -----

- (ECResult)executeCommand:(ECCommand)command
{
	if (!FitsInt32(command)) return ECResultNotSupported;
	return FromCore(_doc->ExecuteCommand(static_cast<core::FunctionCode>(command)));
}

- (BOOL)isCommandEnabled:(ECCommand)command
{
	if (!FitsInt32(command)) return NO;
	return _doc->IsCommandEnabled(static_cast<core::FunctionCode>(command)) ? YES : NO;
}

- (BOOL)isCommandChecked:(ECCommand)command
{
	if (!FitsInt32(command)) return NO;
	return _doc->IsCommandChecked(static_cast<core::FunctionCode>(command)) ? YES : NO;
}

+ (BOOL)isCommandSupported:(ECCommand)command
{
	if (!FitsInt32(command)) return NO;
	return core::Document::IsCommandSupported(static_cast<core::FunctionCode>(command)) ? YES : NO;
}

// ----- 排版（第 27 步） -----

- (ECViewSettings *)viewSettings
{
	return [[ECViewSettings alloc] initWithSettings:_doc->GetViewSettings()];
}

- (BOOL)setWrapMethod:(ECWrapMethod)method columns:(NSInteger)columns
{
	if (method < ECWrapMethodNone || ECWrapMethodWindowWidth < method) return NO;
	const auto nColumns = static_cast<std::int32_t>(std::clamp<NSInteger>(columns, 0, INT32_MAX));
	return _doc->SetWrap(static_cast<core::WrapMethod>(method), nColumns, [self coreProgress]) ? YES : NO;
}

- (NSInteger)tabWidth
{
	return _doc->TabWidth();
}

- (NSInteger)changeTabWidth:(NSInteger)columns
{
	return _doc->ChangeTabWidth(static_cast<std::int32_t>(std::clamp<NSInteger>(columns, INT32_MIN, INT32_MAX)));
}

- (NSInteger)wrapColumnsForWidth:(NSInteger)width
{
	return _doc->WrapColumnsForWidth(static_cast<std::int32_t>(std::clamp<NSInteger>(width, 0, INT32_MAX)));
}

- (void)relayout { _doc->Relayout(); }

- (nullable ECTypeFont *)typeFont
{
	const auto font = _doc->GetTypeFont();
	return font ? [[ECTypeFont alloc] initWithFont:*font] : nil;
}

- (BOOL)usesTypeFont { return _doc->GetTypeFont().has_value() ? YES : NO; }

- (BOOL)setOwnLayoutFontName:(nullable NSString *)name size:(NSInteger)size
{
	if (!FitsInt32(size)) return NO;
	return _doc->SetOwnLayoutFont(ToText(name), static_cast<std::int32_t>(size)) ? YES : NO;
}
- (BOOL)applyTypeSettingChange:(NSInteger)typeIndex { return _doc->ApplyTypeSettingChange(static_cast<std::int32_t>(typeIndex)) ? YES : NO; }
- (BOOL)applyTypeListChange { return _doc->ApplyTypeListChange() ? YES : NO; }
- (BOOL)changeTypeTemporarily:(NSInteger)typeIndex { return _doc->ChangeTypeTemporarily(static_cast<std::int32_t>(typeIndex)) ? YES : NO; }
- (void)setEncodingWhenCreate:(ECEncoding)encoding { _doc->SetEncodingWhenCreate(encoding); }

- (NSInteger)layoutLineCount { return _doc->LayoutLineCount(); }

- (ECLayoutLine)layoutLineAtIndex:(NSInteger)line
{
	if (!FitsInt32(line)) return ECLayoutLine{};
	const core::LayoutLine l = _doc->GetLayoutLine(static_cast<std::int32_t>(line));
	return ECLayoutLine{ FromCore(l.start), l.length, static_cast<ECEol>(l.eol), l.indent };
}

- (NSArray<NSNumber *> *)charPositionsOfLayoutLine:(NSInteger)line
{
	if (!FitsInt32(line)) return @[ @0 ];
	const auto positions = _doc->GetLayoutCharPositions(static_cast<std::int32_t>(line));
	NSMutableArray<NSNumber *> *result = [NSMutableArray arrayWithCapacity:positions.size()];
	for (const auto x : positions) [result addObject:@(x)];
	return result;
}

- (NSData *)charPositionDataOfLayoutLine:(NSInteger)line
{
	std::vector<std::int32_t> positions{ 0 };
	if (FitsInt32(line)) positions = _doc->GetLayoutCharPositions(static_cast<std::int32_t>(line));
	return [NSData dataWithBytes:positions.data() length:positions.size() * sizeof(std::int32_t)];
}

- (ECLayoutPosition)layoutPositionOf:(ECPosition)position
{
	if (!FitsInt32(position.line) || !FitsInt32(position.column)) return ECLayoutPosition{};
	const core::LayoutPosition p = _doc->LogicToLayout(ToCore(position));
	return ECLayoutPosition{ p.line, p.x };
}

- (ECPosition)logicPositionOf:(ECLayoutPosition)position
{
	if (!FitsInt32(position.line) || !FitsInt32(position.x)) return ECPosition{};
	const core::Position p = _doc->LayoutToLogic(core::LayoutPosition{ static_cast<std::int32_t>(position.line), static_cast<std::int32_t>(position.x) });
	return FromCore(p);
}

- (ECLogicPositionEx)logicPositionExOf:(ECLayoutPosition)position
{
	if (!FitsInt32(position.line) || !FitsInt32(position.x)) return ECLogicPositionEx{ ECPosition{}, 0, 1 };
	const core::LogicPositionEx p = _doc->LayoutToLogicEx(core::LayoutPosition{ static_cast<std::int32_t>(position.line), static_cast<std::int32_t>(position.x) });
	return ECLogicPositionEx{ FromCore(p.position), p.ext, p.haba };
}

- (ECLayoutPosition)layoutPositionOfEx:(ECLogicPositionEx)position
{
	if (!FitsInt32(position.position.line) || !FitsInt32(position.position.column) || !FitsInt32(position.ext) || !FitsInt32(position.haba)) {
		return ECLayoutPosition{};
	}
	const core::LayoutPosition p = _doc->LogicToLayoutEx(core::LogicPositionEx{ ToCore(position.position),
		static_cast<std::int32_t>(position.ext), static_cast<std::int32_t>(position.haba) });
	return ECLayoutPosition{ p.line, p.x };
}

- (NSInteger)charWidth { return _doc->CharWidth(); }

- (ECCaretStatus *)caretStatusAt:(ECLayoutPosition)caret
{
	if (!FitsInt32(caret.line) || !FitsInt32(caret.x)) caret = ECLayoutPosition{};
	return [[ECCaretStatus alloc] initWithStatus:_doc->GetCaretStatus(core::LayoutPosition{ static_cast<std::int32_t>(caret.line), static_cast<std::int32_t>(caret.x) })];
}

- (ECCharCodes *)charCodesAt:(ECLayoutPosition)caret
{
	if (!FitsInt32(caret.line) || !FitsInt32(caret.x)) return nil;
	const auto codes = _doc->GetCharCodes(core::LayoutPosition{ static_cast<std::int32_t>(caret.line), static_cast<std::int32_t>(caret.x) });
	return codes ? [[ECCharCodes alloc] initWithCodes:*codes] : nil;
}
- (NSInteger)layoutWidth { return _doc->LayoutWidth(); }
- (NSInteger)rightEdgeForScrollBarWithExtraRight:(NSInteger)extraRight
{
	return _doc->RightEdgeForScrollBar(static_cast<std::int32_t>(std::clamp<NSInteger>(extraRight, 0, INT32_MAX)));
}
- (NSInteger)wrapOverhang { return _doc->WrapOverhang(); }

- (ECColorSetting)colorFor:(ECColorIndex)index
{
	if (index < 0 || index > 255) return ECColorSetting{};
	const core::ColorSetting c = _doc->GetColor(static_cast<core::ColorIndex>(index));
	return ECColorSetting{ c.display, c.bold, c.underline, c.text, c.back };
}

- (BOOL)isLineModified:(NSInteger)line
{
	if (!FitsInt32(line)) return NO;
	return _doc->IsLineModified(static_cast<std::int32_t>(line)) ? YES : NO;
}

// ----- 编辑命令（第 29 步） -----


- (ECEditSettings)editSettings
{
	const core::EditSettings e = _doc->GetEditSettings();
	return ECEditSettings{ e.copyWithoutSelection, e.lineModePaste, e.clearSelectionAfterCopy, e.autoColumnPaste,
						   e.convertEolOnPaste, e.addEolAtWrapOnCopy, e.insertSpacesForTab, e.autoIndent, e.boxSelectLock,
						   e.smartIndentCpp, e.smartIndentUndoSeparate, e.rtrimPrevLine };
}

- (NSString *)copyTextInRange:(ECRange)range { return ToNSString(_doc->GetCopyText(ToCore(range))); }
- (BOOL)copyTextInRange:(ECRange)range reaches:(NSInteger)limit
{
	return _doc->CopyTextReaches(ToCore(range), static_cast<std::size_t>(std::max<NSInteger>(0, limit)));
}
- (NSString *)boxText:(ECBoxRange)box { return ToNSString(_doc->GetBoxText(ToCore(box))); }
- (NSString *)copyTextOfLayoutLine:(NSInteger)line { return ToNSString(_doc->GetLayoutLineCopyText(ClampInt32(line))); }
- (NSString *)copyTextInRange:(ECRange)range addEolAtWrap:(BOOL)addEolAtWrap newEol:(ECEol)newEol quote:(nullable NSString *)quote lineNumber:(BOOL)lineNumber
{
	return ToNSString(_doc->GetCopyText(ToCore(range), addEolAtWrap, static_cast<core::Eol>(newEol), quote != nil,
										quote ? ToText(quote) : core::Text(), lineNumber));
}
- (NSString *)copyTextOfLayoutLine:(NSInteger)line addEolAtWrap:(BOOL)addEolAtWrap newEol:(ECEol)newEol
{
	return ToNSString(_doc->GetLayoutLineCopyText(ClampInt32(line), addEolAtWrap, static_cast<core::Eol>(newEol)));
}
- (void)allLinesSelectionFrom:(ECLayoutPosition)from to:(ECLayoutPosition)to box:(BOOL)box newFrom:(ECLayoutPosition *)newFrom newTo:(ECLayoutPosition *)newTo
{
	core::LayoutPosition f, t;
	_doc->GetAllLinesSelection(ToCore(from), ToCore(to), box, f, t);
	if (newFrom) *newFrom = ECLayoutPosition{ f.line, f.x };
	if (newTo) *newTo = ECLayoutPosition{ t.line, t.x };
}
- (NSString *)colorHtmlFrom:(ECLayoutPosition)from to:(ECLayoutPosition)to box:(BOOL)box lineNumber:(BOOL)lineNumber searchKey:(nullable NSString *)searchKey searchOptions:(ECSearchOptions)searchOptions
{
	return ToNSString(_doc->GetColorHtml(ToCore(from), ToCore(to), box, lineNumber, searchKey ? ToText(searchKey) : core::Text(),
										 ToCore(searchOptions)));
}
- (nullable NSString *)clipboardDecode:(NSData *)data mode:(NSInteger)mode endMode:(NSInteger)endMode
{
	const auto text = _doc->ClipboardDecode(std::string(static_cast<const char*>(data.bytes), data.length), ClampInt32(mode), ClampInt32(endMode));
	if (!text) return nil;
	return ToNSString(*text);
}

- (ECLayoutPosition)insertText:(NSString *)text atLayout:(ECLayoutPosition)position
{
	const core::LayoutPosition p = _doc->InsertAtLayout(ToCore(position), ToText(text));
	return ECLayoutPosition{ p.line, p.x };
}

- (ECPosition)deleteBox:(ECBoxRange)box { return FromCore(_doc->DeleteBox(ToCore(box))); }

- (void)pasteBox:(NSString *)text at:(ECLayoutPosition)position { _doc->PasteBox(ToCore(position), ToText(text)); }

- (ECBoxRange)indentBox:(ECBoxRange)box text:(NSString *)text kind:(ECIndentKind)kind caret:(nullable ECPosition *)caret
{
	// 宽度 0 的 TAB、SPACE 缩进不移动光标，caret 保持原样
	core::Position c = caret ? ToCore(*caret) : core::Position{};
	const core::BoxRange b = _doc->IndentBox(ToCore(box), ToText(text), static_cast<core::IndentKind>(kind), caret ? &c : nullptr);
	if (caret) *caret = FromCore(c);
	return ECBoxRange{ b.top, b.bottom, b.left, b.right };
}

- (NSInteger)indentLinesFrom:(NSInteger)top to:(NSInteger)bottom text:(NSString *)text
{
	return _doc->IndentLines(ClampInt32(top), ClampInt32(bottom), ToText(text));
}

- (NSInteger)unindentLinesFrom:(NSInteger)top to:(NSInteger)bottom character:(unichar)character
{
	return _doc->UnindentLines(ClampInt32(top), ClampInt32(bottom), static_cast<char16_t>(character));
}

- (NSString *)tabTextAt:(NSInteger)x { return ToNSString(_doc->TabText(ClampInt32(x))); }
- (NSString *)autoIndentTextAt:(ECPosition)caret { return ToNSString(_doc->AutoIndentText(ToCore(caret))); }
- (BOOL)smartIndentCppAt:(ECPosition)caret character:(unichar)character newCaret:(ECPosition *)newCaret
{
	const std::optional<core::Position> p = _doc->SmartIndentCpp(ToCore(caret), static_cast<char16_t>(character));
	if (!p) return NO;
	if (newCaret) *newCaret = FromCore(*p);
	return YES;
}
- (BOOL)rtrimPrevLineAt:(ECPosition)caret { return _doc->RTrimPrevLine(ToCore(caret)) ? YES : NO; }
- (NSString *)convertEolToNewLine:(NSString *)text { return ToNSString(_doc->ConvertEolToNewLine(ToText(text))); }
- (ECPosition)deleteLayoutLine:(NSInteger)line x:(NSInteger)x { return FromCore(_doc->DeleteLayoutLine(ClampInt32(line), ClampInt32(x))); }

// ----- 单词・行单位的编辑、ソート、トリム（第 56 步） -----

static void StoreLineBlock(const std::optional<core::Document::LineBlock>& b, ECLineBlock* block)
{
	if (b && block) *block = ECLineBlock{ b->fromLine, b->toLine, b->removed };
}

- (BOOL)duplicateLayoutLine:(ECLayoutPosition)caret caret:(nullable ECPosition *)newCaret
{
	core::Position c{};
	if (!_doc->DuplicateLayoutLine(ToCore(caret), &c)) return NO;
	if (newCaret) *newCaret = FromCore(c);
	return YES;
}

- (ECPosition)convertRange:(ECRange)range code:(NSInteger)code
{
	return FromCore(_doc->ConvertRange(ToCore(range), static_cast<core::FunctionCode>(ClampInt32(code))));
}

- (ECPosition)convertBox:(ECBoxRange)box code:(NSInteger)code
{
	return FromCore(_doc->ConvertBox(ToCore(box), static_cast<core::FunctionCode>(ClampInt32(code))));
}

- (BOOL)sortLines:(ECRange)selection ascending:(BOOL)ascending block:(nullable ECLineBlock *)block
{
	const auto b = _doc->SortLines(ToCore(selection), ascending);
	StoreLineBlock(b, block);
	return b.has_value();
}

- (BOOL)sortBoxLines:(ECBoxRange)box ascending:(BOOL)ascending block:(nullable ECLineBlock *)block
{
	const auto b = _doc->SortBoxLines(ToCore(box), ascending);
	StoreLineBlock(b, block);
	return b.has_value();
}

- (BOOL)mergeLines:(ECRange)selection block:(nullable ECLineBlock *)block
{
	const auto b = _doc->MergeLines(ToCore(selection));
	StoreLineBlock(b, block);
	return b.has_value();
}

// ----- アウトライン解析（第 42 步） -----

- (ECOutlineResult *)analyzeOutline:(ECOutlineType)type
{
	return [[ECOutlineResult alloc] initWithResult:_doc->AnalyzeOutline(static_cast<core::OutlineType>(ClampInt32(type)))];
}

- (ECOutlineType)resolveOutlineType:(ECOutlineType)type
{
	return static_cast<ECOutlineType>(_doc->ResolveOutlineType(static_cast<core::OutlineType>(ClampInt32(type))));
}

- (NSInteger)findFuncListMarkFromLine:(NSInteger)line forward:(BOOL)forward searchAll:(BOOL)searchAll wrapped:(nullable BOOL *)wrapped
{
	bool w = false;
	const std::int32_t found = _doc->FindFuncListMark(ClampInt32(line), forward == YES, searchAll == YES, &w);
	if (wrapped) *wrapped = w ? YES : NO;
	return found;
}


- (ECPosition)appendWithoutUndo:(NSString *)text
{
	const auto p = _doc->AppendWithoutUndo(ToText(text));
	return ECPosition{ p.line, p.column };
}

- (BOOL)appendGrepOutput:(ECGrepSession *)session end:(ECPosition *)outEnd
{
	const core::Text text = [session takeCoreOutput];
	if (text.empty()) return NO;
	const auto p = _doc->AppendWithoutUndo(text);
	if (outEnd) *outEnd = ECPosition{ p.line, p.column };
	return YES;
}

- (void)setUnmodified { _doc->SetUnmodified(); }

// ----- 編集支援（第 44 步） -----

- (BOOL)findBracketPairAt:(ECPosition)caret checkPrev:(BOOL)checkPrev areaTop:(NSInteger)areaTop areaBottom:(NSInteger)areaBottom
	pair:(ECPosition *)outPair bracket:(ECPosition *)outBracket
{
	if (!FitsInt32(caret.line) || !FitsInt32(caret.column)) return NO;
	std::optional<core::Document::BracketSearchArea> area;
	if (areaTop <= areaBottom) area = core::Document::BracketSearchArea{ ClampInt32(areaTop), ClampInt32(areaBottom) };
	const auto r = _doc->FindBracketPair(ToCore(caret), checkPrev == YES, area);
	if (!r) return NO;
	if (outPair) *outPair = FromCore(r->pair);
	if (outBracket) *outBracket = FromCore(r->bracket);
	return YES;
}

+ (BOOL)isBracketCharacter:(unichar)ch { return core::IsBracketChar(static_cast<char16_t>(ch)) ? YES : NO; }

- (BOOL)isBookmarked:(NSInteger)line { return FitsInt32(line) && _doc->IsBookmarked(static_cast<std::int32_t>(line)) ? YES : NO; }

- (void)setBookmark:(BOOL)on line:(NSInteger)line
{
	if (FitsInt32(line)) _doc->SetBookmark(static_cast<std::int32_t>(line), on == YES);
}

- (void)toggleBookmarksFrom:(NSInteger)fromLine to:(NSInteger)toLine
{
	_doc->ToggleBookmarks(ClampInt32(fromLine), ClampInt32(toLine));
}

- (NSInteger)findBookmarkFromLine:(NSInteger)line forward:(BOOL)forward searchAll:(BOOL)searchAll wrapped:(nullable BOOL *)wrapped
{
	bool w = false;
	const std::int32_t found = _doc->FindBookmark(ClampInt32(line), forward == YES, searchAll == YES, &w);
	if (wrapped) *wrapped = w ? YES : NO;
	return found;
}

- (void)resetBookmarks { _doc->ResetBookmarks(); }

- (BOOL)markPattern:(NSString *)key options:(ECSearchOptions)options
{
	return _doc->MarkPattern(ToText(key), ToCore(options)) ? YES : NO;
}

- (NSString *)bookmarkList { return ToNSString(_doc->GetBookmarkList()); }
- (void)setBookmarkList:(NSString *)bookmarkList { _doc->SetBookmarkList(ToText(bookmarkList)); }

- (BOOL)isearchFind:(NSString *)key from:(ECPosition)from forward:(BOOL)forward options:(ECSearchOptions)options
	migemo:(BOOL)migemo range:(ECRange *)outRange
{
	if (!FitsInt32(from.line) || !FitsInt32(from.column)) return NO;
	const auto r = _doc->ISearchFind(ToText(key), ToCore(from),
									 forward ? core::SearchDirection::Forward : core::SearchDirection::Backward,
									 ToCore(options), migemo == YES);
	if (!r) return NO;
	if (outRange) *outRange = FromCore(*r);
	return YES;
}

- (ECPosition)isearchWrapBackwardStart { return FromCore(_doc->ISearchWrapBackwardStart()); }

- (ECDiffResult)applyDiff:(NSString *)otherText flags:(NSInteger)flags
{
	core::DiffOptions o;
	o.ignoreCase = (flags & 0x01) != 0;
	o.ignoreAllSpace = (flags & 0x02) != 0;
	o.ignoreSpaceChange = (flags & 0x04) != 0;
	o.ignoreBlankLines = (flags & 0x08) != 0;
	o.expandTabs = (flags & 0x10) != 0;
	return static_cast<ECDiffResult>(_doc->ApplyDiff(ToText(otherText), o, (flags & 0x20) != 0));
}

- (NSInteger)diffMark:(NSInteger)line { return FitsInt32(line) ? static_cast<NSInteger>(_doc->GetDiffMark(static_cast<std::int32_t>(line))) : 0; }
+ (nullable NSString *)textOfFileAtPath:(NSString *)path
{
	auto doc = core::Document::Create();
	if (!doc) return nil;
	core::OpenOptions options;
	options.useHistory = false;
	const auto r = doc->Open(ToText(path), options);
	if (r != core::Result::Ok && r != core::Result::LostSome) return nil;
	return ToNSString(doc->GetText());
}

- (BOOL)compareWith:(ECDocument *)other from:(ECPosition)from otherFrom:(ECPosition)otherFrom
	mine:(ECPosition *)mine theirs:(ECPosition *)theirs
{
	const auto r = _doc->CompareWith(*other->_doc, ToCore(from), ToCore(otherFrom));
	if (mine) *mine = FromCore(r.mine);
	if (theirs) *theirs = FromCore(r.theirs);
	return r.different ? YES : NO;
}

- (void)resetDiffMarks { _doc->ResetDiffMarks(); }

- (NSString *)leftWordAt:(ECPosition)caret
{
	if (!FitsInt32(caret.line) || !FitsInt32(caret.column)) return @"";
	return ToNSString(_doc->LeftWord(ToCore(caret)));
}

- (NSArray<NSString *> *)hokanCandidatesForKey:(NSString *)key caret:(ECPosition)caret
{
	NSMutableArray<NSString *> *result = [NSMutableArray array];
	if (!FitsInt32(caret.line) || !FitsInt32(caret.column)) return result;
	for (const auto& w : _doc->HokanCandidates(ToText(key), ToCore(caret))) [result addObject:ToNSString(w)];
	return result;
}

- (NSArray<NSString *> *)supportFilePaths
{
	NSMutableArray<NSString *> *result = [NSMutableArray array];
	for (const auto& p : _doc->SupportFilePaths()) [result addObject:ToNSString(p)];
	return result;
}

- (BOOL)usesKeywordHelp { return _doc->UsesKeywordHelp() ? YES : NO; }
- (NSInteger)keyHelpRMenuType { return _doc->KeyHelpRMenuType(); }

- (nullable ECKeywordHelp *)lookupKeywordHelp:(NSString *)key
{
	const auto h = _doc->LookupKeywordHelp(ToText(key));
	return h.hit ? [[ECKeywordHelp alloc] initWithHelp:h] : nil;
}
- (BOOL)isDiffUsed { return _doc->IsDiffUsed() ? YES : NO; }

- (NSInteger)findDiffMarkFromLine:(NSInteger)line forward:(BOOL)forward searchAll:(BOOL)searchAll wrapped:(nullable BOOL *)wrapped
{
	bool w = false;
	const std::int32_t found = _doc->FindDiffMark(ClampInt32(line), forward == YES, searchAll == YES, &w);
	if (wrapped) *wrapped = w ? YES : NO;
	return found;
}

- (nullable ECTagJumpTarget *)tagJumpAtLine:(NSInteger)line
{
	const auto target = core::FindTagJump(*_doc, ClampInt32(line));
	return target ? [[ECTagJumpTarget alloc] initWithTarget:*target] : nil;
}

- (nullable ECTagJumpTarget *)tagJumpAtLine:(NSInteger)line baseFolder:(NSString *)baseFolder
{
	const auto target = core::FindTagJump(*_doc, ClampInt32(line), ToText(baseFolder));
	return target ? [[ECTagJumpTarget alloc] initWithTarget:*target] : nil;
}

// ----- マクロ（第 45 步） -----

// ----- 印刷（第 47 步） -----
- (NSInteger)printSettingIndex { return _doc->PrintSettingIndex(); }
- (BOOL)changePrintSettingIndex:(NSInteger)index
{
	if (!FitsInt32(index)) return NO;
	return _doc->SetPrintSettingIndex(static_cast<std::int32_t>(index)) ? YES : NO;
}
- (ECPrintLayout *)makePrintLayout:(ECPrintSetting *)setting
{
	return [[ECPrintLayout alloc] initWithLayout:_doc->CreatePrintLayout([setting coreSetting]).release() owner:self];
}

- (NSString *)expandParameter:(NSString *)source view:(ECExpandParameterView *)view
{
	return ToNSString(_doc->ExpandParameter(ToText(source), [view coreView]));
}
- (NSString *)cookie:(NSString *)scope name:(NSString *)name { return ToNSString(_doc->GetCookie(ToText(scope), ToText(name))); }
- (NSString *)cookie:(NSString *)scope name:(NSString *)name defaultValue:(NSString *)defaultValue
{
	return ToNSString(_doc->GetCookieDefault(ToText(scope), ToText(name), ToText(defaultValue)));
}
- (NSInteger)setCookie:(NSString *)scope name:(NSString *)name value:(NSString *)value
{
	return _doc->SetCookie(ToText(scope), ToText(name), ToText(value));
}
- (NSInteger)deleteCookie:(NSString *)scope name:(NSString *)name { return _doc->DeleteCookie(ToText(scope), ToText(name)); }
- (NSString *)cookieNames:(NSString *)scope { return ToNSString(_doc->GetCookieNames(ToText(scope))); }

// ----- 宏用的小命令（第 55 步） -----

- (ECResult)putFileToPath:(NSString *)path encoding:(ECEncoding)encoding selection:(nullable NSString *)selection
{
	if (!FitsInt32(encoding)) return ECResultInvalidArgument;
	std::optional<core::Text> sel;
	if (selection) sel = ToText(selection);
	return FromCore(_doc->PutFile(ToText(path), static_cast<core::Encoding>(encoding), sel));
}

- (nullable NSString *)readFileForInsertAtPath:(NSString *)path encoding:(ECEncoding)encoding
{
	if (!FitsInt32(encoding)) return nil;
	const auto text = _doc->ReadFileForInsert(ToText(path), static_cast<core::Encoding>(encoding));
	return text ? ToNSString(*text) : nil;
}

- (BOOL)lineAttribute:(NSInteger)line type:(NSInteger)type value:(NSInteger *)value
{
	if (!FitsInt32(line)) return NO;
	const auto a = _doc->GetLineAttributes(static_cast<std::int32_t>(line));
	if (!a) return NO;
	NSInteger v = 0;
	switch (type) {
	case 0: v = a->modified ? 1 : 0; break;
	case 1: v = a->modifiedSeq; break;
	case 2: v = a->bookmarked ? 1 : 0; break;
	case 3: v = static_cast<NSInteger>(a->diff); break;
	case 4: v = a->funcListMark ? 1 : 0; break;
	default: return NO;
	}
	if (value) *value = v;
	return YES;
}

- (BOOL)insertSpace { return _doc->InsertSpace() ? YES : NO; }
- (void)setInsertSpace:(BOOL)insertSpace { _doc->SetInsertSpace(insertSpace == YES); }

- (NSInteger)strWidth:(NSString *)text startColumn:(NSInteger)startColumn
{
	return _doc->StrWidth(ToText(text), ClampInt32(startColumn));
}

- (NSInteger)strLayoutLength:(NSString *)text startColumn:(NSInteger)startColumn
{
	return _doc->StrLayoutLength(ToText(text), ClampInt32(startColumn));
}

- (NSString *)selectionInfoMessage:(BOOL)hasSelection from:(ECLayoutPosition)from to:(ECLayoutPosition)to box:(BOOL)box
	selectingLock:(BOOL)selectingLock byByte:(BOOL)byByte
{
	return ToNSString(_doc->SelectionInfoMessage(hasSelection == YES, ToCore(from), ToCore(to), box == YES, selectingLock == YES, byByte == YES));
}

@end

// ----- マクロ（第 45 步） -----

static_assert(ECMacroValueTypeNone == static_cast<NSInteger>(core::MacroValueType::None));
static_assert(ECMacroValueTypeInt == static_cast<NSInteger>(core::MacroValueType::Int));
static_assert(ECMacroValueTypeString == static_cast<NSInteger>(core::MacroValueType::String));
static_assert(ECMacroLoadResultSuccess == static_cast<NSInteger>(core::MacroLoadResult::Success));
static_assert(ECMacroLoadResultFailure == static_cast<NSInteger>(core::MacroLoadResult::Failure));
static_assert(ECMacroLoadResultEncodingError == static_cast<NSInteger>(core::MacroLoadResult::EncodingError));
static_assert(ECMacroKindKey == static_cast<NSInteger>(core::MacroKind::Key));
static_assert(ECMacroKindJScript == static_cast<NSInteger>(core::MacroKind::JScript));
static_assert(ECMacroKindUnsupported == static_cast<NSInteger>(core::MacroKind::Unsupported));
static_assert(ECMacroKindUnknown == static_cast<NSInteger>(core::MacroKind::Unknown));

@implementation ECMacroFunctionInfo
- (instancetype)initWithInfo:(const core::MacroFunctionInfo&)f
{
	if ((self = [super init])) {
		_code = f.code;
		_name = ToNSString(f.name);
		NSMutableArray<NSNumber *> *args = [NSMutableArray array];
		for (auto a : f.args) [args addObject:@(static_cast<NSInteger>(a))];
		_argTypes = args;
		_resultType = static_cast<ECMacroValueType>(f.result);
		_isFunction = f.isFunction ? YES : NO;
	}
	return self;
}
@end

@implementation ECMacroArg
- (instancetype)initWithArg:(const core::MacroArg&)a
{
	if ((self = [super init])) {
		_isString = a.isString ? YES : NO;
		_text = ToNSString(a.text);
	}
	return self;
}
+ (instancetype)string:(NSString *)text { return [[ECMacroArg alloc] initWithArg:core::MacroArg::String(ToText(text))]; }
+ (instancetype)int:(NSInteger)value { return [[ECMacroArg alloc] initWithArg:core::MacroArg::Int(ClampInt32(value))]; }
- (NSInteger)intValue { return [self coreArg].IntValue(); }
- (core::MacroArg)coreArg { return core::MacroArg{ _isString == YES, ToText(_text) }; }
@end

@implementation ECMacroCall
- (instancetype)initWithCode:(NSInteger)code args:(NSArray<ECMacroArg *> *)args
{
	if ((self = [super init])) {
		_code = code;
		_args = [args copy];
	}
	return self;
}
- (instancetype)initWithCall:(const core::MacroCall&)c
{
	NSMutableArray<ECMacroArg *> *args = [NSMutableArray array];
	for (const auto& a : c.args) [args addObject:[[ECMacroArg alloc] initWithArg:a]];
	return [self initWithCode:c.code args:args];
}
- (core::MacroCall)coreCall
{
	core::MacroCall c;
	c.code = ClampInt32(_code);
	for (ECMacroArg *a in _args) c.args.push_back([a coreArg]);
	return c;
}
@end

@implementation ECKeyMacroParseResult
- (instancetype)initWithResult:(const core::KeyMacroParseResult&)r
{
	if ((self = [super init])) {
		_result = static_cast<ECMacroLoadResult>(r.result);
		NSMutableArray<ECMacroCall *> *calls = [NSMutableArray array];
		for (const auto& c : r.calls) [calls addObject:[[ECMacroCall alloc] initWithCall:c]];
		_calls = calls;
		_errorTitle = ToNSString(r.errorTitle);
		_errorMessage = ToNSString(r.errorMessage);
	}
	return self;
}
@end

@implementation ECExpandParameterView
- (instancetype)init
{
	if ((self = [super init])) {
		_selectedText = @""; _grepKey = @""; _macroPath = @""; _date = @""; _time = @"";
		_fileDate = @""; _fileTime = @""; _appName = @""; _appPath = @""; _version = @"";
	}
	return self;
}
- (core::ExpandParameterView)coreView
{
	core::ExpandParameterView v;
	v.selectedText = ToText(_selectedText);
	v.caret = ToCore(_caret);
	v.untitledNumber = ClampInt32(_untitledNumber);
	v.grepMode = _grepMode == YES;
	v.outputMode = _outputMode == YES;
	v.grepKey = ToText(_grepKey);
	v.macroPath = ToText(_macroPath);
	v.recordingKeyMacro = _recordingKeyMacro == YES;
	v.viewMode = _viewMode == YES;
	v.readOnly = _readOnly == YES;
	v.minimized = _minimized == YES;
	v.date = ToText(_date);
	v.time = ToText(_time);
	v.fileDate = ToText(_fileDate);
	v.fileTime = ToText(_fileTime);
	v.appName = ToText(_appName);
	v.appPath = ToText(_appPath);
	v.version = ToText(_version);
	return v;
}
@end

namespace {
NSArray<ECMacroFunctionInfo *> *MacroFunctionList()
{
	static NSArray<ECMacroFunctionInfo *> *list = [] {
		NSMutableArray<ECMacroFunctionInfo *> *a = [NSMutableArray array];
		for (const auto& f : core::MacroFunctions()) [a addObject:[[ECMacroFunctionInfo alloc] initWithInfo:f]];
		return [a copy];
	}();
	return list;
}
//! 表の中の同じ項目（ECMacroFunctionInfo は表の順に一つずつ）
ECMacroFunctionInfo *_Nullable MacroInfoFor(const core::MacroFunctionInfo* f)
{
	if (!f) return nil;
	const auto& table = core::MacroFunctions();
	const auto index = static_cast<NSUInteger>(f - table.data());
	return index < MacroFunctionList().count ? MacroFunctionList()[index] : nil;
}
std::vector<core::MacroCall> ToCoreCalls(NSArray<ECMacroCall *> *calls)
{
	std::vector<core::MacroCall> v;
	for (ECMacroCall *c in calls) v.push_back([c coreCall]);
	return v;
}
} // namespace

@implementation ECMacro
+ (NSArray<ECMacroFunctionInfo *> *)functions { return MacroFunctionList(); }
+ (nullable ECMacroFunctionInfo *)findFunctionIgnoreCase:(NSString *)name { return MacroInfoFor(core::FindMacroFunctionIgnoreCase(ToText(name))); }
+ (nullable ECMacroFunctionInfo *)functionByCode:(NSInteger)code
{
	return FitsInt32(code) ? MacroInfoFor(core::MacroFunctionByCode(static_cast<std::int32_t>(code))) : nil;
}
+ (NSString *)displayName:(NSInteger)code { return FitsInt32(code) ? ToNSString(core::MacroFunctionDisplayName(static_cast<std::int32_t>(code))) : @""; }
+ (BOOL)canRecord:(NSInteger)code { return FitsInt32(code) && core::CanRecordInKeyMacro(static_cast<std::int32_t>(code)) ? YES : NO; }
+ (ECKeyMacroParseResult *)parseKeyMacro:(NSString *)source { return [[ECKeyMacroParseResult alloc] initWithResult:core::ParseKeyMacro(ToText(source))]; }
+ (ECKeyMacroParseResult *)loadKeyMacroFile:(NSString *)path { return [[ECKeyMacroParseResult alloc] initWithResult:core::LoadKeyMacroFile(ToText(path))]; }
+ (BOOL)saveKeyMacroFile:(NSString *)path calls:(NSArray<ECMacroCall *> *)calls { return core::SaveKeyMacroFile(ToText(path), ToCoreCalls(calls)) ? YES : NO; }
+ (nullable NSString *)loadSourceFile:(NSString *)path result:(ECMacroLoadResult *)result
{
	const auto r = core::LoadMacroSourceFile(ToText(path));
	if (result) *result = static_cast<ECMacroLoadResult>(r.result);
	return r.result == core::MacroLoadResult::Success ? ToNSString(r.source) : nil;
}
+ (ECMacroKind)kindOfPath:(NSString *)path { return static_cast<ECMacroKind>(core::MacroKindOfPath(ToText(path))); }
+ (NSString *)prepareJScript:(NSString *)source { return ToNSString(core::PrepareJScriptMacro(ToText(source))); }
+ (NSInteger)compareVersion:(NSString *)a with:(NSString *)b { return core::CompareVersionString(ToText(a), ToText(b)); }
@end

// ----- バックアップ（第 46 步） -----

namespace {

//! ObjC の ECBackupHandler を core::BackupHandler に
struct BridgeBackupHandler final : core::BackupHandler {
	id<ECBackupHandler> handler;
	explicit BridgeBackupHandler(id<ECBackupHandler> h) : handler(h) {}
	core::BackupAnswer Confirm(const core::Text& title, const core::Text& message, bool withCancel) override
	{
		switch ([handler confirmWithTitle:ToNSString(title) message:ToNSString(message) withCancel:withCancel ? YES : NO]) {
		case ECBackupAnswerYes: return core::BackupAnswer::Yes;
		case ECBackupAnswerNo: return core::BackupAnswer::No;
		default: return core::BackupAnswer::Cancel;
		}
	}
	void ShowError(const core::Text& title, const core::Text& message) override
	{
		[handler showErrorWithTitle:ToNSString(title) message:ToNSString(message)];
	}
	bool MoveToTrash(const core::Text& path) override { return [handler moveToTrash:ToNSString(path)] == YES; }
};

core::BackupTime ToBackupTime(NSDate *date)
{
	NSCalendar *calendar = [NSCalendar currentCalendar];
	NSDateComponents *c = [calendar components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay | NSCalendarUnitHour
											   | NSCalendarUnitMinute | NSCalendarUnitSecond fromDate:date];
	core::BackupTime t;
	t.year = static_cast<std::int32_t>(c.year);
	t.month = static_cast<std::int32_t>(c.month);
	t.day = static_cast<std::int32_t>(c.day);
	t.hour = static_cast<std::int32_t>(c.hour);
	t.minute = static_cast<std::int32_t>(c.minute);
	t.second = static_cast<std::int32_t>(c.second);
	return t;
}

} // namespace

@implementation ECBackup
+ (nullable NSString *)formatPathFor:(NSString *)target date:(nullable NSDate *)date
{
	core::BackupTime t;
	if (date) t = ToBackupTime(date);
	const auto r = core::FormatBackupPath(ToText(target), date ? &t : nullptr);
	return r ? ToNSString(*r) : nil;
}
+ (BOOL)backupBeforeSave:(NSString *)target handler:(id<ECBackupHandler>)handler
{
	BridgeBackupHandler h(handler);
	return core::BackupBeforeSave(ToText(target), h) ? YES : NO;
}
+ (BOOL)isNeededFor:(NSString *)target { return core::IsBackupNeeded(ToText(target)) ? YES : NO; }
@end

// ----- 印刷（第 47 步） -----

static_assert(ECPaperOrientationPortrait == static_cast<NSInteger>(core::PaperOrientation::Portrait));
static_assert(ECPaperOrientationLandscape == static_cast<NSInteger>(core::PaperOrientation::Landscape));
static_assert(ECPrintSettingFieldFontHeight == static_cast<NSInteger>(core::PrintSettingField::FontHeight));
static_assert(ECPrintSettingFieldMarginRight == static_cast<NSInteger>(core::PrintSettingField::MarginRight));

namespace {
std::int32_t ToInt32(NSInteger v)
{
	return static_cast<std::int32_t>(std::clamp<NSInteger>(v, INT32_MIN, INT32_MAX));
}
core::PrintFont ToCoreFont(ECPrintFont *f)
{
	core::PrintFont r;
	if (!f) return r;
	r.faceName = ToText(f.faceName);
	r.pointSize = ToInt32(f.pointSize);
	r.bold = f.bold == YES;
	r.italic = f.italic == YES;
	return r;
}
ECPrintFont *FromCoreFont(const core::PrintFont& f)
{
	ECPrintFont *r = [[ECPrintFont alloc] init];
	r.faceName = ToNSString(f.faceName);
	r.pointSize = f.pointSize;
	r.bold = f.bold ? YES : NO;
	r.italic = f.italic ? YES : NO;
	return r;
}
NSArray<NSNumber *> *IntArray(const std::vector<std::int32_t>& v)
{
	NSMutableArray<NSNumber *> *a = [NSMutableArray arrayWithCapacity:v.size()];
	for (auto x : v) [a addObject:@(x)];
	return a;
}
core::PrintSettingField ToCoreField(ECPrintSettingField f)
{
	return static_cast<core::PrintSettingField>(std::clamp<NSInteger>(f, ECPrintSettingFieldFontHeight, ECPrintSettingFieldMarginRight));
}
} // namespace

@implementation ECPrintFont
- (instancetype)init
{
	if ((self = [super init])) _faceName = @"";
	return self;
}
- (id)copyWithZone:(nullable NSZone *)zone
{
	ECPrintFont *c = [[ECPrintFont allocWithZone:zone] init];
	c.faceName = _faceName;
	c.pointSize = _pointSize;
	c.bold = _bold;
	c.italic = _italic;
	return c;
}
@end

@implementation ECPrintSetting
- (instancetype)init
{
	return [self initWithCore:core::PrintSetting{}];
}
- (instancetype)initWithCore:(const core::PrintSetting&)s
{
	if ((self = [super init])) {
		_name = ToNSString(s.name);
		_fontHan = ToNSString(s.fontHan);
		_fontZen = ToNSString(s.fontZen);
		_fontHeight = s.fontHeight;
		_fontWidth = s.fontWidth;
		_columns = s.columns;
		_columnSpace = s.columnSpace;
		_lineSpacing = s.lineSpacing;
		_marginTop = s.marginTop;
		_marginBottom = s.marginBottom;
		_marginLeft = s.marginLeft;
		_marginRight = s.marginRight;
		_orientation = static_cast<ECPaperOrientation>(s.orientation);
		_paperSize = s.paperSize;
		_colorPrint = s.colorPrint ? YES : NO;
		_wordWrap = s.wordWrap ? YES : NO;
		_kinsokuHead = s.kinsokuHead ? YES : NO;
		_kinsokuTail = s.kinsokuTail ? YES : NO;
		_kinsokuRet = s.kinsokuRet ? YES : NO;
		_kinsokuKuto = s.kinsokuKuto ? YES : NO;
		_lineNumber = s.lineNumber ? YES : NO;
		_headers = @[ ToNSString(s.header[0]), ToNSString(s.header[1]), ToNSString(s.header[2]) ];
		_footers = @[ ToNSString(s.footer[0]), ToNSString(s.footer[1]), ToNSString(s.footer[2]) ];
		_headerFont = FromCoreFont(s.headerFont);
		_footerFont = FromCoreFont(s.footerFont);
		_printerName = ToNSString(s.printerName);
	}
	return self;
}
- (core::PrintSetting)coreSetting
{
	core::PrintSetting s;
	s.name = ToText(_name);
	s.fontHan = ToText(_fontHan);
	s.fontZen = ToText(_fontZen);
	s.fontHeight = ToInt32(_fontHeight);
	s.fontWidth = ToInt32(_fontWidth);
	s.columns = ToInt32(_columns);
	s.columnSpace = ToInt32(_columnSpace);
	s.lineSpacing = ToInt32(_lineSpacing);
	s.marginTop = ToInt32(_marginTop);
	s.marginBottom = ToInt32(_marginBottom);
	s.marginLeft = ToInt32(_marginLeft);
	s.marginRight = ToInt32(_marginRight);
	s.orientation = _orientation == ECPaperOrientationLandscape ? core::PaperOrientation::Landscape : core::PaperOrientation::Portrait;
	s.paperSize = static_cast<std::int16_t>(std::clamp<NSInteger>(_paperSize, INT16_MIN, INT16_MAX));
	s.colorPrint = _colorPrint == YES;
	s.wordWrap = _wordWrap == YES;
	s.kinsokuHead = _kinsokuHead == YES;
	s.kinsokuTail = _kinsokuTail == YES;
	s.kinsokuRet = _kinsokuRet == YES;
	s.kinsokuKuto = _kinsokuKuto == YES;
	s.lineNumber = _lineNumber == YES;
	for (NSUInteger i = 0; i < 3; ++i) {
		s.header[i] = i < _headers.count ? ToText(_headers[i]) : core::Text();
		s.footer[i] = i < _footers.count ? ToText(_footers[i]) : core::Text();
	}
	s.headerFont = ToCoreFont(_headerFont);
	s.footerFont = ToCoreFont(_footerFont);
	s.printerName = ToText(_printerName);
	return s;
}
- (id)copyWithZone:(nullable NSZone *)zone
{
	return [[ECPrintSetting allocWithZone:zone] initWithCore:[self coreSetting]];
}
- (BOOL)isEqualToSetting:(ECPrintSetting *)other
{
	const core::PrintSetting a = [self coreSetting];
	const core::PrintSetting b = [other coreSetting];
	auto font = [](const core::PrintFont& x) { return std::tie(x.faceName, x.pointSize, x.bold, x.italic); };
	auto key = [&](const core::PrintSetting& x) {
		return std::tie(x.name, x.fontHan, x.fontZen, x.fontHeight, x.fontWidth, x.columns, x.columnSpace, x.lineSpacing,
			x.marginTop, x.marginBottom, x.marginLeft, x.marginRight, x.orientation, x.paperSize, x.colorPrint, x.wordWrap,
			x.kinsokuHead, x.kinsokuTail, x.kinsokuRet, x.kinsokuKuto, x.lineNumber, x.header[0], x.header[1], x.header[2],
			x.footer[0], x.footer[1], x.footer[2], x.printerName);
	};
	return (key(a) == key(b) && font(a.headerFont) == font(b.headerFont) && font(a.footerFont) == font(b.footerFont)) ? YES : NO;
}
@end

@implementation ECPaperInfo
- (instancetype)initWithInfo:(const core::PaperInfo&)info
{
	if ((self = [super init])) {
		_paperID = info.id;
		_width = info.width;
		_height = info.height;
		_name = ToNSString(info.name);
	}
	return self;
}
@end

@implementation ECPrintRun
- (instancetype)initWithRun:(const core::PrintRun&)r
{
	if ((self = [super init])) {
		_x = r.x;
		_baseline = r.baseline;
		_text = ToNSString(r.text);
		_dx = IntArray(r.dx);
		_zen = r.zen ? YES : NO;
		_tab = r.tab ? YES : NO;
		_color = r.color;
		_bold = r.bold ? YES : NO;
		_underline = r.underline ? YES : NO;
	}
	return self;
}
@end

@implementation ECPrintAlignedText
- (instancetype)initWithText:(const core::PrintAlignedText&)t
{
	if ((self = [super init])) {
		_text = ToNSString(t.text);
		_align = t.align;
		_left = t.left;
		_right = t.right;
		_top = t.top;
		_footer = t.footer ? YES : NO;
		_font = FromCoreFont(t.font);
	}
	return self;
}
@end

@implementation ECPrintRule
- (instancetype)initWithRule:(const core::PrintRule&)r
{
	if ((self = [super init])) {
		_x = r.x;
		_top = r.top;
		_bottom = r.bottom;
	}
	return self;
}
@end

@implementation ECPrintPage
- (instancetype)initWithPage:(const core::PrintPage&)page
{
	if ((self = [super init])) {
		NSMutableArray *runs = [NSMutableArray arrayWithCapacity:page.runs.size()];
		for (const auto& r : page.runs) [runs addObject:[[ECPrintRun alloc] initWithRun:r]];
		NSMutableArray *texts = [NSMutableArray array];
		for (const auto& t : page.alignedTexts) [texts addObject:[[ECPrintAlignedText alloc] initWithText:t]];
		NSMutableArray *rules = [NSMutableArray array];
		for (const auto& r : page.rules) [rules addObject:[[ECPrintRule alloc] initWithRule:r]];
		_runs = runs;
		_alignedTexts = texts;
		_rules = rules;
	}
	return self;
}
@end

@implementation ECPrintLayout {
	std::unique_ptr<core::PrintLayout> _layout;
	id _owner;	//!< 文書（排版は文書の行を指している）
}
- (instancetype)initWithLayout:(core::PrintLayout *)layout owner:(id)owner
{
	if ((self = [super init])) {
		_layout.reset(layout);
		_owner = owner;
	}
	return self;
}
- (void)dealloc
{
	_layout.reset();	// 文書より先に
	_owner = nil;
}
- (ECPrintSetting *)setting { return [[ECPrintSetting alloc] initWithCore:_layout->Setting()]; }
- (NSInteger)paperWidth { return _layout->Paper().width; }
- (NSInteger)paperHeight { return _layout->Paper().height; }
- (NSInteger)columns { return _layout->Columns(); }
- (NSInteger)lines { return _layout->Lines(); }
- (NSInteger)lineNumberColumns { return _layout->LineNumberColumns(); }
- (NSInteger)pageCount { return _layout->PageCount(); }
- (BOOL)isEmpty { return _layout->IsEmpty() ? YES : NO; }
- (BOOL)isStale { return _layout->IsStale() ? YES : NO; }
- (ECPrintPage *)pageAt:(NSInteger)page view:(ECExpandParameterView *)view
{
	return [[ECPrintPage alloc] initWithPage:_layout->GetPage(ToInt32(page), [view coreView])];
}
@end

@implementation ECPrint
+ (NSInteger)settingCount { return core::PrintSettingCount; }
+ (ECPrintSetting *)settingAt:(NSInteger)index
{
	return [[ECPrintSetting alloc] initWithCore:core::GetPrintSetting(ToInt32(index))];
}
+ (void)setSetting:(ECPrintSetting *)setting at:(NSInteger)index
{
	if (index < 0 || core::PrintSettingCount <= index) return;
	core::SetPrintSetting(static_cast<std::int32_t>(index), [setting coreSetting]);
	SettingsChanged();
}
+ (NSArray<ECPaperInfo *> *)papers
{
	NSMutableArray *a = [NSMutableArray array];
	for (const auto& p : core::PaperList()) [a addObject:[[ECPaperInfo alloc] initWithInfo:p]];
	return a;
}
+ (BOOL)paperSize:(NSInteger)paperID orientation:(ECPaperOrientation)orientation width:(NSInteger *)width height:(NSInteger *)height
{
	const auto r = core::GetPaperSize(static_cast<std::int16_t>(std::clamp<NSInteger>(paperID, INT16_MIN, INT16_MAX)),
		orientation == ECPaperOrientationLandscape ? core::PaperOrientation::Landscape : core::PaperOrientation::Portrait);
	if (!r) return NO;
	if (width) *width = r->width;
	if (height) *height = r->height;
	return YES;
}
+ (NSInteger)printableColumns:(ECPrintSetting *)setting paperWidth:(NSInteger)paperWidth lineNumberColumns:(NSInteger)lineNumberColumns
{
	return core::PrintableColumns([setting coreSetting], ToInt32(paperWidth), ToInt32(lineNumberColumns));
}
+ (NSInteger)printableLines:(ECPrintSetting *)setting paperHeight:(NSInteger)paperHeight
{
	return core::PrintableLines([setting coreSetting], ToInt32(paperHeight));
}
+ (NSRange)rangeOfField:(ECPrintSettingField)field
{
	const auto r = core::PrintSettingRange(ToCoreField(field));
	return NSMakeRange(static_cast<NSUInteger>(r.first), static_cast<NSUInteger>(r.second - r.first + 1));
}
+ (void)setField:(ECPrintSettingField)field value:(NSInteger)value in:(ECPrintSetting *)setting
{
	core::PrintSetting s = [setting coreSetting];
	core::SetPrintSettingField(s, ToCoreField(field), ToInt32(value));
	setting.fontHeight = s.fontHeight;
	setting.fontWidth = s.fontWidth;
	setting.lineSpacing = s.lineSpacing;
	setting.columns = s.columns;
	setting.columnSpace = s.columnSpace;
	setting.marginTop = s.marginTop;
	setting.marginBottom = s.marginBottom;
	setting.marginLeft = s.marginLeft;
	setting.marginRight = s.marginRight;
}
+ (NSInteger)field:(ECPrintSettingField)field of:(ECPrintSetting *)setting
{
	return core::GetPrintSettingField([setting coreSetting], ToCoreField(field));
}
+ (NSString *)fontSizeText:(NSInteger)fontHeight { return ToNSString(core::PrintFontSizeText(ToInt32(fontHeight))); }
+ (NSString *)fontLabel:(ECPrintFont *)font { return ToNSString(core::PrintFontLabel(ToCoreFont(font))); }
+ (NSString *)macFontFace:(NSString *)face { return ToNSString(core::MacFontFace(ToText(face))); }
+ (CTFontRef)createFontNamed:(NSString *)name size:(CGFloat)size bold:(BOOL)bold italic:(BOOL)italic
{
	NSString *face = ToNSString(core::MacFontFace(ToText(name)));
	CTFontRef font = CreateFontByName((__bridge CFStringRef)face, size);
	const CTFontSymbolicTraits traits = (bold ? kCTFontTraitBold : 0) | (italic ? kCTFontTraitItalic : 0);
	if (traits) {
		if (CTFontRef styled = CTFontCreateCopyWithSymbolicTraits(font, size, nullptr, traits, traits)) {
			CFRelease(font);
			font = styled;
		}
	}
	return font;
}
@end

// ----- 第 63 步：プロファイルの設定・履歴 -----

static_assert(ECProfileNameResultRenameFailed == static_cast<NSInteger>(core::ProfileNameResult::RenameFailed));
static_assert(ECProfileNameResultTooLong == static_cast<NSInteger>(core::ProfileNameResult::TooLong));
static_assert(ECHistoryKindCurrentDir == static_cast<NSInteger>(core::HistoryKind::CurrentDir));

@implementation ECProfileSettings
- (instancetype)init
{
	if ((self = [super init])) {
		_profiles = @[];
		_defaultIndex = 0;
		_dllLanguage = @"";
	}
	return self;
}
@end

@implementation ECHistoryList {
	std::unique_ptr<core::HistoryList> _list;
	core::HistoryKindInfo _info;
}
- (instancetype)initWithKind:(ECHistoryKind)kind
{
	if ((self = [super init])) {
		const auto k = (0 <= kind && kind < core::HistoryKindCount) ? static_cast<core::HistoryKind>(kind) : core::HistoryKind::File;
		_list = std::make_unique<core::HistoryList>(k);
		_info = core::GetHistoryKindInfo(k);
	}
	return self;
}
+ (NSInteger)kindCount { return core::HistoryKindCount; }
- (ECHistoryKind)kind { return static_cast<ECHistoryKind>(_list->Kind()); }
- (NSString *)caption { return ToNSString(_info.caption); }
- (BOOL)haveFavorite { return _info.haveFavorite ? YES : NO; }
- (BOOL)filePath { return _info.filePath ? YES : NO; }
- (BOOL)haveView { return _info.haveView ? YES : NO; }
- (BOOL)editable { return _info.editable ? YES : NO; }
- (BOOL)addExcept { return _info.addExcept ? YES : NO; }
- (NSInteger)itemCount { return _list->ItemCount(); }
- (NSInteger)viewCount { return _list->ViewCount(); }
- (NSInteger)arrayCount { return _list->ArrayCount(); }
- (NSInteger)textMaxLength { return _list->TextMaxLength(); }
- (NSString *)itemTextAtIndex:(NSInteger)index { return FitsInt32(index) ? ToNSString(_list->ItemText(static_cast<std::int32_t>(index))) : @""; }
- (BOOL)isFavoriteAtIndex:(NSInteger)index { return FitsInt32(index) && _list->IsFavorite(static_cast<std::int32_t>(index)) ? YES : NO; }
- (BOOL)setFavorite:(BOOL)favorite atIndex:(NSInteger)index { return SettingsChangedIf(FitsInt32(index) && _list->SetFavorite(static_cast<std::int32_t>(index), favorite == YES)); }
- (BOOL)deleteItemAtIndex:(NSInteger)index { return SettingsChangedIf(FitsInt32(index) && _list->DeleteItem(static_cast<std::int32_t>(index))); }
- (void)deleteAllItems { _list->DeleteAllItems(); SettingsChanged(); }
- (BOOL)deleteItemsNoFavorite { return SettingsChangedIf(_list->DeleteItemsNoFavorite()); }
- (NSInteger)deleteNotFoundItems
{
	const auto deleted = _list->DeleteNotFoundItems();
	SettingsChangedIf(0 < deleted);
	return deleted;
}
- (BOOL)updateView { return SettingsChangedIf(_list->UpdateView()); }
- (BOOL)appendItem:(NSString *)text { return SettingsChangedIf(_list->AppendItem(ToText(text))); }
- (BOOL)editItemAtIndex:(NSInteger)index text:(NSString *)text { return SettingsChangedIf(FitsInt32(index) && _list->EditItem(static_cast<std::int32_t>(index), ToText(text))); }
- (NSInteger)findItem:(NSString *)text { return _list->FindItem(ToText(text)); }
+ (NSString *)columnLabelAtIndex:(NSInteger)index view:(BOOL)view
{
	return ToNSString(core::HistoryList::ColumnLabel(FitsInt32(index) && 0 <= index ? static_cast<std::int32_t>(index) : 0, view == YES));
}
@end
