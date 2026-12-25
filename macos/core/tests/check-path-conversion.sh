#!/bin/bash
# 核心库里有没有「会抛出异常的 文字 → 路径 转换」（第 8 次全面重测 A3）。
#   check-path-conversion.sh libsakura_core.a libsakura_core_api.a
# std::filesystem::path(WCHAR 的文字) 遇到落单的代理对（乱码的行）会抛出异常，App 就闪退。
# 请用 sakura::wstring_to_path、sakura::path_to_wstring（sakura_core/util/wchar16.h）。
set -uo pipefail
bad=0
for lib in "$@"; do
  [ -f "${lib}" ] || { echo "没有这个文件：${lib}"; exit 1; }
  found="$(nm -A -C "${lib}" 2> /dev/null | grep -E '_PathCVT<char16_t|path::path<.*char16_t' | sed -E 's/^([^ ]*): .*/\1/' | sort -u)"
  if [ -n "${found}" ]; then echo "用了会抛出异常的转换："; echo "${found}"; bad=1; fi
done
[ "${bad}" = 0 ] && echo "OK：没有会抛出异常的路径转换"
exit "${bad}"
