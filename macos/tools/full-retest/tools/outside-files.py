#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""做沙盒测试（testU59・testU60）用的文件：outside-files.py <文件夹>

放在所有 App 的容器外面（和用户平时的文件一样），沙盒版的 App 只有在用户选过以后才能读。
界面测试的运行程序自己也在沙盒里，写不了容器外面，所以由 run-full-retest.sh 先做好，
用环境变量 SAKURA_OUTSIDE_DIR 告诉测试。"""
import os
import struct
import sys
import zlib


def png(width, height, rgb):
    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data) & 0xffffffff)
    row = b'\0' + bytes(rgb) * width
    return (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 2, 0, 0, 0))
            + chunk(b'sRGB', b'\0') + chunk(b'pHYs', struct.pack('>IIB', 2835, 2835, 1))	# 72 dpi
            + chunk(b'IDAT', zlib.compress(row * height)) + chunk(b'IEND', b''))


def main(folder):
    target = os.path.join(folder, 'u59/src/target.c')
    files = {
        'u59/src/target.c': b'int a;\nint b;\nint c;\n',
        'u59log/log.txt': ('%s(3): error C2065\n%s:2: error: x\n' % (target, target)).encode('utf-8'),
        'u59inc/inc.h': b'#define X 1\n',
        'u59inc/main.c': b'#include "inc.h"\nint main(void) { return X; }\n',
        'u60/bg.png': png(300, 200, (0, 255, 0)),
        'u60/words.txt': b'zebraalpha\nzebrabeta\n',
        'u60/words.kwd': b'zebraalpha\nzebrabeta\n',
        'u60/macro/u60.js': b"Editor.InsText('MACRO-OK');",
    }
    for name, data in files.items():
        path = os.path.join(folder, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, 'wb') as f:
            f.write(data)


if __name__ == '__main__':
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(os.path.abspath(sys.argv[1]))
