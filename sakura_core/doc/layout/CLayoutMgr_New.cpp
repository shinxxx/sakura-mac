/*!	@file
	@brief テキストのレイアウト情報管理

	@author Norio Nakatani
*/
/*
	Copyright (C) 1998-2001, Norio Nakatani
	Copyright (C) 2001, MIK
	Copyright (C) 2002, MIK, aroka, genta, YAZAKI, novice
	Copyright (C) 2003, genta
	Copyright (C) 2004, Moca, genta
	Copyright (C) 2005, D.S.Koba, Moca
	Copyright (C) 2009, nasukoji
	Copyright (C) 2018-2022, Sakura Editor Organization

	This source code is designed for sakura editor.
	Please contact the copyright holder to use this code for other purpose.
*/

#include "StdAfx.h"
#include "doc/CEditDoc.h" /// 2003/07/20 genta
#include "doc/layout/CLayoutMgr.h"
#include "doc/layout/CLayout.h"/// 2002/2/10 aroka
#include "charset/charcode.h"
#include "mem/CMemoryIterator.h"
#include "util/window.h"
#include "config/app_constants.h"

/*!
	行頭禁則文字に該当するかを調べる．

	@param[in] wc 調べる文字
	@retval true 禁則文字に該当
	@retval false 禁則文字に該当しない
*/
bool CLayoutMgr::IsKinsokuHead( WCHAR wc ) const
{
	return m_pszKinsokuHead_1.exist(wc);
}

/*!
	行末禁則文字に該当するかを調べる．

	@param[in] wc 調べる文字
	@retval true 禁則文字に該当
	@retval false 禁則文字に該当しない
*/
bool CLayoutMgr::IsKinsokuTail( WCHAR wc ) const
{
	return m_pszKinsokuTail_1.exist(wc);
}

/*!
	禁則対象句読点に該当するかを調べる．

	@param[in] wc 調べる文字
	@retval true 禁則文字に該当
	@retval false 禁則文字に該当しない
*/
bool CLayoutMgr::IsKinsokuKuto( WCHAR wc ) const
{
	return m_pszKinsokuKuto_1.exist(wc);
}

/*!
	@brief 行の長さを計算する (2行目以降の字下げ無し)
	
	字下げを行わないので，常に0を返す．
	引数は使わない．
	
	@return 1行の表示文字数 (常に0)
	
	@author genta
	@date 2002.10.01
*/
CLayoutInt CLayoutMgr::getIndentOffset_Normal( CLayout* )
{
	return CLayoutInt(0);
}

/*!
	@brief インデント幅を計算する (Tx2x)
	
	前の行の最後のTABの位置をインデント位置として返す．
	ただし，残り幅が6文字未満の場合はインデントを行わない．
	
	@author Yazaki
	@return インデントすべき文字数
	
	@date 2002.10.01 
	@date 2002.10.07 YAZAKI 名称変更, 処理見直し
*/
CLayoutInt CLayoutMgr::getIndentOffset_Tx2x( CLayout* pLayoutPrev )
{
	//	前の行が無いときは、インデント不要。
	if ( pLayoutPrev == nullptr ) return CLayoutInt(0);

	CLayoutInt nIpos = pLayoutPrev->GetIndent();

	//	前の行が折り返し行ならばそれに合わせる
	if( pLayoutPrev->GetLogicOffset() > 0 )
		return nIpos;
	
	CMemoryIterator it = CreateCMemoryIterator(pLayoutPrev);
	while( !it.end() ){
		it.scanNext();
		if ( it.getIndexDelta() == 1 && it.getCurrentChar() == WCODE::TAB ){
			nIpos = it.getColumn() + it.getColumnDelta();
		}
		it.addDelta();
	}
	// 2010.07.06 Moca TAB=8などの場合に折り返すと無限ループする不具合の修正. 6固定を m_nTabSpace + 2に変更
	if ( GetMaxLineLayout() - nIpos < GetTabSpace() + (2 * m_nCharLayoutXPerKeta) ){
		nIpos = t_max(CLayoutInt(0), GetMaxLineLayout() - (GetTabSpace() + (2 * m_nCharLayoutXPerKeta))); // 2013.05.12 Chg:0だったのを最大幅に変更
	}
	return nIpos;	//	インデント
}

