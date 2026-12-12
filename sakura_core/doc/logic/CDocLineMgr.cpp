/*!	@file
	@brief 行データの管理

	@author Norio Nakatani
	@date 1998/03/05  新規作成
	@date 2001/06/23 N.Nakatani 単語単位で検索する機能を実装
	@date 2001/06/23 N.Nakatani WhereCurrentWord()変更 WhereCurrentWord_2をコールするようにした
	@date 2005/09/25 D.S.Koba GetSizeOfCharで書き換え
*/
/*
	Copyright (C) 1998-2001, Norio Nakatani
	Copyright (C) 2000, genta, ao
	Copyright (C) 2001, genta, jepro, hor
	Copyright (C) 2002, hor, aroka, MIK, Moca, genta, frozen, Azumaiya, YAZAKI
	Copyright (C) 2003, Moca, ryoji, genta, かろと
	Copyright (C) 2004, genta, Moca
	Copyright (C) 2005, D.S.Koba, ryoji, かろと
	Copyright (C) 2018-2026, Sakura Editor Organization

	This source code is designed for sakura editor.
	Please contact the copyright holder to use this code for other purpose.
*/

#include "StdAfx.h"
#include "doc/logic/CDocLineMgr.h"

#include "charset/charcode.h"
#include "charset/CCodeFactory.h"
#include "charset/CCodeBase.h"
#include "charset/CCodeMediator.h"
//	Jun. 26, 2001 genta	正規表現ライブラリの差し替え
#include "extmodule/CBregexp.h"
#include "_main/global.h"

//	May 15, 2000 genta
#include "basis/CEol.h"
#include "mem/CMemory.h"// 2002/2/10 aroka

#include "io/CFileLoad.h" // 2002/08/30 Moca
#include "io/CIoBridge.h"
#include "basis/SakuraBasis.h"
#include "parse/CWordParse.h"
#include "util/window.h"
#include "util/file.h"
#include "debug/CRunningTimer.h"

// Oct 6, 2000 ao
#include <stdio.h>

// -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- //
//               コンストラクタ・デストラクタ                  //
// -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- //

CDocLineMgr::CDocLineMgr()
{
	_Init();
}

CDocLineMgr::~CDocLineMgr()
{
	DeleteAllLine();
}

// -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- //
//                      行データの管理                         //
// -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- //

//! pPosの直前に新しい行を挿入
CDocLine* CDocLineMgr::InsertNewLine(CDocLine* pPos)
{
	CDocLine* pcDocLineNew = new (m_docLineMemRes->allocate(sizeof(CDocLine))) CDocLine();
	_InsertBeforePos(pcDocLineNew,pPos);
	return pcDocLineNew;
}

//! 最下部に新しい行を挿入
CDocLine* CDocLineMgr::AddNewLine()
{
	CDocLine* pcDocLineNew = new (m_docLineMemRes->allocate(sizeof(CDocLine))) CDocLine();
	_PushBottom(pcDocLineNew);
	return pcDocLineNew;
}

//! 全ての行を削除する
void CDocLineMgr::DeleteAllLine()
{
	CDocLine* pDocLine = m_pDocLineTop;
	while( pDocLine ){
		CDocLine* pDocLineNext = pDocLine->GetNextLine();
		pDocLine->~CDocLine();
		m_docLineMemRes->deallocate(pDocLine, sizeof(CDocLine));
		pDocLine = pDocLineNext;
	}
	BlockDeleteAll();
	_Init();
}

// -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- //
//        Mac 版 性能第 5 步：行のブロック（文字数）           //
// -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- //

void CDocLineMgr::BlockDeleteAll()
{
	SDocLineBlock* pBlock = m_pBlockTop;
	while( pBlock ){
		SDocLineBlock* pNext = pBlock->pNext;
		delete pBlock;
		pBlock = pNext;
	}
	m_pBlockTop = m_pBlockBot = nullptr;
}

