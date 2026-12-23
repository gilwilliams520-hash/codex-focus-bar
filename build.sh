#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

source scripts/app.sh
[[ $# == 0 ]] || fail '用法：bash build.sh'
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]] || fail '需要 Apple Silicon Mac，请使用原生终端。'
[[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 26 ]] || fail '需要 macOS 26 或更高版本。'
sdk=$(xcrun --sdk macosx --show-sdk-version) || fail '请安装 Xcode 26 或更高版本。'
[[ "${sdk%%.*}" -ge 26 ]] || fail '请使用 macOS 26 或更高版本的 SDK。'

[[ ! -L .build ]] || fail '为避免写入其他目录，不支持符号链接 .build。'
begin_stage "$PWD/.build"
args=(-c release --arch arm64 --scratch-path "$stage/swift" --disable-automatic-resolution)
xcrun swift build "${args[@]}"
bin=$(xcrun swift build "${args[@]}" --show-bin-path)

mkdir -p "$dest/Contents/MacOS"
plutil -lint Info.plist
cp Info.plist "$dest/Contents/"
for tool in focusbar CodexFocus; do
  file="$dest/Contents/MacOS/$tool"
  /usr/bin/install -m 755 "$bin/$tool" "$file"
  codesign --force --sign - "$file"
done
codesign --force --sign - "$dest"
publish_stage
echo "构建完成：$target"
