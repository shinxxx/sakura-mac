/*!	@file
	@brief CRegexKeyword Library

	正規表現キーワードを扱う。
	BREGEXP.DLLを利用する。

	@author MIK
	@date Nov. 17, 2001
*/
/*
	Copyright (C) 2001, MIK
	Copyright (C) 2002, YAZAKI
	Copyright (C) 2018-2022, Sakura Editor Organization

	This source code is designed for sakura editor.
	Please contact the copyright holder to use this code for other purpose.
*/

//@@@ 2001.11.17 add start MIK

#include "StdAfx.h"
#include "env/CRegexKeyword.h"
#include "extmodule/CBregexp.h"
#include "types/CType.h"
#include "view/colors/EColorIndexType.h"
#include "mem/CNativeW.h"

#if !defined(_WIN32)
#include <unordered_set>

/*!
	1.0.2（卡死测试）、Mac 版：時間がかかりすぎて使うのをやめた正規表現キーワードの式。同じ種類の文書を開くたび・設定を変えるたびに
	また長く待たないように、App が終わるまで覚えておく（画面を描くスレッドだけが使う）
*/
static std::unordered_set<sakura::wstring>& SlowKeywords()
{
	static std::unordered_set<sakura::wstring> keywords;
	return keywords;
}
#endif

#if 0
#define	MYDBGMSG(s) \
{\
	FILE	*fp;\
	fp = fopen("debug.log", "a");\
	fprintf(fp, "%08x: %ls  BMatch(%d)=%d, Use=%d, Idx=%d\n", &m_pTypes, s, &BMatch, BMatch, m_bUseRegexKeyword, m_nTypeIndex);\
	fclose(fp);\
}
#else
#define	MYDBGMSG(a)
#endif

/*
 * パラメータ宣言
 */
#define RK_EMPTY          0      //初期状態
#define RK_CLOSE          1      //BREGEXPクローズ
#define RK_OPEN           2      //BREGEXPオープン
#define RK_ACTIVE         3      //コンパイル済み
#define RK_ERROR          9      //コンパイルエラー

#define RK_MATCH          4      //マッチする
#define RK_NOMATCH        5      //この行ではマッチしない

#define RK_SIZE           100    //最大登録可能数

//#define RK_HEAD_CHAR      '^'    //行先頭の正規表現
#define RK_HEAD_STR1      LTEXT("/^")   //BREGEXP
#define RK_HEAD_STR2      LTEXT("m#^")  //BREGEXP
#define RK_HEAD_STR3      LTEXT("m/^")  //BREGEXP
//#define RK_HEAD_STR4      "#^"   //BREGEXP

#define RK_KAKOMI_1_START "/"
#define RK_KAKOMI_1_END   "/k"
#define RK_KAKOMI_2_START "m#"
#define RK_KAKOMI_2_END   "#k"
#define RK_KAKOMI_3_START "m/"
#define RK_KAKOMI_3_END   "/k"
//#define RK_KAKOMI_4_START "#"
//#define RK_KAKOMI_4_END   "#k"

//!	コンストラクタ
/*!	@brief コンストラクタ

	BREGEXP.DLL 初期化、正規表現キーワード初期化を行う。

	@date 2002.2.17 YAZAKI CShareDataのインスタンスは、CProcessにひとつあるのみ。
	@date 2007.08.12 genta 正規表現DLL指定のため引数追加
*/
CRegexKeyword::CRegexKeyword(LPCWSTR regexp_dll )
{
	InitDll( regexp_dll );	// 2007.08.12 genta 引数追加
	MYDBGMSG("CRegexKeyword")

	RegexKeyInit();
}

//!	デストラクタ
/*!	@brief デストラクタ

	コンパイル済みデータの破棄を行う。
*/
CRegexKeyword::~CRegexKeyword()
{
	int	i;

	MYDBGMSG("~CRegexKeyword")
	//コンパイル済みのバッファを解放する。
	for(i = 0; i < MAX_REGEX_KEYWORD; i++)
	{
		if( m_sInfo[i].pBregexp && IsAvailable() )
			BRegfree(m_sInfo[i].pBregexp);
		m_sInfo[i].pBregexp = nullptr;
	}

	RegexKeyInit();

	m_nTypeIndex = -1;
	m_pTypes     = nullptr;
}

