#!/bin/bash

setup_bt_fix() {
  [ "$(uname -s)" = "Darwin" ] || return 0

  local macos_major
  macos_major="$(sw_vers -productVersion 2>/dev/null | cut -d. -f1)"
  if ! [[ "$macos_major" =~ ^[0-9]+$ ]] || [ "$macos_major" -lt 26 ]; then
    echo "✓ macOS ${macos_major:-unknown} (< 26)，跳过蓝牙键盘修复工具配置"
    return 0
  fi

  local dotfiles_dir="${DOTFILES_DIR:-$HOME/dotfiles}"
  local src_script="$dotfiles_dir/macos/fix-bluetooth-keyboard.applescript"
  local icon_src="$dotfiles_dir/macos/fix-bluetooth-keyboard.icns"
  local app_name="FixBluetooth.app"
  local app_path="$HOME/Applications/$app_name"
  local bundle_id="local.dotfiles.fix-bluetooth-keyboard"
  local sudoers_file="/etc/sudoers.d/bt-fix"
  local sudoers_rule="$USER ALL=(root) NOPASSWD: /usr/bin/killall -9 BTLEServer, /usr/bin/pkill -x bluetoothd"
  local stamp="$HOME/.cache/dotfiles/bt-fix-app.sha"
  local dock_changed=0

  [ -f "$src_script" ] || { echo "⚠ 未找到脚本: $src_script"; return 1; }

  # 蓝牙重启免密
  if [ -f "$sudoers_file" ]; then
    echo "✓ 蓝牙修复免密规则已配置 ($sudoers_file)"
  elif [ ! -t 0 ]; then
    echo "⚠ 非交互终端，跳过写入 $sudoers_file"
  else
    echo "🔐 配置蓝牙修复免密规则 ($sudoers_file)..."
    local tmp_rule
    tmp_rule="$(mktemp /tmp/bt-fix-sudoers.XXXXXX)"
    printf '%s\n' "$sudoers_rule" >"$tmp_rule"
    if /usr/sbin/visudo -cf "$tmp_rule" >/dev/null 2>&1 && sudo install -o root -g wheel -m 0440 "$tmp_rule" "$sudoers_file"; then
      echo "✓ 蓝牙修复免密规则已写入 ($sudoers_file)"
    else
      echo "⚠ 写入 $sudoers_file 失败，点击应用时将回退为弹窗输入密码"
    fi
    rm -f "$tmp_rule"
  fi

  # 编译 FixBluetooth.app
  local hash_inputs=("$src_script")
  [ -f "$icon_src" ] && hash_inputs+=("$icon_src")
  local sha
  sha="$(shasum -a 256 "${hash_inputs[@]}" | shasum -a 256 | cut -d' ' -f1)"

  if [ -d "$app_path" ] && [ "$(cat "$stamp" 2>/dev/null)" = "$sha" ]; then
    echo "✓ $app_name 已是最新版本"
  else
    echo "🔧 正在编译 $app_name..."
    local tmp_dir tmp_app
    tmp_dir="$(mktemp -d /tmp/bt-fix-app.XXXXXX)"
    tmp_app="$tmp_dir/$app_name"
    osacompile -o "$tmp_app" "$src_script" >/dev/null 2>&1

    if [ -f "$icon_src" ]; then
      cp "$icon_src" "$tmp_app/Contents/Resources/applet.icns"
      rm -f "$tmp_app/Contents/Resources/Assets.car"
      plutil -remove CFBundleIconName "$tmp_app/Contents/Info.plist" 2>/dev/null || true
    fi
    plutil -replace CFBundleName -string "FixBluetooth" "$tmp_app/Contents/Info.plist"
    plutil -replace CFBundleIdentifier -string "$bundle_id" "$tmp_app/Contents/Info.plist"
    codesign --force --deep --sign - "$tmp_app" >/dev/null 2>&1

    mkdir -p "$HOME/Applications" "${stamp%/*}"
    rm -rf "$app_path" && mv "$tmp_app" "$app_path" && touch "$app_path"
    rm -rf "$tmp_dir"
    printf '%s\n' "$sha" >"$stamp"
    dock_changed=1
    echo "✓ $app_name 编译完成 ($app_path)"
  fi

  # 固定到 Dock
  if defaults read com.apple.dock persistent-apps 2>/dev/null | grep -qE "fix-bluetooth-keyboard|FixBluetooth\\.app"; then
    echo "✓ $app_name 已固定在 Dock"
  else
    defaults write com.apple.dock persistent-apps -array-add \
      "<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>$app_path</string><key>_CFURLStringType</key><integer>0</integer></dict></dict></dict>"
    dock_changed=1
    echo "✓ 已将 $app_name 固定到 Dock"
  fi

  if [ "$dock_changed" -eq 1 ]; then
    rm -rf /var/folders/*/*/*/com.apple.dock.iconcache 2>/dev/null || true
    killall Dock 2>/dev/null || true
  fi
}

setup_bt_fix