//! つないだ（m_pPrev・m_pNext が決まった）行をブロックに入れる：前の行と同じブロック、前がなければ次の行のブロック、どちらもなければ新しいブロック
void CDocLineMgr::BlockLink( CDocLine* pDocLine )
{
	SDocLineBlock* pBlock;
	if( pDocLine->m_pPrev ){
		pBlock = pDocLine->m_pPrev->m_pBlock;
	}else if( pDocLine->m_pNext ){
		pBlock = pDocLine->m_pNext->m_pBlock;
		pBlock->pFirst = pDocLine;
	}else{
		pBlock = new SDocLineBlock();
		pBlock->pFirst = pDocLine;
		m_pBlockTop = m_pBlockBot = pBlock;
	}
	pDocLine->m_pBlock = pBlock;
	pBlock->nCount++;
	pBlock->bDirty = true;

	if( pBlock->nCount > DOCLINE_BLOCK_MAX ){
		// 半分に分ける（後ろ半分を新しいブロックへ）
		const int nKeep = pBlock->nCount / 2;
		CDocLine* p = pBlock->pFirst;
		for( int i = 0; i < nKeep; i++ ) p = p->m_pNext;
		SDocLineBlock* pNew = new SDocLineBlock();
		pNew->pFirst = p;
		pNew->nCount = pBlock->nCount - nKeep;
		pBlock->nCount = nKeep;
		for( int i = 0; i < pNew->nCount; i++, p = p->m_pNext ) p->m_pBlock = pNew;
		pNew->pPrev = pBlock;
		pNew->pNext = pBlock->pNext;
		if( pBlock->pNext ) pBlock->pNext->pPrev = pNew; else m_pBlockBot = pNew;
		pBlock->pNext = pNew;
	}
}

//! 消す行をブロックから外す（pDocLine->m_pNext は消す前の次の行のまま）
void CDocLineMgr::BlockUnlink( CDocLine* pDocLine )
{
	SDocLineBlock* pBlock = pDocLine->m_pBlock;
	if( !pBlock ) return;
	pDocLine->m_pBlock = nullptr;
	pBlock->bDirty = true;
	if( --pBlock->nCount <= 0 ){
		if( pBlock->pPrev ) pBlock->pPrev->pNext = pBlock->pNext; else m_pBlockTop = pBlock->pNext;
		if( pBlock->pNext ) pBlock->pNext->pPrev = pBlock->pPrev; else m_pBlockBot = pBlock->pPrev;
		delete pBlock;
	}else if( pBlock->pFirst == pDocLine ){
		pBlock->pFirst = pDocLine->m_pNext;
	}
}

void CDocLineMgr::BlockRefresh( SDocLineBlock* pBlock )
{
	long long nChars = 0;
	const CDocLine* p = pBlock->pFirst;
	for( int i = 0; i < pBlock->nCount && p; i++, p = p->GetNextLine() ){
		nChars += p->GetLengthWithEOL();
	}
	pBlock->nChars = nChars;
	pBlock->bDirty = false;
}

long long CDocLineMgr::GetTextLength() const
{
	long long nLength = 0;
	for( SDocLineBlock* pBlock = m_pBlockTop; pBlock; pBlock = pBlock->pNext ){
		if( pBlock->bDirty ) BlockRefresh( pBlock );
		nLength += pBlock->nChars;
	}
	return nLength;
}

long long CDocLineMgr::GetOffsetOfLine( CLogicInt nLine, const CDocLine** ppDocLine ) const
{
	if( ppDocLine ) *ppDocLine = nullptr;
	if( nLine < CLogicInt(0) ) nLine = CLogicInt(0);
	long long nOffset = 0;
	int nRest = (Int)nLine;
	for( SDocLineBlock* pBlock = m_pBlockTop; pBlock; pBlock = pBlock->pNext ){
		if( nRest < pBlock->nCount ){
			// このブロックの中
			const CDocLine* p = pBlock->pFirst;
			for( int i = 0; i < nRest; i++, p = p->GetNextLine() ){
				nOffset += p->GetLengthWithEOL();
			}
			if( ppDocLine ) *ppDocLine = p;
			return nOffset;
		}
		if( pBlock->bDirty ) BlockRefresh( pBlock );
		nOffset += pBlock->nChars;
		nRest -= pBlock->nCount;
	}
	return nOffset;	// 最後の行より後：文書の終わり
}