//!	正規表現キーワード初期化処理
/*!	@brief 正規表現キーワード初期化

	 正規表現キーワードに関する変数類を初期化する。

	@retval TRUE 成功
*/
BOOL CRegexKeyword::RegexKeyInit( void )
{
	int	i;

	MYDBGMSG("RegexKeyInit")
	m_nTypeIndex = -1;
	m_nTypeId = -1;
	m_nCompiledMagicNumber = 1;
	m_bUseRegexKeyword = false;
	m_nRegexKeyCount = 0;
	for(i = 0; i < MAX_REGEX_KEYWORD; i++)
	{
		m_sInfo[i].pBregexp = nullptr;
	}

	return TRUE;
}

//!	現在タイプ設定処理
/*!	@brief 現在タイプ設定

	現在のタイプ設定を設定する。

	@param pTypesPtr [in] タイプ設定構造体へのポインタ

	@retval TRUE 成功
	@retval FALSE 失敗

	@note タイプ設定が変わったら再ロードしコンパイルする。
*/
BOOL CRegexKeyword::RegexKeySetTypes( const STypeConfig *pTypesPtr )
{
	MYDBGMSG("RegexKeySetTypes")
	if( pTypesPtr == nullptr ) 
	{
		m_pTypes = nullptr;
		m_bUseRegexKeyword = false;
		return FALSE;
	}

	if( !pTypesPtr->m_bUseRegexKeyword )
	{
		//OFFになったのにまだONならOFFにする。
		if( m_bUseRegexKeyword )
		{
			m_pTypes = nullptr;
			m_bUseRegexKeyword = false;
		}
		return FALSE;
	}

	if( m_nTypeId              == pTypesPtr->m_id
	 && m_nCompiledMagicNumber == pTypesPtr->m_nRegexKeyMagicNumber
	 && m_pTypes != nullptr  // 2014.07.02 条件追加
	){
		return TRUE;
	}

	m_pTypes = pTypesPtr;

	RegexKeyCompile();
	
	return TRUE;
}

