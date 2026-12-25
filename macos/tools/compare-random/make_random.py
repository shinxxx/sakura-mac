#!/usr/bin/env python3
"""でたらめな順番の対照マクロ（WindowsCompareR_<番号>.js）を template.js から作る。
使い方: make_random.py <出力フォルダー> <始めの種> <数> [1 本の回数=200] [1 回の命令の数=14] [雛形=template.js]
種ごとに共通設定・タイプ別設定も少し変える（頭の「// SAKURA-INI: 節<TAB>キー<TAB>値」。compare73/apply_ini73.py が sakura.ini に入れる）。"""
import os, random, sys
out, first, n = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
count, steps = (int(sys.argv[4]) if len(sys.argv) > 4 else 200), (int(sys.argv[5]) if len(sys.argv) > 5 else 14)
template = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), sys.argv[6] if len(sys.argv) > 6 else 'template.js'), encoding='utf-8').read()
SETTINGS = [
    ('Common', 'bIsFreeCursorMode', '1'), ('Common', 'bOverWriteFixMode', '1'), ('Common', 'bOverWriteBoxDelete', '1'), ('Common', 'bNotOverWriteCRLF', '0'),
    ('Common', 'bStopsBothEndsWhenSearchWord', '1'), ('Common', 'bStopsBothEndsWhenSearchParagraph', '1'), ('Common', 'bEnableNoSelectCopy', '0'),
    ('Common', 'bEnableLineModePaste', '0'), ('Common', 'bCopyAndDisablSelection', '1'), ('Common', 'bConvertEOLPaste', '1'), ('Common', 'bAutoColmnPaste', '0'),
    ('Common', 'bAddCRLFWhenCopy', '1'), ('Common', 'bSearchAll', '1'),
    ('Types(1)', 'bKinsokuHead', '1'), ('Types(1)', 'bKinsokuTail', '1'), ('Types(1)', 'bKinsokuRet', '1'), ('Types(1)', 'bKinsokuKuto', '1'),
    ('Types(1)', 'nIndentLayout', '1'), ('Types(1)', 'nIndentLayout', '2'), ('Types(1)', 'bInsSpace', '1'), ('Types(1)', 'bRTrimPrevLine', '1'),
    ('Types(1)', 'bAutoIndent', '0'), ('Types(1)', 'bAutoIndent_ZENSPACE', '0'), ('Types(2)', 'bInsSpace', '1'), ('Types(2)', 'nSmartIndent', '0'),
]
os.makedirs(out, exist_ok=True)
for seed in range(first, first + n):
    r = random.Random(seed)
    chosen = {} if seed % 4 == 1 else {(s, k): v for s, k, v in r.sample(SETTINGS, r.randint(1, 6))}
    head = ''.join('// SAKURA-INI: %s\t%s\t%s\n' % (s, k, v) for (s, k), v in sorted(chosen.items()))
    text = head + template.replace('%SEED%', str(seed)).replace('%COUNT%', str(count)).replace('%STEPS%', str(steps))
    with open(os.path.join(out, 'WindowsCompareR_%03d.js' % seed), 'w', encoding='utf-8', newline='\n') as f:
        f.write(text)
print('%d 本 → %s' % (n, out))