const CDocLine* CDocLineMgr::GetLineAtOffset( long long nOffset, CLogicInt* pnLine, long long* pnLineOffset ) const
{
	if( nOffset < 0 ) nOffset = 0;
	long long nPassed = 0;
	int nLine = 0;
	for( SDocLineBlock* pBlock = m_pBlockTop; pBlock; pBlock = pBlock->pNext ){
		if( pBlock->bDirty ) BlockRefresh( pBlock );
		if( nOffset < nPassed + pBlock->nChars ){
			const CDocLine* p = pBlock->pFirst;
			for( int i = 0; i < pBlock->nCount; i++, p = p->GetNextLine() ){
				const long long nLen = p->GetLengthWithEOL();
				if( nOffset < nPassed + nLen ){
					*pnLine = CLogicInt(nLine);
					*pnLineOffset = nPassed;
					return p;
				}
				nPassed += nLen;
				nLine++;
			}
		}else{
			nPassed += pBlock->nChars;
			nLine += pBlock->nCount;
		}
	}
	*pnLine = CLogicInt(nLine);
	*pnLineOffset = nPassed;
	return nullptr;
}

int CDocLineMgr::GetBlockCount() const
{
	int n = 0;
	for( const SDocLineBlock* p = m_pBlockTop; p; p = p->pNext ) n++;
	return n;
}

bool CDocLineMgr::VerifyBlocks() const
{
	const SDocLineBlock* pBlock = m_pBlockTop;
	const SDocLineBlock* pBlockPrev = nullptr;
	int nInBlock = 0;
	long long nChars = 0;
	int nLines = 0;
	for( const CDocLine* p = m_pDocLineTop; p; p = p->GetNextLine(), nLines++ ){
		if( !pBlock ) return false;
		if( nInBlock == 0 ){
			if( pBlock->pFirst != p || pBlock->pPrev != pBlockPrev || pBlock->nCount <= 0 || pBlock->nCount > DOCLINE_BLOCK_MAX ) return false;
			nChars = 0;
		}
		if( p->m_pBlock != pBlock ) return false;
		nChars += p->GetLengthWithEOL();
		if( ++nInBlock == pBlock->nCount ){
			if( !pBlock->bDirty && pBlock->nChars != nChars ) return false;	// 印がないのに文字数が違う
			pBlockPrev = pBlock;
			pBlock = pBlock->pNext;
			nInBlock = 0;
		}
	}
	return pBlock == nullptr && nInBlock == 0 && m_pBlockBot == pBlockPrev && nLines == (Int)m_nLines;
}

//! 行の削除
void CDocLineMgr::DeleteLine( CDocLine* pcDocLineDel )
{
	//Prev切り離し
	if( pcDocLineDel->GetPrevLine() ){
		pcDocLineDel->GetPrevLine()->m_pNext = pcDocLineDel->GetNextLine();
	}
	else{
		m_pDocLineTop = pcDocLineDel->GetNextLine();
	}

	//Next切り離し
	if( pcDocLineDel->GetNextLine() ){
		pcDocLineDel->m_pNext->m_pPrev = pcDocLineDel->GetPrevLine();
	}
	else{
		m_pDocLineBot = pcDocLineDel->GetPrevLine();
	}
	
	//参照切り離し
	{
		std::scoped_lock lock{ m_mtxPrevRefer };

		if (m_pCodePrevRefer == pcDocLineDel) {
			m_pCodePrevRefer = pcDocLineDel->GetNextLine();
		}
	}

	BlockUnlink( pcDocLineDel );

	//データ削除
	pcDocLineDel->~CDocLine();
	m_docLineMemRes->deallocate(pcDocLineDel, sizeof(CDocLine));

	//行数減算
	m_nLines--;
	if( CLogicInt(0) == m_nLines ){
		// データがなくなった
		_Init();
	}
}

