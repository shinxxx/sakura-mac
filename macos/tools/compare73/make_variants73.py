#!/usr/bin/env python3
"""第 73 步：設定を 1 つ（または組で）変えた対照マクロを作る。
probe73.js（ひな形）の頭に「// SAKURA-INI: 節<TAB>キー<TAB>値」を入れて
app/Tests/MacroSamples/WindowsCompare73V_<番号><名前>.js に書く。
Windows（compare73-windows）は apply_ini73.py で windows-default.ini にこの設定を入れた sakura.ini を作って実行、
Mac（Step64DumpTests.testMacros）は EditorCore.setCommonSetting で入れて実行する。
使い方: make_variants73.py（リポジトリのどこからでも）"""
import os, glob

HERE = os.path.dirname(os.path.abspath(__file__))
SAMPLES = os.path.join(HERE, '..', '..', 'app', 'Tests', 'MacroSamples')

TEXT = 'Types(1)'      # テキスト：nInts=1,120,0,4,-1,-1,0,1,1,0,0,0
CPP = 'Types(2)'       # C/C++  ：nInts=2,10240,0,4,0,-1,0,1,1,0,0,0
WRAP20 = [(TEXT, 'nTextWrapMethod', '1'), (TEXT, 'nInts', '1,20,0,4,-1,-1,0,1,1,0,0,0')]