//!	正規表現キーワードコンパイル処理
/*!	@brief 正規表現キーワードコンパイル

	正規表現キーワードをコンパイルする。

	@retval TRUE 成功
	@retval FALSE 失敗

	@note すでにコンパイル済みの場合はそれを破棄する。
	キーワードはコンパイルデータとして内部変数にコピーする。
	先頭指定、色指定側の使用・未使用をチェックする。
*/
BOOL CRegexKeyword::RegexKeyCompile( void )
{
	int	i;
	static const WCHAR dummy[2] = LTEXT("\0");
	const struct RegexKeywordInfo	*rp;

	MYDBGMSG("RegexKeyCompile")
	//コンパイル済みのバッファを解放する。
	for(i = 0; i < MAX_REGEX_KEYWORD; i++)
	{
		if( m_sInfo[i].pBregexp && IsAvailable() )
			BRegfree(m_sInfo[i].pBregexp);
		m_sInfo[i].pBregexp = nullptr;
	}

	//コンパイルパターンを内部変数に移す。
	m_nRegexKeyCount = 0;
	const WCHAR * pKeyword = &m_pTypes->m_RegexKeywordList[0];
	for(i = 0; i < MAX_REGEX_KEYWORD; i++)
	{
		if( pKeyword[0] == LCHAR('\0') ) break;
		m_nRegexKeyCount++;
		for(; *pKeyword != '\0'; pKeyword++ ){}
		pKeyword++;
	}

	m_nTypeIndex = m_pTypes->m_nIdx;
	m_nTypeId = m_pTypes->m_id;
	m_nCompiledMagicNumber = 1;	//Not Compiled.
	m_bUseRegexKeyword  = m_pTypes->m_bUseRegexKeyword;
	if( !m_bUseRegexKeyword ) return FALSE;

	if( ! IsAvailable() )
	{
		m_bUseRegexKeyword = false;
		return FALSE;
	}

	pKeyword = &m_pTypes->m_RegexKeywordList[0];
	//パターンをコンパイルする。
	for(i = 0; i < m_nRegexKeyCount; i++)
	{
		rp = &m_pTypes->m_RegexKeywordArr[i];
#if !defined(_WIN32)
		m_sInfo[i].bSlow = SlowKeywords().contains( pKeyword );
		SetTime( m_sInfo[i], RegexPaintBudget() );
#endif

		if( RegexKeyCheckSyntax( pKeyword ) != FALSE )
		{
			m_szMsg[0] = '\0';
			BMatch(pKeyword, dummy, dummy+1, &m_sInfo[i].pBregexp, m_szMsg);

			if( m_szMsg[0] == '\0' )	//エラーがないかチェックする
			{
				//先頭以外は検索しなくてよい
				if( wcsncmp_literal( pKeyword, RK_HEAD_STR1 ) == 0
				 || wcsncmp_literal( pKeyword, RK_HEAD_STR2 ) == 0
				 || wcsncmp_literal( pKeyword, RK_HEAD_STR3 ) == 0
				)
				{
					m_sInfo[i].nHead = 1;
				}
				else
				{
					m_sInfo[i].nHead = 0;
				}

				if( COLORIDX_REGEX1  <= rp->m_nColorIndex
				 && COLORIDX_REGEX10 >= rp->m_nColorIndex )
				{
					//色指定でチェックが入ってなければ検索しなくてもよい
					if( m_pTypes->m_ColorInfoArr[rp->m_nColorIndex].m_bDisp )
					{
						m_sInfo[i].nFlag = RK_EMPTY;
					}
					else
					{
						//正規表現では色指定のチェックを見る。
						m_sInfo[i].nFlag = RK_NOMATCH;
					}
				}
				else
				{
					//正規表現以外では、色指定チェックは見ない。
					//例えば、半角数値は正規表現を使い、基本機能を使わないという指定もあり得るため
					m_sInfo[i].nFlag = RK_EMPTY;
				}
			}
			else
			{
				//コンパイルエラーなので検索対象からはずす
				m_sInfo[i].nFlag = RK_NOMATCH;
			}
		}
		else
		{
			//書式エラーなので検索対象からはずす
			m_sInfo[i].nFlag = RK_NOMATCH;
		}
		for(; *pKeyword != '\0'; pKeyword++ ){}
		pKeyword++;
	}

	m_nCompiledMagicNumber = m_pTypes->m_nRegexKeyMagicNumber;	//Compiled.
#if !defined(_WIN32)
	m_nTotalTime = 0;
#endif

	return TRUE;
}

#if !defined(_WIN32)
//! このキーワードは時間がかかりすぎるので、もう使わない（設定を変えて、コンパイルし直すまで）
void CRegexKeyword::GiveUp( int nIndex )
{
	auto &info = m_sInfo[nIndex];
	info.sTime.timed_out = 1;
	info.nFlag = RK_NOMATCH;
	info.nMatch = RK_NOMATCH;
	AddSlowTime( info, 0 );

	// 遅いキーワードがいくつもあると、その数だけ持ち時間いっぱい待つことになる。1 つやめるたびに、この画面を描き終わるまで、残りの持ち時間を半分にする
	for( int i = 0; i < m_nRegexKeyCount; i++ ){
		auto &limit_ns = m_sInfo[i].sTime.limit_ns;
		if( SHORT_LIMIT_NS < limit_ns ) limit_ns = std::max( limit_ns / 2, SHORT_LIMIT_NS );
	}

	const WCHAR* pKeyword = &m_pTypes->m_RegexKeywordList[0];
	for( int i = 0; i < nIndex; i++ ) pKeyword += wcslen( pKeyword ) + 1;
	SlowKeywords().insert( pKeyword );
}