//! 他のCDocLineMgrの内容を末尾に追加する
//! 元のCDocLineMgrの内容は空になる
void CDocLineMgr::AppendAsMove( CDocLineMgr& other )
{
	if( other.GetDocLineTop() == nullptr ){ return; }

	// 双方向リンクをつなぐ
	other.GetDocLineTop()->m_pPrev = m_pDocLineBot;
	if( m_pDocLineBot != nullptr ){
		m_pDocLineBot->m_pNext = other.GetDocLineTop();
	}

	// 先頭/末尾を更新
	if( m_pDocLineTop == nullptr ){
		m_pDocLineTop = other.GetDocLineTop();
	}
	m_pDocLineBot = other.GetDocLineBottom();

	m_nLines += other.GetLineCount();

	// ブロックもつなぐ
	if( other.m_pBlockTop ){
		other.m_pBlockTop->pPrev = m_pBlockBot;
		if( m_pBlockBot ) m_pBlockBot->pNext = other.m_pBlockTop; else m_pBlockTop = other.m_pBlockTop;
		m_pBlockBot = other.m_pBlockBot;
	}

	// 所有権が移ったので空っぽにしておく
	other._Init();
}

// -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- //
//                   行データへのアクセス                      //
// -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- //

/*!
	指定された番号の行へのポインタを返す

	@param nLine [in] 行番号
	@return 行オブジェクトへのポインタ。該当行がない場合はNULL。
*/
const CDocLine* CDocLineMgr::GetLine( CLogicInt nLine ) const
{
	CLogicInt nCounter;
	CDocLine* pDocLine;
	if( CLogicInt(0) == m_nLines ){
		return nullptr;
	}
	// 2004.03.28 Moca nLineが負の場合のチェックを追加
	if( CLogicInt(0) > nLine || nLine >= m_nLines ){
		return nullptr;
	}

	std::scoped_lock lock{ m_mtxPrevRefer };

	// 2004.03.28 Moca m_pCodePrevReferより、Top,Botのほうが近い場合は、そちらを利用する
	CLogicInt nPrevToLineNumDiff = t_abs( m_nPrevReferLine - nLine );

	// Mac 版 性能第 5 步：先頭・末尾・前回の参照のどれからも遠い行は、ブロックの行数で飛ぶ
	// （100 万行で行ジャンプやスクロールバーのジャンプのたびに数十万行たどっていた。返す行は同じ）
	{
		CLogicInt nDist = t_min( nLine, m_nLines - nLine );
		if( m_pCodePrevRefer != nullptr ) nDist = t_min( nDist, nPrevToLineNumDiff );
		if( nDist > CLogicInt(DOCLINE_BLOCK_MAX * 2) && m_pBlockTop != nullptr ){
			CDocLine* p = nullptr;
			if( nLine < (m_nLines / 2) ){
				int nRest = (Int)nLine;
				for( const SDocLineBlock* pBlock = m_pBlockTop; pBlock; pBlock = pBlock->pNext ){
					if( nRest < pBlock->nCount ){
						p = pBlock->pFirst;
						for( int i = 0; i < nRest; i++ ) p = p->m_pNext;
						break;
					}
					nRest -= pBlock->nCount;
				}
			}else{
				int nRest = (Int)(m_nLines - nLine) - 1;	// 末尾から数えて何番目か
				for( const SDocLineBlock* pBlock = m_pBlockBot; pBlock; pBlock = pBlock->pPrev ){
					if( nRest < pBlock->nCount ){
						p = pBlock->pFirst;
						for( int i = pBlock->nCount - 1 - nRest; i > 0; i-- ) p = p->m_pNext;
						break;
					}
					nRest -= pBlock->nCount;
				}
			}
			if( p != nullptr ){
				m_nPrevReferLine = nLine;
				m_pCodePrevRefer = p;
				m_pDocLineCurrent = p->GetNextLine();
				return p;
			}
		}
	}
	if( m_pCodePrevRefer == nullptr
	  || nLine < nPrevToLineNumDiff
	  || m_nLines - nLine < nPrevToLineNumDiff
	){
		if( m_pCodePrevRefer == nullptr ){
			MY_RUNNINGTIMER( cRunningTimer, LTEXT("CDocLineMgr::GetLine() 	m_pCodePrevRefer == NULL") );
		}

		if( nLine < (m_nLines / 2) ){
			nCounter = CLogicInt(0);
			pDocLine = m_pDocLineTop;
			while( pDocLine ){
				if( nLine == nCounter ){
					m_nPrevReferLine = nLine;
					m_pCodePrevRefer = pDocLine;
					m_pDocLineCurrent = pDocLine->GetNextLine();
					return pDocLine;
				}
				pDocLine = pDocLine->GetNextLine();
				nCounter++;
			}
		}
		else{
			nCounter = m_nLines - CLogicInt(1);
			pDocLine = m_pDocLineBot;
			while( nullptr != pDocLine ){
				if( nLine == nCounter ){
					m_nPrevReferLine = nLine;
					m_pCodePrevRefer = pDocLine;
					m_pDocLineCurrent = pDocLine->GetNextLine();
					return pDocLine;
				}
				pDocLine = pDocLine->GetPrevLine();
				nCounter--;
			}
		}
	}
	else{
		if( nLine == m_nPrevReferLine ){
			m_nPrevReferLine = nLine;
			m_pDocLineCurrent = m_pCodePrevRefer->GetNextLine();
			return m_pCodePrevRefer;
		}
		else if( nLine > m_nPrevReferLine ){
			nCounter = m_nPrevReferLine + CLogicInt(1);
			pDocLine = m_pCodePrevRefer->GetNextLine();
			while( nullptr != pDocLine ){
				if( nLine == nCounter ){
					m_nPrevReferLine = nLine;
					m_pCodePrevRefer = pDocLine;
					m_pDocLineCurrent = pDocLine->GetNextLine();
					return pDocLine;
				}
				pDocLine = pDocLine->GetNextLine();
				++nCounter;
			}
		}
		else{
			nCounter = m_nPrevReferLine - CLogicInt(1);
			pDocLine = m_pCodePrevRefer->GetPrevLine();
			while( nullptr != pDocLine ){
				if( nLine == nCounter ){
					m_nPrevReferLine = nLine;
					m_pCodePrevRefer = pDocLine;
					m_pDocLineCurrent = pDocLine->GetNextLine();
					return pDocLine;
				}
				pDocLine = pDocLine->GetPrevLine();
				nCounter--;
			}
		}
	}
	return nullptr;
}

