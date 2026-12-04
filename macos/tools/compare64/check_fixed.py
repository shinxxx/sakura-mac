#!/usr/bin/env python3
"""第 65 步〜（第 66 步でマクロ A を追加）：第 64 步の対照（compare64-windows・compare64-mac のマクロの結果）で、直した差異がなくなったかを確かめる。
使い方: check_fixed.py <compare64-windows のフォルダー> <compare64-mac のフォルダー>
直した項目（差異表の番号）ごとに、Windows 版と Mac 版の値が同じであることを確かめる。違えば終了コード 1。
直していない差異（第 66 步以降）は失敗にしないが、参考に数だけ書く。"""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from compare_macro import load  # noqa: E402

# 差異表の番号 → マクロ B（WindowsCompare64B）で同じでなければならない名前
FIXED_B = {
    14: ['undo1', 'undo2', 'undo3', 'redo1', 'IsPossibleUndo'],
    15: ['ChgmodEOL(5)', 'ChgmodEOL(6)', 'ChgmodEOL(7)', 'ChgmodEOL(0)', 'ChgmodEOL(9)'],
    16: ['InsBoxText', 'InsBoxText.beyond'],
    17: ['UnindentTab', 'UnindentTab2'],
}


def macro_file(root, name):
    return os.path.join(root, 'macros', name, name + '.txt')


def split(d):
    """dialog= の行と、それ以外"""
    dialogs = [v for k, v in d.items() if k == 'dialog' or k.startswith('dialog#')]
    values = {k: v for k, v in d.items() if not (k == 'dialog' or k.startswith('dialog#'))}
    return values, dialogs


def normalize(text):
    """対話の文字を比べられる形に：前のパス（Windows の D:\\… と Mac の /…）を除き、改行（<LF>）を除く
    （Mac 版は NSAlert の見出しと本文に分けるので改行の位置が違う。差異表 52「故意不同」）"""
    if 'このファイルを文字コード' in text:
        text = text[text.index('このファイルを文字コード'):]
    return re.sub(r'<LF>', '', text).strip()


def main():
    win, mac = sys.argv[1], sys.argv[2]
    ng = []
    # 第 66 步：マクロ A（カーソル移動・スクロール・選択・ルーラーの桁。差異表の 2〜13）は全部の値が同じ
    wa, ma = split(load(macro_file(win, 'WindowsCompare64A')))[0], split(load(macro_file(mac, 'WindowsCompare64A')))[0]
    for name in list(wa) + [k for k in ma if k not in wa]:
        if wa.get(name) != ma.get(name):
            ng.append('66: A %s windows=%r mac=%r' % (name, wa.get(name), ma.get(name)))
    print('macro A: %d values, %d different' % (len(wa), sum(1 for k in set(wa) | set(ma) if wa.get(k) != ma.get(k))))
    wb, mb = load(macro_file(win, 'WindowsCompare64B')), load(macro_file(mac, 'WindowsCompare64B'))
    for no, names in FIXED_B.items():
        for name in names:
            a, b = wb.get(name), mb.get(name)
            if a is None or a != b:
                ng.append('%d: B %s windows=%r mac=%r' % (no, name, a, b))

    wf, mf = load(macro_file(win, 'WindowsCompare64F')), load(macro_file(mac, 'WindowsCompare64F'))
    (wv, wd), (mv, md) = split(wf), split(mf)
    # 18・19：宏 FileOpen を同じ窓口で読み、前回と違う文字コードを問い合わせる → 読んだ文字・保存したバイトが全部同じ
    for name in list(wv) + [k for k in mv if k not in wv]:
        if wv.get(name) != mv.get(name):
            ng.append('18/19: F %s windows=%r mac=%r' % (name, (wv.get(name) or '')[:160], (mv.get(name) or '')[:160]))
    ask = '前回と同じ文字コードを使いますか'
    if sum(ask in d for d in wd) != sum(ask in d for d in md):
        ng.append('19: 前回の文字コードの問い合わせの数 windows=%d mac=%d' % (sum(ask in d for d in wd), sum(ask in d for d in md)))
    # 20：保存の後に「セーブ時の変換により失われました」を出さない
    lost = [d for d in md if 'セーブ時の変換' in d]
    if lost:
        ng.append('20: 保存の後のメッセージ %d 回' % len(lost))
    # 21：上書き保存で「書類は移動されました」を出さない（英語・日本語・中国語の macOS）
    moved = [d for d in md if re.search(r'has been moved|移動されました|已被移动', d)]
    if moved:
        ng.append('21: %s' % moved[0][:160])

    # 参考：対話の並び（正規化して）
    nw, nm = [normalize(d) for d in wd if d], [normalize(d) for d in md if d]
    print('dialogs windows=%d mac=%d same-sequence=%s' % (len(nw), len(nm), nw == nm))
    if nw != nm:
        for i in range(max(len(nw), len(nm))):
            a = nw[i] if i < len(nw) else '(なし)'
            b = nm[i] if i < len(nm) else '(なし)'
            if a != b:
                print('  dialog %d\n    windows: %s\n    mac:     %s' % (i + 1, a[:150], b[:150]))
    for line in ng:
        print('NG ' + line)
    print('fixed items: %s' % ('NG' if ng else 'OK'))
    return 1 if ng else 0


if __name__ == '__main__':
    sys.exit(main())