/*!
	画面を 1 回描く間の、全部のキーワードの時間の合計が上限を超えていたら、いちばん時間のかかったものから順に使うのをやめる。
	（1 つずつは上限までいかなくても、いくつもあると、1 文字打つたびに何秒も止まった）
	遅いものが 1 つだけなら、合計は見ない：そのキーワードの持ち時間（sTime）だけで決まる
*/
void CRegexKeyword::LimitTotalTime()
{
	while( m_nTotalLimit < m_nTotalTime ){
		int nWorst = -1;
		for( int i = 0; i < m_nRegexKeyCount; i++ ){
			if( m_sInfo[i].sTime.timed_out ) continue;
			if( nWorst < 0 || m_sInfo[nWorst].nSlowTime < m_sInfo[i].nSlowTime ) nWorst = i;
		}
		if( nWorst < 0 || m_sInfo[nWorst].nSlowTime == m_nTotalTime ) break;
		GiveUp( nWorst );
	}
}
#endif

//!	行検索開始処理
/*!	@brief 行検索開始

	行検索を開始する。

	@retval TRUE 成功
	@retval FALSE 失敗または検索しない指定あり

	@note それぞれの行検索の最初に実行する。
	タイプ設定等が変更されている場合はリロードする。
*/
BOOL CRegexKeyword::RegexKeyLineStart( void )
{
	int	i;

	MYDBGMSG("RegexKeyLineStart")

	//動作に必要なチェックをする。
	if( !m_bUseRegexKeyword || !IsAvailable() || m_pTypes==nullptr )
	{
		return FALSE;
	}

	//検索開始のためにオフセット情報等をクリアする。
	for(i = 0; i < m_nRegexKeyCount; i++)
	{
		m_sInfo[i].nOffset = -1;
		//m_sInfo[i].nMatch  = RK_EMPTY;
		m_sInfo[i].nMatch  = m_sInfo[i].nFlag;
		m_sInfo[i].nStatus = RK_EMPTY;
	}

	return TRUE;
}