// -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- //
//                         実装補助                            //
// -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- //

void CDocLineMgr::_Init()
{
	std::scoped_lock lock{ m_mtxPrevRefer };

	m_pDocLineTop = nullptr;
	m_pDocLineBot = nullptr;
	m_nLines = CLogicInt(0);
	m_nPrevReferLine = CLogicInt(0);
	m_pCodePrevRefer = nullptr;
	m_pDocLineCurrent = nullptr;
	m_pBlockTop = m_pBlockBot = nullptr;	// ブロックは消してある（DeleteAllLine・最後の行の DeleteLine）か、相手に移してある（AppendAsMove）

	CDiffManager::getInstance()->SetDiffUse(false);	/* DIFF使用中 */	//@@@ 2002.05.25 MIK     //##後でCDocListener::OnClear (OnAfterClose) を作成し、そこに移動
}

// -- -- チェーン関数 -- -- // 2007.10.11 kobake 作成
//!最下部に挿入
void CDocLineMgr::_PushBottom(CDocLine* pDocLineNew)
{
	if( !m_pDocLineTop ){
		m_pDocLineTop = pDocLineNew;
	}
	pDocLineNew->m_pPrev = m_pDocLineBot;

	if( m_pDocLineBot ){
		m_pDocLineBot->m_pNext = pDocLineNew;
	}
	m_pDocLineBot = pDocLineNew;
	pDocLineNew->m_pNext = nullptr;

	++m_nLines;
	BlockLink( pDocLineNew );
}