# 名前、設定（節、キー、値）の一覧、何を見るか
VARIANTS = [
    ('base', [], '既定'),
    # 共通設定 > 編集
    ('AddCRLFWhenCopy', [('Common', 'bAddCRLFWhenCopy', '1')], '折り返し行に改行を付けてコピー'),
    ('NoSelectCopyOff', [('Common', 'bEnableNoSelectCopy', '0')], '選択なしでコピーを可能にする'),
    ('LineModePasteOff', [('Common', 'bEnableLineModePaste', '0')], 'ラインモード貼り付けを可能にする'),
    ('ConvertEOLPaste', [('Common', 'bConvertEOLPaste', '1')], '改行コードを変換して貼り付ける'),
    ('AutoColumnPasteOff', [('Common', 'bAutoColmnPaste', '0')], '矩形コピーのテキストは常に矩形貼り付け'),
    ('CopyAndDisableSelection', [('Common', 'bCopyAndDisablSelection', '1')], 'コピーしたら選択解除'),
    ('NotOverWriteCRLFOff', [('Common', 'bNotOverWriteCRLF', '0')], '改行は上書きしない'),
    ('OverWriteFixMode', [('Common', 'bOverWriteFixMode', '1')], '文字幅に合わせて上書き'),
    ('OverWriteBoxDelete', [('Common', 'bOverWriteBoxDelete', '1')], '矩形入力で選択範囲を削除する'),
    ('EnableExtEol', [('Common', 'bEnableExtEol', '1')], 'NEL,PS,LS を改行コードとして利用する'),
    # 共通設定 > 全般
    ('FreeCursor', [('Common', 'bIsFreeCursorMode', '1')], 'フリーカーソル'),
    ('StopsBothEndsWord', [('Common', 'bStopsBothEndsWhenSearchWord', '1')], '単語単位で移動するときに単語の両端で止まる'),
    ('StopsBothEndsParagraph', [('Common', 'bStopsBothEndsWhenSearchParagraph', '1')], '段落単位で移動するときに段落の両端で止まる'),
    # 共通設定 > 書式
    ('DateFormat', [('Common', 'nDateFormatType', '1'), ('Common', 'szDateFormat', "yy/M/d (ddd) yyyy'年'")], '日付の書式（カスタム）'),
    ('TimeFormat', [('Common', 'nTimeFormatType', '1'), ('Common', 'szTimeFormat', "HH'時'mm'分' tt h:m:s")], '時刻の書式（カスタム）'),
    ('InyouKigou', [('Common', 'szInyouKigou', '# ')], '引用符'),
    # タイプ別設定（テキスト）
    ('AutoIndentOff', [(TEXT, 'bAutoIndent', '0')], 'オートインデント'),
    ('AutoIndentZenspaceOff', [(TEXT, 'bAutoIndent_ZENSPACE', '0')], '日本語空白もインデント'),
    ('InsSpace', [(TEXT, 'bInsSpace', '1')], 'スペースの挿入'),
    ('TabWidth8', [(TEXT, 'nInts', '1,120,0,8,-1,-1,0,1,1,0,0,0')], 'TAB 幅 8'),
    ('RTrimPrevLine', [(TEXT, 'bRTrimPrevLine', '1')], '改行時に末尾の空白を削除'),
    ('IndentChars', [(TEXT, 'szIndentChars', '*>')], 'その他のインデント対象文字'),
    ('Wrap20', WRAP20, '指定桁（20）で折り返す'),
    ('KinsokuHead', WRAP20 + [(TEXT, 'bKinsokuHead', '1')], '行頭禁則'),
    ('KinsokuTail', WRAP20 + [(TEXT, 'bKinsokuTail', '1')], '行末禁則'),
    ('KinsokuRet', WRAP20 + [(TEXT, 'bKinsokuRet', '1')], '改行文字をぶら下げる'),
    ('KinsokuKuto', WRAP20 + [(TEXT, 'bKinsokuKuto', '1')], '句読点をぶら下げる'),
    ('KinsokuKutoHide', WRAP20 + [(TEXT, 'bKinsokuKuto', '1'), (TEXT, 'bKinsokuHide', '1')], 'ぶら下げを隠す'),
    ('WordWrap', [(TEXT, 'nTextWrapMethod', '1'), (TEXT, 'nInts', '1,20,0,4,-1,-1,0,1,1,1,0,0')], '英文ワードラップ'),
    ('IndentLayout', WRAP20 + [(TEXT, 'nIndentLayout', '1')], '折り返し行インデント（論理行先頭）'),
    ('IndentLayout2', WRAP20 + [(TEXT, 'nIndentLayout', '2')], '折り返し行インデント（論理行先頭＋TAB）'),
    ('LineNumLayout', [(TEXT, 'nTextWrapMethod', '1'), (TEXT, 'nInts', '1,20,0,4,-1,-1,0,0,1,0,0,0')], '行番号の表示（折り返し単位）'),
    # タイプ別設定（C/C++）
    ('SmartIndentOff', [(CPP, 'nSmartIndent', '0')], 'スマートインデント'),
    ('IndentCppStringOff', [(CPP, 'bIndentCppStringIgnore', '0')], '文字列の括弧を無視しない'),
    ('IndentCppCommentOff', [(CPP, 'bIndentCppCommentIgnore', '0')], 'コメントの括弧を無視しない'),
    ('IndentCppUndoSep', [(CPP, 'bIndentCppUndoSep', '1')], 'スマートインデントを取り消しで分ける'),
    ('StringTypePLSQL', [(CPP, 'nInts', '2,10240,0,4,0,-1,1,1,1,0,0,0')], '文字列区切り記号エスケープ方法（PL/SQL）'),
    ('StringLineOnly', [(CPP, 'bStringLineOnly', '1')], '文字列は行内のみ'),
    ('StringEndLine', [(CPP, 'bStringLineOnly', '1'), (CPP, 'bStringEndLine', '1')], '終了文字がない場合行末まで'),
    ('LineCommentHash', [(CPP, 'szLineComment', '#')], '行コメント記号'),
    ('BlockComment2', [(CPP, 'szBlockCommentFrom2', '(*'), (CPP, 'szBlockCommentTo2', '*)')], 'ブロックコメント記号 2'),
    ('LineCommentColumn', [(CPP, 'nLineCommentColumn', '0')], '行コメントの桁指定'),
    ('NoKeywordSet', [(CPP, 'nInts', '2,10240,0,4,-1,-1,0,1,1,0,0,0')], '強調キーワードなし'),
    ('KeywordCaseOff', [('KeyWords', 'nCASE[00]', '0')], '強調キーワードの英大文字小文字を区別しない'),
    ('CommentColor', [(CPP, 'C[CMT]', '1,1,ff00ff,ffffe0,1')], 'コメントの色・太字・下線'),
    ('NumberColorOff', [(CPP, 'C[NUM]', '0,0,0000eb,f0fbff,0')], '数値の色分けをしない'),
    ('QuoteColorOff', [(CPP, 'C[WQT]', '0,0,400080,f0fbff,0'), (CPP, 'C[SQT]', '0,0,808040,f0fbff,0')], '文字列の色分けをしない'),
    ('RegexKeyword', [(CPP, 'bUseRegexKeyword', '1'), (CPP, 'RxKey[000]', 'RK1,/TODO/k'), (CPP, 'C[RK1]', '1,1,ff0000,f0fbff,0')], '正規表現キーワード'),
    ('UrlColorOff', [(TEXT, 'C[URL]', '0,0,ff0000,f0fbff,1')], 'URL の色分けをしない'),
    ('ZenSpaceOff', [(TEXT, 'C[ZEN]', '0,0,c0c0c0,f0fbff,0'), (TEXT, 'C[TAB]', '0,0,808080,f0fbff,0')], '全角空白・TAB を表示しない'),
]


def main():
    template = open(os.path.join(HERE, 'probe73.js'), encoding='utf-8').read()
    for old in glob.glob(os.path.join(SAMPLES, 'WindowsCompare73V_*.js')):
        os.remove(old)
    for i, (name, settings, title) in enumerate(VARIANTS):
        lines = ['// 第 73 步：%s（%s）。macos/tools/compare73/make_variants73.py が probe73.js から作った（手で直さない）' % (name, title)]
        for section, key, value in settings:
            lines.append('// SAKURA-INI: %s\t%s\t%s' % (section, key, value))
        text = '\n'.join(lines) + '\n' + template.replace('%VARIANT%', name)
        path = os.path.join(SAMPLES, 'WindowsCompare73V_%02d%s.js' % (i, name))
        with open(path, 'w', encoding='utf-8', newline='\n') as f:
            f.write(text)
    print('%d variants' % len(VARIANTS))


if __name__ == '__main__':
    main()
