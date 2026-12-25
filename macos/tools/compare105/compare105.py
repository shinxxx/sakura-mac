#!/usr/bin/env python3
"""第 105 步：Grep・Grep置換の結果（cases.txt の条件ごと）を Windows 原版と Mac 版で比べる。
Windows 版は macos/tools/grep/windows-grep.ps1（sakura.exe -GREPMODE … -GOPT=…XU の標準出力）、
Mac 版は核心库测试 GrepWindowsComparison（SAKURA_GREP_DATA・SAKURA_GREP_OUT）が書いた <名前>.txt。
使い方: compare105.py <windows の結果フォルダー> <mac の結果フォルダー> <出力フォルダー>
出力:
  summary.txt     ：条件ごとに same / DIFF / Windows なし / Mac なし と数
  diff-<名前>.txt ：違う条件の unified diff（windows → mac）
違いがあると終了コード 1。
mac-expected/<名前>.txt がある条件は、わざと原版と変えたもの。Windows の結果の代わりにこのファイルと比べる：
  r_alt・r_word・r_case・rp_regex_group・rp_regex_whole：原版の正規表現は、読めないバイトのある行（l1.txt の
  「caf\xE9 abc \xC9」）を検索できない（Onigmo が片方だけのサロゲートを 1 バイトと数える）。
  Mac 版は第 8 次全面测试の A7（正規表現で落ちる）を直したので、その行の「abc」も見つかる
"""
import difflib, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))


def cases():
    with open(os.path.join(HERE, 'cases.txt'), encoding='utf-8') as f:
        return [line.rstrip('\r\n').split('\t') for line in f if line.strip() and not line.startswith('#')]


def read(path, slash=False):
    if not os.path.exists(path):
        return None
    with open(path, 'rb') as f:
        text = f.read().decode('utf-8', 'replace')
    # windows-grep.ps1 は結果の \ をすべて / にする（フォルダーの区切りをそろえるため。条件の「\t」なども「/t」になる）。
    # Mac 版も同じにそろえる
    if slash:
        text = text.replace('\\', '/')
    return (text.replace('\r\n', '<CRLF>\n').replace('\r', '<CR>\n'))


def main(win, mac, out):
    os.makedirs(out, exist_ok=True)
    lines, ng = [], 0
    for c in cases():
        name = c[0]
        w, m = read(os.path.join(win, name + '.txt')), read(os.path.join(mac, name + '.txt'), slash=True)
        fixed = read(os.path.join(HERE, 'mac-expected', name + '.txt'), slash=True)
        expected = w if fixed is None else fixed
        if expected is None or m is None:
            state = 'Windows なし' if expected is None else 'Mac なし'
            ng += 1
        elif m == expected:
            state = 'same' if fixed is None else 'same as mac-expected'
        else:
            state = 'DIFF'
            ng += 1
            d = difflib.unified_diff(expected.splitlines(True), m.splitlines(True),
                                     ('windows/' if fixed is None else 'mac-expected/') + name, 'mac/' + name, n=2)
            with open(os.path.join(out, 'diff-%s.txt' % name), 'w', encoding='utf-8') as f:
                f.write(''.join(d))
        lines.append('%-22s %s\t%s' % (name, state, '  '.join(c[1:])))
    lines.append('total %d, different %d' % (len(lines), ng))
    with open(os.path.join(out, 'summary.txt'), 'w', encoding='utf-8') as f:
        f.write('\n'.join(lines) + '\n')
    print('\n'.join(lines))
    # 違いがあれば落とす（保存した Windows 原版の結果と同じことを毎回の CI で確かめる）
    return 1 if ng else 0


if __name__ == '__main__':
    sys.exit(main(*sys.argv[1:4]))
