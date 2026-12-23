# Shared by build.sh and install.sh. Stage on the same volume as the destination.
name='Codex 专注栏.app'
bundle_id='io.github.gilwilliams520-hash.codex-focus-bar'
fail() { echo "$*" >&2; exit 1; }

check_destination() {
  [[ ! -L "$target" ]] || fail "目标是符号链接，已停止：$target"
  if [[ -e "$target" ]]; then
    [[ -d "$target" && "$(plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist")" == "$bundle_id" ]] ||
      fail "同名文件不是此公开版，未覆盖：$target"
  fi
  if ps -axo comm= | grep -Fx "$target/Contents/MacOS/CodexFocus" >/dev/null; then
    fail '请从菜单栏退出正在使用的专注栏后重试。'
  fi
}

cleanup_stage() {
  if [[ -d "$stage/previous" ]]; then
    if [[ -e "$target" || -L "$target" ]] || ! mv "$stage/previous" "$target"; then
      echo "旧版保留在 $stage/previous" >&2
      return
    fi
  fi
  rm -rf "$stage"
}

begin_stage() {
  mkdir -p "$1"
  target="$1/$name"
  check_destination
  stage=$(mktemp -d "$1/.focus.XXXXXXXX")
  trap cleanup_stage EXIT
  dest="$stage/$name"
}

publish_stage() {
  [[ "$(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist")" == "$bundle_id" ]] ||
    fail '构建产物的应用标识不匹配。'
  codesign --verify --deep --strict --verbose=2 "$dest"
  check_destination
  if [[ -d "$target" ]]; then mv "$target" "$stage/previous"; fi
  mv "$dest" "$target"
  trap - EXIT
  rm -rf "$stage"
}