/*!
	@brief インデント幅を計算する (スペース字下げ版)
	
	論理行行頭のホワイトスペースの終わりインデント位置として返す．
	ただし，残り幅が6文字未満の場合はインデントを行わない．
	
	@author genta
	@return インデントすべき文字数
	
	@date 2002.10.01 
*/
CLayoutInt CLayoutMgr::getIndentOffset_LeftSpace( CLayout* pLayoutPrev )
{
	//	前の行が無いときは、インデント不要。
	if ( pLayoutPrev == nullptr ) return CLayoutInt(0);

	//	インデントの計算
	CLayoutInt nIpos = pLayoutPrev->GetIndent();
	
	//	Oct. 5, 2002 genta
	//	折り返しの3行目以降は1つ前の行のインデントに合わせる．
	if( pLayoutPrev->GetLogicOffset() > 0 )
		return nIpos;
	
	//	2002.10.07 YAZAKI インデントの計算
	CMemoryIterator it = CreateCMemoryIterator(pLayoutPrev);

	//	Jul. 20, 2003 genta 自動インデントに準じた動作にする
	bool bZenSpace = m_pTypeConfig->m_bAutoIndent_ZENSPACE;
	const WCHAR* szSpecialIndentChar = m_pTypeConfig->m_szIndentChars;
	while( !it.end() ){
		it.scanNext();
		if ( it.getIndexDelta() == 1 && WCODE::IsIndentChar(it.getCurrentChar(),bZenSpace) )
		{
			//	インデントのカウントを継続する
		}
		//	Jul. 20, 2003 genta インデント対象文字
		else if( szSpecialIndentChar[0] != LCHAR('\0') ){
			// 1.0.2：文字の長さは 1 か 2 とは限らない（異体字セレクタの付いた字は 3 以上。WCHAR buf[3] の外に書いていた。卡死测试）
			const sakura::wstring buf( it.getCurrentPos(), size_t(static_cast<int>(it.getIndexDelta())) );
			if( nullptr != wcsstr( szSpecialIndentChar, buf.c_str() )){
				//	インデントのカウントを継続する
			}
			else {
				nIpos = it.getColumn();	//	終了
				break;
			}
		}
		else {
			nIpos = it.getColumn();	//	終了
			break;
		}
		it.addDelta();
	}
	if( it.end() ){
		nIpos = it.getColumn();	//	終了
	}
	// 2010.07.06 Moca TAB=8などの場合に折り返すと無限ループする不具合の修正. 6固定を m_nTabSpace + 2に変更
	if ( GetMaxLineLayout() - nIpos < GetTabSpace() + (2 * m_nCharLayoutXPerKeta) ){
		nIpos = t_max(CLayoutInt(0), GetMaxLineLayout() - (GetTabSpace() + (2 * m_nCharLayoutXPerKeta))); // 2013.05.12 Chg:0だったのを最大幅に変更
	}
	return nIpos;	//	インデント
}

