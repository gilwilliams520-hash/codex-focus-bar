#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source scripts/app.sh
[[ $# == 0 ]] || fail '用法：bash install.sh'
[[ $EUID != 0 ]] || fail '请使用普通用户运行，不需要 sudo。'

begin_stage "$HOME/Applications"
if [[ -d "$target" ]]; then
  codesign --verify --deep --strict "$target" || fail '现有应用签名异常，已停止。'
fi
/bin/bash build.sh
ditto ".build/$name" "$dest"
publish_stage
echo "已安装：$target"
echo '请从访达打开应用。如系统提示恶意软件，请停止并保留提示。'
