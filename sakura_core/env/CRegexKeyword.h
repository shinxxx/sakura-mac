/*!	@file
	@brief CRegexKeyword Library

	正規表現キーワードを扱う。
	BREGEXP.DLLを利用する。

	@author MIK
	@date Nov. 17, 2001
*/
/*
	Copyright (C) 2001, MIK
	Copyright (C) 2018-2022, Sakura Editor Organization

	This source code is designed for sakura editor.
	Please contact the copyright holder to use this code for other purpose.
*/

//@@@ 2001.11.17 add start MIK

#ifndef SAKURA_CREGEXKEYWORD_84205099_71D3_4F2B_A6E5_821DA1C8D201_H_
#define SAKURA_CREGEXKEYWORD_84205099_71D3_4F2B_A6E5_821DA1C8D201_H_
#pragma once

#include "_main/global.h"
#include "extmodule/CBregexp.h"
#include "config/maxdata.h" //MAX_REGEX_KEYWORD
#if !defined(_WIN32)
#include "onig_time_limit.h"
#endif

struct STypeConfig;

//@@@ 2001.11.17 add start MIK
struct RegexKeywordInfo {
	int	m_nColorIndex;		//色指定番号
};
//@@@ 2001.11.17 add end MIK

//!	正規表現キーワード検索情報構造体
typedef struct RegexInfo_t {
	BREGEXP_W	*pBregexp;	//BREGEXP_W構造体
	int    nStatus;		//状態(EMPTY,CLOSE,OPEN,ACTIVE,ERROR)
	int    nMatch;		//このキーワードのマッチ状態(EMPTY,MATCH,NOMATCH)
	int    nOffset;		//マッチした位置
	int    nLength;		//マッチした長さ
	int    nHead;		//先頭のみチェックするか？
	int    nFlag;           //色指定のチェックが入っているか？ YES=RK_EMPTY, NO=RK_NOMATCH
#if !defined(_WIN32)
	sakura_regex_budget	sTime;	//1.0.2：このキーワードの検索に使ってよい時間
	bool	bSlow;			//1.0.2：時間がかかりすぎて使うのをやめたことのある式（ほかの文書等で）。長くは待たない
	int64_t	nSlowTime;		//1.0.2：全部のキーワードの合計（m_nTotalTime）に入れた時間
#endif
} REGEX_INFO;

class CStringRef;

//!	正規表現キーワードクラス
/*!
	正規表現キーワードを扱う。
*/
class CRegexKeyword : public CBregexp {
public:
	CRegexKeyword(LPCWSTR);
	~CRegexKeyword();

	//! 行検索開始
	BOOL RegexKeyLineStart( void );
	//! 行検索
	BOOL RegexIsKeyword( const CStringRef& cStr, int nPos, int *nMatchLen, int *nMatchColor );
	//! タイプ設定
	BOOL RegexKeySetTypes( const STypeConfig *pTypesPtr );

	//! 書式(囲み)チェック
	static BOOL RegexKeyCheckSyntax( const WCHAR *s );

	static DWORD GetNewMagicNumber();

#if !defined(_WIN32)
	//! 1.0.2（卡死测试）、Mac 版：時間がかかりすぎて使うのをやめたキーワードがあるか（設定を変えるまで、そのキーワードの色は付かない）
	bool HasTimedOutKeyword() const noexcept
	{
		return m_bUseRegexKeyword && std::any_of( m_sInfo, m_sInfo + m_nRegexKeyCount, []( const REGEX_INFO& info ){ return info.sTime.timed_out != 0; } );
	}
	//! 画面を描く・印刷する・色付きでコピーするはじめ：検索に使ってよい時間を計り直す（時間がかかりすぎてやめたものは、やめたまま）
	void RestartTime( const sakura_regex_budget& sTime ) noexcept
	{
		if( !m_bUseRegexKeyword ) return;
		for( int i = 0; i < m_nRegexKeyCount; i++ ){
			if( !m_sInfo[i].sTime.timed_out ) SetTime( m_sInfo[i], sTime );
		}
		m_nTotalTime = 0;
		m_nTotalLimit = static_cast<int64_t>( sTime.limit_ns / 2 );
	}
#endif

protected:
	//! コンパイル
	BOOL RegexKeyCompile(void);
	//! 変数初期化
	BOOL RegexKeyInit( void );

public:
	int				m_nTypeIndex = -1;			//!< 現在のタイプ設定番号
	bool			m_bUseRegexKeyword;			//!< 正規表現キーワードを使用する・しない

private:
	const STypeConfig*	m_pTypes = nullptr;		//!< タイプ設定へのポインタ(呼び出し側が持っているもの)
	int				m_nTypeId = -1;				//!< タイプ設定ID
	DWORD			m_nCompiledMagicNumber;		//!< コンパイル済みか？
	int				m_nRegexKeyCount;			//!< 現在のキーワード数
	REGEX_INFO		m_sInfo[MAX_REGEX_KEYWORD];	//!< キーワード一覧(BREGEXPコンパイル対象)
	WCHAR			m_szMsg[256];				//!< BREGEXP_Wからのメッセージを保持する
#if !defined(_WIN32)
	// 1.0.2（卡死测试）、Mac 版：時間がかかりすぎるキーワードを使うのをやめる
	static constexpr uint64_t SHORT_LIMIT_NS = UINT64_C(50000000);	//!< 短いほうの持ち時間（50 ミリ秒）
	int64_t			m_nTotalTime = 0;			//!< 画面を 1 回描く間に、使っているキーワードの遅い検索にかかった時間の合計（ナノ秒。nSlowTime の合計）
	int64_t			m_nTotalLimit = INT64_C(500000000);	//!< その上限

	//! 持ち時間を決める。時間がかかりすぎると分かっている式は短くする
	static void SetTime( REGEX_INFO& info, const sakura_regex_budget& sTime ) noexcept
	{
		info.sTime = sTime;
		info.nSlowTime = 0;
		if( info.bSlow ) info.sTime.limit_ns = std::min( sTime.limit_ns, SHORT_LIMIT_NS );
	}
	void AddSlowTime( REGEX_INFO& info, int64_t nTime ) noexcept
	{
		m_nTotalTime += nTime - info.nSlowTime;
		info.nSlowTime = nTime;
	}
	void GiveUp( int nIndex );
	void LimitTotalTime();
#endif
};

//@@@ 2001.11.17 add end MIK
#endif /* SAKURA_CREGEXKEYWORD_84205099_71D3_4F2B_A6E5_821DA1C8D201_H_ */