/*!
	@brief  テキスト最大幅を算出する

	指定されたラインを走査してテキストの最大幅を作成する。
	全て削除された時は未算出状態に戻す。

	@param bCalLineLen	[in] 各レイアウト行の長さの算出も行う
	@param nStart		[in] 算出開始レイアウト行
	@param nEnd			[in] 算出終了レイアウト行

	@retval TRUE 最大幅が変化した
	@retval FALSE 最大幅が変化しなかった

	@note nStart, nEndが両方とも-1の時、全ラインを走査する
		  範囲が指定されている場合は最大幅の拡大のみチェックする

	@date 2009.08.28 nasukoji	新規作成
*/
BOOL CLayoutMgr::CalculateTextWidth( BOOL bCalLineLen, CLayoutInt nStart, CLayoutInt nEnd )
{
	BOOL bRet = FALSE;
	BOOL bOnlyExpansion = TRUE;		// 最大幅の拡大のみをチェックする
	CLayoutInt nMaxLen = CLayoutInt(0);
	CLayoutInt nMaxLineNum = CLayoutInt(0);

	CLayoutInt nLines = GetLineCount();		// テキストのレイアウト行数

	// 開始・終了位置がどちらも指定されていない
	if( nStart < 0 && nEnd < 0 )
		bOnlyExpansion = FALSE;		// 最大幅の拡大・縮小をチェックする

	if( nStart < 0 )			// 算出開始行の指定なし
		nStart = 0;
	else if( nStart > nLines )	// 範囲オーバー
		nStart = nLines;
	
	if( nEnd < 0 || nEnd >= nLines )	// 算出終了行の指定なし または 文書行数以上
		nEnd = nLines;
	else
		nEnd++;					// 算出終了行の次行

	CLayout* pLayout;

	// Mac 版 性能第 5 步：全行・幅の再計算なしのときは、幅ごとの行数から同じ結果を出す（結果は下の全行走査と同じ）
	bool bFast = false;
	if( !bOnlyExpansion && !bCalLineLen ){
		bFast = CalculateTextWidthAllFast( &nMaxLen, &nMaxLineNum );
		if( bFast && s_bWidthSelfCheck ){
			CLayoutInt nLen2(0), nLine2(0);
			CLayoutInt i2(0);
			for( CLayout* p = m_pLayoutTop; p; p = p->GetNextLayout(), i2++ ){
				if( nLen2 < p->GetLayoutWidth() ){
					nLen2 = p->GetLayoutWidth();
					nLine2 = i2;
					if( nLen2 >= MAXLINEKETAS * GetWidthPerKeta() ) break;
				}
			}
			if( nLen2 != nMaxLen || ( Int(nLen2) && nLine2 != nMaxLineNum ) ){
				s_nWidthSelfCheckMismatch++;
				nMaxLen = nLen2;
				nMaxLineNum = nLine2;
			}
		}
	}
	m_nWidthHintFrom = m_nWidthHintTo = CLayoutInt(-1);
	if( bFast ){
		nEnd = nStart;	// 下の走査はしない
	}

	// 算出開始レイアウト行を探す
	// 2013.05.13 SearchLineByLayoutYを使う
	if( bFast ){
		pLayout = nullptr;
	}else if( nStart == 0 ){
		pLayout = m_pLayoutTop;
	}else{
		pLayout = SearchLineByLayoutY(nStart);
	}
#if 0
	if( nStart * 2 < nLines ){
		// 前方からサーチ
		CLayoutInt nCount = CLayoutInt(0);
		pLayout = m_pLayoutTop;
		while( NULL != pLayout ){
			if( nStart == nCount ){
				break;
			}
			pLayout = pLayout->GetNextLayout();
			nCount++;
		}
	}else{
		// 後方からサーチ
		CLayoutInt nCount = CLayoutInt( m_nLines - 1 );
		pLayout = m_pLayoutBot;
		while( NULL != pLayout ){
			if( nStart == nCount ){
				break;
			}
			pLayout = pLayout->GetPrevLayout();
			nCount--;
		}
	}
#endif

	// レイアウト行の最大幅を取り出す
	for( CLayoutInt i = nStart; i < nEnd; i++ ){
		if( !pLayout )
			break;

		// レイアウト行の長さを算出する
		if( bCalLineLen ){
			CLayoutInt nWidth = pLayout->CalcLayoutWidth(*this) + CLayoutInt(pLayout->GetLayoutEol().GetLen()>0?1+m_nSpacing:0);
			WidthCountRemove( pLayout->GetLayoutWidth() );
			pLayout->SetLayoutWidth( nWidth );
			WidthCountAdd( nWidth );
		}

		// 最大幅を更新
		if( nMaxLen < pLayout->GetLayoutWidth() ){
			nMaxLen = pLayout->GetLayoutWidth();
			nMaxLineNum = i;		// 最大幅のレイアウト行

			// アプリケーションの最大幅となったら算出は停止
			if( nMaxLen >= MAXLINEKETAS * GetWidthPerKeta() && !bCalLineLen )
				break;
		}

		// 次のレイアウト行のデータ
		pLayout = pLayout->GetNextLayout();
	}

	// テキストの幅の変化をチェック
	if( Int(nMaxLen) ){
		// 最大幅が拡大した または 最大幅の拡大のみチェックでない
		if( m_nTextWidth < nMaxLen || !bOnlyExpansion ){
			m_nTextWidthMaxLine = nMaxLineNum;
			if( m_nTextWidth != nMaxLen ){	// 最大幅変化あり
				m_nTextWidth = nMaxLen;
				bRet = TRUE;
			}
		}
	}else if( Int(m_nTextWidth) && !Int(nLines) ){
		// 全削除されたら幅の記憶をクリア
		m_nTextWidthMaxLine = 0;
		m_nTextWidth = 0;
		bRet = TRUE;
	}
	
	return bRet;
}

