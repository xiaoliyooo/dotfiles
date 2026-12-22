#!/bin/bash

version_is_at_least() {
  awk -v current="$1" -v minimum="$2" '
    function clean(version) {
      sub(/^v/, "", version)
      sub(/[^0-9.].*$/, "", version)
      return version
    }
    BEGIN {
      split(clean(current), current_parts, ".")
      split(clean(minimum), minimum_parts, ".")
      for (i = 1; i <= 4; i++) {
        current_part = (current_parts[i] == "" ? 0 : current_parts[i]) + 0
        minimum_part = (minimum_parts[i] == "" ? 0 : minimum_parts[i]) + 0
        if (current_part > minimum_part) exit 0
        if (current_part < minimum_part) exit 1
      }
      exit 0
    }'
}

FORMULA_UPDATES=()

queue_formula_upgrade_if_below() {
  local cmd="$1"
  local package="$2"
  local minimum="$3"
  local installed
  local versions=()

  command_exists "$cmd" || return 0
  read -r -a versions <<<"$(brew list --versions "$package" 2>/dev/null)"

  if [ ${#versions[@]} -lt 2 ]; then
    echo "⚠ $package 已安装但无法读取 Homebrew 版本，跳过版本检查"
    return 0
  fi

  for installed in "${versions[@]:1}"; do
    version_is_at_least "$installed" "$minimum" && return 0
  done
  echo "⬆ $cmd 低于 ${minimum}，加入升级队列"
  FORMULA_UPDATES+=("$package")
}

upgrade_queued_formulas() {
  if [ ${#FORMULA_UPDATES[@]} -eq 0 ]; then
    return 0
  fi

  echo "📦 正在升级版本过低的 Homebrew 工具: ${FORMULA_UPDATES[*]}"
  brew upgrade "${FORMULA_UPDATES[@]}"
}

# Karabiner 也可能由官方安装包安装，直接检查 App 版本，驱动升级留给用户手动完成。
check_karabiner_version() {
  local minimum="$1"
  local plist="/Applications/Karabiner-Elements.app/Contents/Info.plist"
  local installed

  if ! installed="$(plutil -extract CFBundleShortVersionString raw "$plist" 2>/dev/null)" ||
    [[ ! "$installed" =~ ^[0-9]+([.][0-9]+)*$ ]]; then
    echo "⚠ 无法读取 Karabiner-Elements 版本，请确认已安装 $minimum 或更高版本"
  elif version_is_at_least "$installed" "$minimum"; then
    echo "✓ Karabiner-Elements $installed 已达到最低版本 $minimum"
  else
    echo "⚠ Karabiner-Elements $installed 低于 ${minimum}，请手动升级并确认后台服务和辅助功能权限"
  fi
}

upgrade_atuin_if_below() {
  local atuin_bin="$HOME/.atuin/bin/atuin"
  local minimum="18.29.0"
  local installed

  [ -x "$atuin_bin" ] || return 0
  installed="$("$atuin_bin" --version 2>/dev/null | awk 'NR == 1 {print $2}')"

  if [ -z "$installed" ]; then
    echo "⚠ atuin 已安装但无法读取版本，跳过版本检查"
    return 0
  fi

  if version_is_at_least "$installed" "$minimum"; then
    echo "✓ atuin $installed 已达到最低版本 $minimum"
  else
    echo "⬆ atuin $installed 低于 ${minimum}，正在更新..."
    "$atuin_bin" update
  fi
}
