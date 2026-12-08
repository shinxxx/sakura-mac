#!/usr/bin/env python3
"""第 73 步：マクロの頭の「// SAKURA-INI: 節<TAB>キー<TAB>値」を既定の sakura.ini（compare69/windows-default.ini）に入れて書く。
Windows 版の CI（compare73-windows）がマクロごとに sakura.exe の隣の sakura.ini を作るのに使う。
使い方: apply_ini73.py <windows-default.ini> <マクロ.js> <出力 sakura.ini>"""
import sys


def overrides(macro):
    result = []
    for line in open(macro, encoding='utf-8-sig'):
        if line.startswith('// SAKURA-INI: '):
            section, key, value = line[len('// SAKURA-INI: '):].rstrip('\r\n').split('\t', 2)
            result.append((section, key, value))
    return result


def apply(lines, items):
    for section, key, value in items:
        header = '[%s]' % section
        start = lines.index(header)
        end = start + 1
        while end < len(lines) and not lines[end].startswith('['):
            end += 1
        for i in range(start + 1, end):
            if lines[i].split('=', 1)[0] == key:
                lines[i] = '%s=%s' % (key, value)
                break
        else:
            insert = end
            while insert > start + 1 and lines[insert - 1] == '':
                insert -= 1
            lines.insert(insert, '%s=%s' % (key, value))
    return lines


def main():
    # 第 94 步：Windows の CI の標準出力は cp1252。表せない文字（全角の「＃」など）は \uXXXX で出す
    sys.stdout.reconfigure(errors='backslashreplace')
    text = open(sys.argv[1], encoding='utf-8-sig').read().replace('\r\n', '\n')
    lines = text.split('\n')
    items = overrides(sys.argv[2])
    apply(lines, items)
    with open(sys.argv[3], 'w', encoding='utf-8-sig', newline='\r\n') as f:
        f.write('\n'.join(lines))
    for section, key, value in items:
        print('[%s] %s=%s' % (section, key, value))


if __name__ == '__main__':
    main()