/*!
	@brief  各行のレイアウト行長の記憶をクリアする
	
	@note 折り返し方法が「折り返さない」以外の時は、パフォーマンスの低下を
		  防止する目的で各行のレイアウト行長(m_nLayoutWidth)を計算していない。
		  後で設計する人が誤って使用してしまうかもしれないので「折り返さない」
		  以外の時はクリアしておく。
		  パフォーマンスの低下が気にならない程なら、全ての折り返し方法で計算
		  するようにしても良いと思う。

	@date 2009.08.28 nasukoji	新規作成
*/
void CLayoutMgr::ClearLayoutLineWidth( void )
{
	CLayout* pLayout = m_pLayoutTop;

	while( pLayout ){
		pLayout->SetLayoutWidth( CLayoutInt(0) );	// レイアウト行長をクリア（ブロックの最大幅も調べ直しにする）
		pLayout = pLayout->GetNextLayout();		// 次のレイアウト行のデータ
	}
	WidthCountClear();
}

// ---------------------------------------------------------------------------
// Mac 版 性能第 5 步：幅ごとの行数
// ---------------------------------------------------------------------------

std::atomic<bool>	CLayoutMgr::s_bWidthSelfCheck{ false };
std::atomic<int>	CLayoutMgr::s_nWidthSelfCheckMismatch{ 0 };
std::atomic<int>	CLayoutMgr::s_nWidthFastScan{ 0 };
std::atomic<int>	CLayoutMgr::s_nWidthFullScan{ 0 };
std::atomic<int>	CLayoutMgr::s_nWidthFallback{ 0 };

void CLayoutMgr::WidthCountAdd( CLayoutInt nWidth )
{
	const int w = (Int)nWidth;
	if( w == 0 ) return;
	if( m_widthLast == m_widthCounts.end() || m_widthLast->first != w ){
		m_widthLast = m_widthCounts.try_emplace( w, 0 ).first;
	}
	m_widthLast->second++;
}

void CLayoutMgr::WidthCountRemove( CLayoutInt nWidth )
{
	const int w = (Int)nWidth;
	if( w == 0 ) return;
	if( m_widthLast == m_widthCounts.end() || m_widthLast->first != w ){
		m_widthLast = m_widthCounts.find( w );
		if( m_widthLast == m_widthCounts.end() ) return;
	}
	if( --m_widthLast->second <= 0 ){
		m_widthCounts.erase( m_widthLast );
		m_widthLast = m_widthCounts.end();
	}
}

void CLayoutMgr::WidthCountClear()
{
	m_widthCounts.clear();
	m_widthLast = m_widthCounts.end();
}