//!pPosの直前に挿入。pPosにNULLを指定した場合は、最下部に追加。
void CDocLineMgr::_InsertBeforePos(CDocLine* pDocLineNew, CDocLine* pPos)
{
	//New.Nextを設定
	pDocLineNew->m_pNext = pPos;

	//New.Prev, Other.Prevを設定
	if(pPos){
		pDocLineNew->m_pPrev = pPos->GetPrevLine();
		pPos->m_pPrev = pDocLineNew;
	}
	else{
		pDocLineNew->m_pPrev = m_pDocLineBot;
		m_pDocLineBot = pDocLineNew;
	}

	//Other.Nextを設定
	if( pDocLineNew->GetPrevLine() ){
		pDocLineNew->GetPrevLine()->m_pNext = pDocLineNew;
	}
	else{
		m_pDocLineTop = pDocLineNew;
	}

	//行数を加算
	++m_nLines;
	BlockLink( pDocLineNew );
}

#if 0 // 未使用（呼出不可）なので一旦無効化しておく

//! pPosの直後に挿入。pPosにNULLを指定した場合は、先頭に追加。
void CDocLineMgr::_InsertAfterPos(CDocLine* pDocLineNew, CDocLine* pPos)
{
	//New.Prevを設定
	pDocLineNew->m_pPrev = pPos;

	//New.Next, Other.Nextを設定
	if( pPos ){
		pDocLineNew->m_pNext = pPos->GetNextLine();
		pPos->m_pNext = pDocLineNew;
	}
	else{
		pDocLineNew->m_pNext = m_pDocLineTop;
		m_pDocLineTop = pDocLineNew;
	}

	//Other.Prevを設定
	if( pDocLineNew->GetNextLine() ){
		pDocLineNew->m_pNext->m_pPrev = pDocLineNew;
	}
	else{
		m_pDocLineBot = pDocLineNew;
	}

	//行数を加算
	m_nLines++;
}

#endif // if 0

/*! 順アクセスモード：先頭行を得る

	@param pnLineLen [out] 行の長さが返る。
	@return 1行目の先頭へのポインタ。
	データが1行もないときは、長さ0、ポインタNULLが返る。

*/
LPCWSTR CDocLineMgr::GetFirstLinrStr(int& nLineLen)
{
	std::scoped_lock lock{ m_mtxPrevRefer };

	const WCHAR* pszLine;
	if (CLogicInt(0) == GetLineCount()) {
		pszLine = nullptr;
		nLineLen = 0;
	}
	else {
		pszLine = GetDocLineTop()->GetDocLineStrWithEOL( &nLineLen );

		m_pDocLineCurrent = GetDocLineTop()->GetNextLine();
	}

	return pszLine;
}

/*!
	指定された行番号の文字列と改行コードを除く長さを取得
	
	@author Moca
	@date 2003.06.22
*/
const WCHAR* CDocLineMgr::GetLineStrWithoutEOL(
	CLogicInt nLine,
	int& nLineLen
) const
{
	nLineLen = 0;

	const auto pDocLine = GetLine(nLine);
	if (!pDocLine) {
		return nullptr;
	}

	nLineLen = pDocLine->GetLengthWithoutEOL();

	return pDocLine->GetPtr();
}

/*!
	順アクセスモード：次の行を得る

	@param pnLineLen [out] 行の長さが返る。
	@return 次行の先頭へのポインタ。
	GetFirstLinrStr()が呼び出されていないとNULLが返る

*/
LPCWSTR CDocLineMgr::GetNextLinrStr(int& nLineLen)
{
	std::scoped_lock lock{ m_mtxPrevRefer };

	const WCHAR* pszLine;
	if (!m_pDocLineCurrent && !m_pDocLineTop) {
		pszLine = nullptr;
		nLineLen = 0;
	}
	else {
		if (!m_pDocLineCurrent) {
			m_pDocLineCurrent = m_pDocLineTop;
		}

		pszLine = m_pDocLineCurrent->GetDocLineStrWithEOL( &nLineLen );

		m_pDocLineCurrent = m_pDocLineCurrent->GetNextLine();
	}

	return pszLine;
}

// -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- //
//                         デバッグ                            //
// -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- //