//!	正規表現検索処理
/*!	@brief 正規表現検索

	正規表現キーワードを検索する。

	@retval TRUE 一致
	@retval FALSE 不一致

	@note RegexKeyLineStart関数によって初期化されていること。
*/
BOOL CRegexKeyword::RegexIsKeyword(
	const CStringRef&	cStr,		//!< [in] 検索対象文字列
//	const wchar_t*		pLine,		//!< [in] １行のデータ
	int					nPos,		//!< [in] 検索開始オフセット
//	int					nLineLen,	//!< [in] １行の長さ
	int*				nMatchLen,	//!< [out] マッチした長さ
	int*				nMatchColor	//!< [out] マッチした色番号
)
{
	MYDBGMSG("RegexIsKeyword")

	//動作に必要なチェックをする。
	if( !m_bUseRegexKeyword
		|| !IsAvailable()
		|| m_pTypes == nullptr )
	{
		return FALSE;
	}

	for( int i = 0; i < m_nRegexKeyCount; i++ )
	{
		const auto colorIndex = m_pTypes->m_RegexKeywordArr[i].m_nColorIndex;
		auto &info = m_sInfo[i];
		auto *pBregexp = info.pBregexp;
		if( info.nMatch != RK_NOMATCH )  /* この行にキーワードがないと分かっていない */
		{
			if( info.nOffset == nPos )  /* 以前検索した結果に一致する */
			{
				*nMatchLen   = info.nLength;
				*nMatchColor = colorIndex;
				return TRUE;  /* マッチした */
			}

			/* 以前の結果はもう古いので再検索する */
			if( info.nOffset < nPos )
			{
#if !defined(_WIN32)
				if( info.sTime.timed_out )	/* この行の途中で使うのをやめた（下の LimitTotalTime） */
				{
					info.nMatch = RK_NOMATCH;
					continue;
				}
#endif
				const auto begp = cStr.GetPtr();			//!< 行頭位置
				const auto endp = begp + cStr.GetLength();	//!< 行末位置
				const auto startp = begp + nPos;			//!< 検索開始位置
#if !defined(_WIN32)
				// 1.0.2（卡死测试）、Mac 版：画面を描くたびに探すので、1 回描く間に 1 秒使ったキーワードは、もう使わない
				const CRegexTimeScope cTimeScope( info.sTime );
				sakura_regex_add_scanned( std::max<ptrdiff_t>( 0, endp - startp ) );
#endif
				int matched = ExistBMatchEx()
					? BMatchEx(nullptr, begp, startp, endp, &pBregexp, m_szMsg)
					: BMatch(nullptr,         startp, endp, &pBregexp, m_szMsg);
#if !defined(_WIN32)
				if( info.sTime.timed_out ){
					GiveUp( i );
				}else{
					if( 0 < matched ) sakura_regex_add_scanned( -std::clamp<ptrdiff_t>( endp - pBregexp->endp[0], 0, endp - startp ) );	// 一致の後ろはまだ調べていない
					// 合計に入れるのも、遅いものだけ：とても長い行では、ふつうの式がいくつもあるだけで、上限より時間がかかる
					AddSlowTime( info, sakura_regex_is_slow( &info.sTime ) ? static_cast<int64_t>( info.sTime.spent_ns ) : 0 );
				}
				LimitTotalTime();
#endif
				if( 0 < matched
					&& pBregexp->endp[0] - pBregexp->startp[0] > 0 )
				{
					info.nOffset = int(pBregexp->startp[0] - begp);
					info.nLength = int(pBregexp->endp[0] - pBregexp->startp[0]);
					info.nMatch  = RK_MATCH;
				
					/* 指定の開始位置でマッチした */
					if( info.nOffset == nPos )
					{
						if( info.nHead != 1 || nPos == 0 )
						{
							*nMatchLen   = info.nLength;
							*nMatchColor = colorIndex;
							return TRUE;  /* マッチした */
						}
					}

					/* 行先頭を要求する正規表現では次回から無視する */
					if( info.nHead == 1 )
					{
						info.nMatch = RK_NOMATCH;
					}
				}
				else
				{
					/* この行にこのキーワードはない */
					info.nMatch = RK_NOMATCH;
				}
			}
		}
	}  /* for */

	return FALSE;
}

BOOL CRegexKeyword::RegexKeyCheckSyntax(const WCHAR *s)
{
	const WCHAR	*p;
	int	length, i;
	static const WCHAR *kakomi[7 * 2] = {
		LTEXT("/"),  LTEXT("/k"),
		LTEXT("m/"), LTEXT("/k"),
		LTEXT("m#"), LTEXT("#k"),
		LTEXT("/"),  LTEXT("/ki"),
		LTEXT("m/"), LTEXT("/ki"),
		LTEXT("m#"), LTEXT("#ki"),
		nullptr, nullptr,
	};

	length = (int)wcslen(s);

	for(i = 0; kakomi[i] != nullptr; i += 2)
	{
		//文字長を確かめる
		if( length > (int)wcslen(kakomi[i]) + (int)wcslen(kakomi[i+1]) )
		{
			//始まりを確かめる
			if( wcsncmp(kakomi[i], s, wcslen(kakomi[i])) == 0 )
			{
				//終わりを確かめる
				p = &s[length - wcslen(kakomi[i+1])];
				if( wcscmp(p, kakomi[i+1]) == 0 )
				{
					//正常
					return TRUE;
				}
			}
		}
	}

	return FALSE;
}

//@@@ 2001.11.17 add end MIK

/*static*/
DWORD CRegexKeyword::GetNewMagicNumber()
{
#if defined(_WIN32)
	return ::GetTickCount();
#else
	// Mac 版：時刻（ミリ秒）では、1 ミリ秒のうちに 2 回変えると同じ番号になり、前の正規表現のまま残る（第 8 次全面测试 C25）。
	// App は一つのプロセスなので、1 ずつ増やせば必ず違う番号になる（0 と 1 は「まだコンパイルしていない」）
	static std::atomic<DWORD> s_nLast{ 1 };
	return ++s_nLast;
#endif
}
