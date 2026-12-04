#!/bin/bash
# 第 64 步：CI のジョブのログから結果（==BEGIN compare64== 〜 ==END compare64== の tar.gz の base64）を取り出す。
# 用法: fetch.sh <run id> <ジョブ名> <出力フォルダー>
set -euo pipefail
run=$1; job=$2; out=$3
id=$(gh api "repos/shinxxx/sakura-mac/actions/runs/${run}/jobs?per_page=100" --jq ".jobs[] | select(.name==\"${job}\") | .id")
mkdir -p "${out}"
gh api "repos/shinxxx/sakura-mac/actions/jobs/${id}/logs" \
  | sed -n '/Z ==BEGIN compare64==\r\?$/,/Z ==END compare64==\r\?$/p' | sed '1d;$d' | sed 's/^\xEF\xBB\xBF//; s/^[0-9T:.-]*Z //' | tr -d '\r' | base64 -d | tar xzf - -C "${out}"
ls "${out}"