/*!	@brief CDocLineMgrDEBUG用

	@date 2004.03.18 Moca
		m_pDocLineCurrentとm_pCodePrevReferがデータチェーンの
		要素を指しているかの検証機能を追加．

*/
void CDocLineMgr::DUMP()
{
#if ENABLE_DEBUG_DUMP

	std::scoped_lock lock{ m_mtxPrevRefer };

	MYTRACE( LTEXT("------------------------\n") );

	CDocLine* pDocLine;
	CDocLine* pDocLineNext;
	CDocLine* pDocLineEnd = nullptr;
	pDocLine = m_pDocLineTop;

	// 正当性を調べる
	bool bIncludeCurrent = false;
	bool bIncludePrevRefer = false;
	CLogicInt nNum = CLogicInt(0);
	if( m_pDocLineTop && m_pDocLineTop->m_pPrev != nullptr ){
		MYTRACE( LTEXT("error: m_pDocLineTop->m_pPrev != NULL\n"));
	}
	if( m_pDocLineBot && m_pDocLineBot->m_pNext != nullptr ){
		MYTRACE( LTEXT("error: m_pDocLineBot->m_pNext != NULL\n") );
	}
	while( nullptr != pDocLine ){
		if( m_pDocLineCurrent == pDocLine ){
			bIncludeCurrent = true;
		}
		if( m_pCodePrevRefer == pDocLine ){
			bIncludePrevRefer = true;
		}
		if( nullptr != pDocLine->GetNextLine() ){
			if( pDocLine->m_pNext == pDocLine ){
				MYTRACE( LTEXT("error: pDocLine->m_pPrev Invalid value.\n") );
				break;
			}
			if( pDocLine->m_pNext->m_pPrev != pDocLine ){
				MYTRACE( LTEXT("error: pDocLine->m_pNext->m_pPrev != pDocLine.\n") );
				break;
			}
		}else{
			pDocLineEnd = pDocLine;
		}
		pDocLine = pDocLine->GetNextLine();
		nNum++;
	}
	
	if( pDocLineEnd != m_pDocLineBot ){
		MYTRACE( LTEXT("error: pDocLineEnd != m_pDocLineBot") );
	}
	
	if( nNum != m_nLines ){
		MYTRACE( LTEXT("error: nNum(%d) != m_nLines(%d)\n"), nNum, m_nLines );
	}
	if( false == bIncludeCurrent && m_pDocLineCurrent != nullptr ){
		MYTRACE( LTEXT("error: m_pDocLineCurrent=%08lxh Invalid value.\n"), m_pDocLineCurrent );
	}
	if( false == bIncludePrevRefer && m_pCodePrevRefer != nullptr ){
		MYTRACE( LTEXT("error: m_pCodePrevRefer =%08lxh Invalid value.\n"), m_pCodePrevRefer );
	}

	// DUMP
	MYTRACE( LTEXT("m_nLines=%d\n"), m_nLines );
	MYTRACE( LTEXT("m_pDocLineTop=%08lxh\n"), m_pDocLineTop );
	MYTRACE( LTEXT("m_pDocLineBot=%08lxh\n"), m_pDocLineBot );
	pDocLine = m_pDocLineTop;
	while( nullptr != pDocLine ){
		pDocLineNext = pDocLine->GetNextLine();
		MYTRACE( LTEXT("\t-------\n") );
		MYTRACE( LTEXT("\tthis=%08lxh\n"), pDocLine );
		MYTRACE( LTEXT("\tpPrev; =%08lxh\n"), pDocLine->GetPrevLine() );
		MYTRACE( LTEXT("\tpNext; =%08lxh\n"), pDocLine->GetNextLine() );

		MYTRACE( LTEXT("\tm_enumEOLType =%ls\n"), pDocLine->GetEol().GetName() );
		MYTRACE( LTEXT("\tm_nEOLLen =%d\n"), pDocLine->GetEol().GetLen() );

//		MYTRACE( L"\t[%ls]\n", *(pDocLine->m_pLine) );
		MYTRACE( LTEXT("\tpDocLine->m_cLine.GetLength()=[%d]\n"), pDocLine->GetLengthWithEOL() );
		MYTRACE( LTEXT("\t[%ls]\n"), pDocLine->GetPtr() );

		pDocLine = pDocLineNext;
	}
	MYTRACE( LTEXT("------------------------\n") );

#endif // if ENABLE_DEBUG_DUMP

	return;
}