/*!
	全行を調べたときと同じ「最大幅・最大幅の行」を出す。

	全行走査（CalculateTextWidth の下の部分）の結果は
	- アプリケーションの最大幅（MAXLINEKETAS 桁）以上の行があれば、先頭から見て最初のその行（そこで走査をやめる）
	- なければ、いちばん幅の広い行のうち最初の行
	なので、いちばん広い幅とその幅の行数が分かっていれば、
	- 編集された範囲の中にその幅の行が全部あるなら、範囲の中の最初の行
	- そうでなければ、先頭から見て最初に見つかったところでやめる
	で同じ結果になる。

	@retval false 幅ごとの行数が使えない（下の全行走査をする）
*/
bool CLayoutMgr::CalculateTextWidthAllFast( CLayoutInt* pnMaxLen, CLayoutInt* pnMaxLineNum )
{
	if( m_widthCounts.empty() ){
		// 幅のある行がない：全行走査の結果も 0
		*pnMaxLen = CLayoutInt(0);
		*pnMaxLineNum = CLayoutInt(0);
		s_nWidthFastScan++;
		return true;
	}
	const int nWidest = m_widthCounts.rbegin()->first;
	const int nLimit = (Int)( MAXLINEKETAS * GetWidthPerKeta() );
	const bool bOver = nWidest >= nLimit;

	// 編集された範囲の中だけで決まるか
	if( !bOver && m_nWidthHintFrom >= CLayoutInt(0) && m_nWidthHintTo >= m_nWidthHintFrom && m_nWidthHintFrom < m_nLines ){
		const int nWant = m_widthCounts.rbegin()->second;
		int nFound = 0;
		CLayoutInt nFirst(-1);
		CLayoutInt i = m_nWidthHintFrom;
		for( CLayout* p = SearchLineByLayoutY( m_nWidthHintFrom ); p && i <= m_nWidthHintTo && nFound < nWant; p = p->GetNextLayout(), i++ ){
			if( (Int)p->GetLayoutWidth() == nWidest ){
				if( nFound == 0 ) nFirst = i;
				nFound++;
			}
		}
		if( nFound == nWant ){
			*pnMaxLen = CLayoutInt(nWidest);
			*pnMaxLineNum = nFirst;
			s_nWidthFastScan++;
			return true;
		}
	}

	// Mac 版 性能第 8 步：ブロックごとの最大幅を覚えておき、その幅の行がないブロックは飛ばす。
	// （行番号の入った 100 万行のファイルでは最大幅の行が末尾近くにあり、先頭近くの最大幅の行を編集するたびに
	//   全部の行を見ていた：100 万行で 20 ms、500 万行で 44 ms。見つける行は下の走査と同じ「先頭から最初の行」）
	if( m_pBlockTop != nullptr ){
		CLayoutInt nBlockTop(0);
		for( SLayoutBlock* pBlock = m_pBlockTop; pBlock; nBlockTop += CLayoutInt(pBlock->nCount), pBlock = pBlock->pNext ){
			if( pBlock->nMaxWidth < 0 ){
				int nMax = 0;
				const CLayout* p = pBlock->pFirst;
				for( int k = 0; k < pBlock->nCount && p; k++, p = p->GetNextLayout() ){
					if( nMax < (Int)p->GetLayoutWidth() ) nMax = (Int)p->GetLayoutWidth();
				}
				pBlock->nMaxWidth = nMax;
				s_nWidthFullScan += pBlock->nCount;
			}
			if( bOver ? pBlock->nMaxWidth < nLimit : pBlock->nMaxWidth != nWidest ) continue;
			CLayoutInt i = nBlockTop;
			const CLayout* p = pBlock->pFirst;
			for( int k = 0; k < pBlock->nCount && p; k++, p = p->GetNextLayout(), i++ ){
				const int w = (Int)p->GetLayoutWidth();
				if( bOver ? w >= nLimit : w == nWidest ){
					*pnMaxLen = CLayoutInt(w);
					*pnMaxLineNum = i;
					s_nWidthFastScan++;
					return true;
				}
			}
		}
		// 見つからなかった（ブロックに入っていない行がある等）：下の走査に任せる
	}

	// 先頭から、最初に見つかったところまで
	CLayoutInt i(0);
	for( CLayout* p = m_pLayoutTop; p; p = p->GetNextLayout(), i++ ){
		const int w = (Int)p->GetLayoutWidth();
		if( bOver ? w >= nLimit : w == nWidest ){
			*pnMaxLen = CLayoutInt(w);
			*pnMaxLineNum = i;
			s_nWidthFastScan++;
			s_nWidthFullScan += (Int)i + 1;
			return true;
		}
	}
	// ここには来ないはず（数え違い）：全行走査に任せる
	s_nWidthFallback++;
	return false;
}
