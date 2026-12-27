#!/bin/bash

# 定义变量
DOTFILES_DIR="$HOME/dotfiles"
CONFIG_DIR="$HOME/.config"
source "$DOTFILES_DIR/local/index.zsh"
source "$DOTFILES_DIR/local/version-upgrades.sh" || exit 1

command_exists() {
  command -v "$1" >/dev/null 2>&1
}

link_dir() {
  local src="$DOTFILES_DIR/$1"
  local dest="$CONFIG_DIR/$1"
  [ -d "$dest" ] && [ ! -L "$dest" ] && rm -rf "$dest"
  ln -sfn "$src" "$dest"
}

setup_espanso() {
  local target="$HOME/Library/Application Support/espanso"
  [ -d "$target" ] && [ ! -L "$target" ] && rm -rf "$target"
  ln -sfn "$DOTFILES_DIR/espanso" "$target"

  command_exists espanso || return

  if ! espanso status 2>/dev/null | grep -q running; then
    echo "🚀 启动 espanso 服务..."
    espanso service register || true
    espanso start || echo "⚠ espanso 启动失败，请运行 'espanso log' 查看原因"
  else
    espanso restart >/dev/null 2>&1 || true
    echo "✓ espanso 已重载配置"
  fi
}

link_git_scripts() {
  echo "🔗 正在链接 git 脚本..."
  local git_scripts_dir="$DOTFILES_DIR/git"
  local bin_dir="$HOME/.local/bin"

  mkdir -p "$bin_dir"

  for script in "$git_scripts_dir"/git-*; do
    if [ -f "$script" ]; then
      local script_name=$(basename "$script")
      local subcmd=${script_name#git-}

      if git --list-cmds=main,alias | grep -q "^$subcmd$"; then
        echo "  ⚠️  Git 子命令 '$subcmd' 已存在(内置或别名)，跳过链接 $script_name"
        continue
      fi

      ln -sf "$script" "$bin_dir/$script_name"
      chmod +x "$script"
      echo "  ✓ Linked $script_name"
    fi

  done
}

install_if_missing() {
  local cmd="$1"
  local package="${2:-$1}"

  if command_exists "$cmd"; then
    echo "✓ $cmd 已安装"
  else
    echo "⚠ $cmd 未找到，正在安装 $package..."

    brew install "$package"

    if [ "$package" = "tealdeer" ]; then
      tldr --update
    fi

    if [ "$package" = "git-lfs" ]; then
      git lfs install
    fi
  fi
}

install_yazi_plugins() {
  local yazi_plugins_dir="$CONFIG_DIR/yazi/plugins"
  mkdir -p "$yazi_plugins_dir"

  local plugins=(
    "yazi-rs/plugins:full-border"
    "yazi-rs/plugins:smart-enter"
    "yazi-rs/plugins:chmod"
  )

  for plugin in "${plugins[@]}"; do
    local plugin_name="${plugin##*:}"
    local plugin_dir="$yazi_plugins_dir/${plugin_name}.yazi"

    if [ -d "$plugin_dir" ]; then
      echo "✓ yazi 插件 $plugin_name 已安装"
    else
      echo "📦 安装 yazi 插件 $plugin_name..."
      # 防止目录不存在但package.toml中仍有记录
      ya pkg delete "$plugin" 2>/dev/null || true
      ya pkg add "$plugin"
    fi
  done

  ln -sfn "$DOTFILES_DIR/yazi/plugins/smart-rename.yazi" "$CONFIG_DIR/yazi/plugins/smart-rename.yazi"
}

install_zinit_if_missing() {
  local zinit_home="${XDG_DATA_HOME:-$HOME/.local/share}/zinit/zinit.git"

  if [ -f "$zinit_home/zinit.zsh" ]; then
    echo "✓ zinit 已安装"
  else
    echo "📦 安装 zinit..."
    mkdir -p "$(dirname "$zinit_home")"
    git clone https://github.com/zdharma-continuum/zinit.git "$zinit_home"
    echo "✓ zinit 安装完成"
  fi
}

install_zinit_plugins() {
  echo "📦 安装 zinit 插件..."
  zsh -i -c "@zinit-scheduler burst" 2>/dev/null || true
  echo "✓ zinit 插件安装完成"
}

install_brew_if_missing() {
  if command_exists "brew"; then
    echo "✓ Homebrew 已安装"
  else
    echo "⚠ Homebrew 未找到，正在安装..."
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  fi
}

install_tap_if_missing() {
  local tap_name="$1"

  if brew tap | grep -qx "$tap_name"; then
    echo "✓ tap $tap_name 已存在"
  else
    echo "📦 添加 Homebrew tap: $tap_name"
    brew tap "$tap_name"
  fi
}

install_macism_if_missing() {
  install_tap_if_missing "laishulu/homebrew"
  install_if_missing "macism" "laishulu/homebrew/macism"
}

install_rust_if_missing() {
  if command_exists "rustc"; then
    echo "✓ Rust 已安装"
  else
    echo "⚠ Rust 未找到，正在安装..."
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
  fi

  [ -f "$HOME/.cargo/env" ] && . "$HOME/.cargo/env"
}

install_pip3_if_missing() {
  if command_exists "pip3"; then
    echo "✓ pip3 已安装"
  else
    echo "⚠ pip3 未找到，正在通过 Homebrew 安装 Python..."
    brew install python
  fi
}

install_pipx_package_if_missing() {
  local cmd="$1"
  local package="${2:-$1}"

  if command_exists "$cmd"; then
    echo "✓ $cmd 已安装"
  else
    echo "⚠ $cmd 未找到，正在通过 pipx 安装 $package..."
    pipx install "$package"
  fi
}

install_cargo_package_if_missing() {
  local cmd="$1"
  local package="${2:-$1}"

  if command_exists "$cmd"; then
    echo "✓ $cmd 已安装"
  else
    echo "⚠ $cmd 未找到，正在通过 Cargo 安装 $package..."
    cargo install "$package"
  fi
}

install_nvm_if_missing() {
  export NVM_DIR="$HOME/.nvm"
  [ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"

  if command_exists "nvm"; then
    echo "✓ nvm 已安装"
  else
    echo "⚠ nvm 未找到，正在安装..."
    curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.3/install.sh | bash
    [ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"
  fi

  # 新机器上 nvm 刚装好时没有 node
  if command_exists "nvm" && ! command_exists "node"; then
    echo "📦 安装 Node.js LTS..."
    nvm install --lts && nvm alias default 'lts/*'
  fi
}

# 官方安装脚本直接装最新版到 ~/.atuin/bin（PATH 由 exports.zsh 管理，禁止它改 rc 文件）
install_atuin_if_missing() {
  if [ -x "$HOME/.atuin/bin/atuin" ]; then
    echo "✓ atuin 已安装"
    return
  fi

  if brew list --formula atuin &>/dev/null; then
    echo "📦 卸载 Homebrew 版 atuin，改用官方安装..."
    brew uninstall atuin
  fi

  echo "⚠ atuin 未找到，正在安装..."
  curl --proto '=https' --tlsv1.2 -LsSf https://github.com/atuinsh/atuin/releases/latest/download/atuin-installer.sh |
    ATUIN_NO_MODIFY_PATH=1 sh
}

install_npm_if_missing() {
  local cmd="$1"
  local package="${2:-$1}"

  if command_exists "$cmd"; then
    echo "✓ $cmd 已安装"
  else
    echo "⚠ $cmd 未找到，正在安装 $package..."
    npm i -g "$package"
  fi
}

setup_kitty_icon() {
  local icon="$DOTFILES_DIR/kitty/kitty-alternative.icns"
  local stamp="$HOME/.cache/dotfiles/kitty-icon.sha"
  local sha
  sha="$(shasum "$icon" | cut -d' ' -f1)"

  # 自定义图标仍在（kitty 升级会清掉 Icon\r）且图标文件未变时跳过，避免每次重启 Dock
  if [ -e "/Applications/kitty.app/Icon"$'\r' ] && [ "$(cat "$stamp" 2>/dev/null)" = "$sha" ]; then
    echo "✓ kitty 图标已设置"
    return
  fi

  kitty +runpy 'exec(__import__("textwrap").dedent("""
    from kitty.fast_data_types import cocoa_set_app_icon
    import sys

    cocoa_set_app_icon(*sys.argv[1:])
    print("OK")
  """))' "$DOTFILES_DIR/kitty/kitty-alternative.icns"
  rm -rf /var/folders/*/*/*/com.apple.dock.iconcache 2>/dev/null || true
  killall Dock
  mkdir -p "${stamp%/*}" && echo "$sha" >"$stamp"
  echo "✓ Dock 图标已刷新"
}

install_cask_if_missing() {
  local cask_name="$1"

  if brew list --cask "$cask_name" &>/dev/null; then
    echo "✓ $cask_name 已安装"
  else
    echo "⚠ $cask_name 未找到，正在安装..."
    brew install --cask "$cask_name"
  fi
}

install_musicfox() {
  local prefix bin target unlinked=false
  prefix="$(brew --prefix)" || return 1
  bin="$prefix/bin/musicfox"

  # 旧 Formula 和官方 CLI Cask 使用同一个命令，只解除旧版占用的链接
  for target in "$prefix"/Cellar/go-musicfox/*/bin/musicfox; do
    if [[ -L "$bin" && "$bin" -ef "$target" ]]; then
      brew unlink --formula go-musicfox || return 1
      unlinked=true
      break
    fi
  done

  if install_cask_if_missing "go-musicfox/go-musicfox/go-musicfox" &&
    { [ -x "$bin" ] || brew link --cask go-musicfox; }; then
    for target in "$prefix"/Caskroom/go-musicfox/*/musicfox; do
      [[ -x "$bin" && "$bin" -ef "$target" ]] && return 0
    done
  fi

  echo "✗ $bin 未指向 go-musicfox CLI Cask" >&2
  if [ "$unlinked" = true ]; then
    echo "正在恢复原来的 Formula 链接..." >&2
    brew link --formula go-musicfox
  fi
  return 1
}

link_musicfox_config() {
  # 只链接配置和主题，Cookie、数据库、日志保留在本机
  local dir="$HOME/Library/Application Support/go-musicfox"
  local file src dest backup
  mkdir -p "$dir/themes" || return 1
  for file in config.toml themes/transparent-rounded.toml; do
    src="$DOTFILES_DIR/go-musicfox/$file"
    dest="$dir/$file"
    if [ ! -f "$src" ] || [ -d "$dest" ]; then
      echo "✗ 无法链接 $src 到 $dest，请检查文件路径" >&2
      return 1
    fi
    if [ -L "$dest" ] && [ "$dest" -ef "$src" ]; then
      continue
    fi
    if [ -f "$dest" ] && [ ! -L "$dest" ] && ! cmp -s "$src" "$dest"; then
      backup="$(mktemp "$dest.bak.XXXXXX")" || return 1
      cp "$dest" "$backup" || return 1
      echo "已备份 $backup"
    fi
    ln -sfn "$src" "$dest" || return 1
  done
}

install_app_if_missing() {
  local app_name="$1"
  local cask_name="$2"
  shift 2

  local app_paths=("$@")
  if [ ${#app_paths[@]} -eq 0 ]; then
    app_paths=("/Applications/$app_name.app")
  fi

  local app_path
  for app_path in "${app_paths[@]}"; do
    if [ -d "$app_path" ]; then
      echo "✓ $app_name 已安装"
      return 0
    fi
  done

  echo "⚠ $app_name 未找到，正在安装..."

  if [ "$cask_name" = "keystats" ]; then
    install_tap_if_missing "debugtheworldbot/keystats"
  elif [ "$cask_name" = "y3owk1n/tap/neru" ]; then
    install_tap_if_missing "y3owk1n/tap"
  fi

  brew install --cask "$cask_name"
}

install_font_if_missing() {
  local font_file="$1"
  local font_name="${font_file%.ttf}"

  if [ -f "$HOME/Library/Fonts/$font_file" ]; then
    echo "✓ $font_name 字体已安装"
  else
    echo "⚠ $font_name 字体未找到，正在安装..."
    cp "$DOTFILES_DIR/fonts/$font_file" "$HOME/Library/Fonts/"
  fi
}

clone_apps_repo() {
  local apps_dir="$HOME/apps"

  if [ -d "$apps_dir" ]; then
    echo "✓ apps 仓库已存在"
  else
    echo "📦 克隆 apps 仓库..."
    git clone https://github.com/xiaoliyooo/apps "$apps_dir"
    echo "✓ apps 仓库克隆完成"
  fi
}

install_from_dmg() {
  local dmg_path="$1"
  local filename=$(basename "$dmg_path")
  # 文件名格式: 软件名_版本.dmg
  local app_name="${filename%%_*}"

  if [ -d "/Applications/$app_name.app" ]; then
    echo "✓ $app_name 已安装"
    return 0
  fi

  echo "⚠ 正在从 dmg 安装 $app_name..."

  local mount_output=$(yes | hdiutil attach "$dmg_path" -nobrowse -noautoopen -noverify 2>/dev/null)
  local mount_point=$(echo "$mount_output" | grep "/Volumes" | sed 's/.*\(\/Volumes\/.*\)/\1/' | head -1)

  if [ -z "$mount_point" ]; then
    echo "✗ 无法挂载 $dmg_path"
    return 1
  fi

  if ls "$mount_point"/*.app 1>/dev/null 2>&1; then
    cp -Rf "$mount_point"/*.app /Applications/
    echo "✓ $app_name 安装完成"
  else
    echo "⚠ $mount_point 中未找到 .app 文件"
  fi
}

scan_and_install_dmgs() {
  local dir="$1"

  if [ ! -d "$dir" ]; then
    echo "⚠ 目录不存在: $dir"
    return 1
  fi

  for item in "$dir"/*; do
    if [ -d "$item" ]; then
      scan_and_install_dmgs "$item"
    elif [ -f "$item" ] && [[ "$item" == *.dmg ]]; then
      install_from_dmg "$item"
    fi
  done
}

echo "🚀 开始安装 dotfiles..."

# 禁用系统默认英文 "Last login:" 消息
[[ ! -e "$HOME/.hushlogin" ]] && touch "$HOME/.hushlogin"

ln -sf "$DOTFILES_DIR/bun/.bunfig.toml" "$HOME/.bunfig.toml"

install_brew_if_missing
install_rust_if_missing
install_cargo_package_if_missing "pyroclear"
install_nvm_if_missing
install_atuin_if_missing
upgrade_atuin_if_below || exit 1
install_pip3_if_missing
install_zinit_if_missing
install_zinit_plugins
install_font_if_missing "JetBrainsMonoNL-Bold.ttf"
install_cask_if_missing "font-fira-code"
install_cask_if_missing "font-fira-code-nerd-font"
install_cask_if_missing "hammerspoon"
install_musicfox
install_npm_if_missing "tsc" "typescript"
install_npm_if_missing "bun"
install_if_missing "pipx"
install_if_missing "kitty"
install_if_missing "prettier"
install_if_missing "pnpm"
install_if_missing "git"
install_if_missing "go"
install_if_missing "tmux"
install_if_missing "bat"
install_if_missing "delta"
install_if_missing "eza"
install_if_missing "tree"
install_if_missing "nvim" "neovim"
install_if_missing "nvimpager"
install_if_missing "gdate" "coreutils"
install_if_missing "mergiraf"
install_if_missing "starship"
install_if_missing "lazygit"
install_if_missing "nvr" "neovim-remote"
install_if_missing "less"
install_if_missing "zoxide"
install_if_missing "yazi"
install_if_missing "7zz" "sevenzip"
install_if_missing "fzf"
install_if_missing "fd"
install_if_missing "tokei"
install_if_missing "mprocs"
install_if_missing "git-summary" "git-extras"
install_if_missing "git-absorb"
install_if_missing "difft" "difftastic"
install_if_missing "git-lfs"
install_if_missing "git-imerge"
install_if_missing "opencode" "anomalyco/tap/opencode"
install_macism_if_missing
install_if_missing "ttyd"
install_if_missing "ni"
install_if_missing "killport"
install_if_missing "onefetch"
install_if_missing "tldr" "tealdeer"
install_if_missing "vivid"
install_if_missing "carapace"
install_if_missing "btop"
install_if_missing "dust"
install_if_missing "magick" "imagemagick"
install_if_missing "rg" "ripgrep"
install_if_missing "rust-analyzer"
install_if_missing "has"
install_if_missing "pstree"
install_if_missing "mackup"
install_pipx_package_if_missing "starcli"

#   ━━━━━━━━━━━━━━━━━━━━ neovim formatter/linter start ━━━━━━━━━━━━━━━━━━
install_if_missing "stylua"
install_if_missing "shfmt"
install_if_missing "shellcheck"
install_if_missing "taplo"
install_if_missing "ruff"
install_if_missing "sql-formatter"
#   ━━━━━━━━━━━━━━━━━━━━━ neovim formatter/linter end ━━━━━━━━━━━━━━━━━━━

queue_formula_upgrade_if_below "lazygit" "lazygit" "0.68.0"
queue_formula_upgrade_if_below "yazi" "yazi" "26.9.1"
# macOS 14 及以下没有 difftastic 0.72.0 的 Homebrew 预编译包，升级时可能卡在 z3 编译
if macos_version="$(sw_vers -productVersion 2>/dev/null)" && version_is_at_least "$macos_version" "15.0"; then
  queue_formula_upgrade_if_below "difft" "difftastic" "0.72.0"
else
  echo "⚠ macOS ${macos_version:-版本未知}，跳过 difftastic 自动升级"
fi
queue_formula_upgrade_if_below "carapace" "carapace" "1.8.6"
queue_formula_upgrade_if_below "macism" "laishulu/homebrew/macism" "4.0.0"
queue_formula_upgrade_if_below "nvim" "neovim" "0.13.0"
queue_formula_upgrade_if_below "tmux" "tmux" "3.8"
upgrade_queued_formulas || exit 1

install_app_if_missing "WeChat" "wechat"
install_app_if_missing "微信输入法" "wetype" \
  "/Library/Input Methods/WeType.app" \
  "$HOME/Library/Input Methods/WeType.app"
install_app_if_missing "QQMusic" "qqmusic"
install_app_if_missing "NeteaseMusic" "neteasemusic"
install_app_if_missing "Google Chrome" "google-chrome"
install_app_if_missing "Obsidian" "obsidian"
install_app_if_missing "Karabiner-Elements" "karabiner-elements"
check_karabiner_version "17.0.0"
install_app_if_missing "Docker" "docker"
install_app_if_missing "wpsoffice" "wpsoffice"
install_app_if_missing "Clash Verge" "clash-verge-rev"
install_app_if_missing "SwitchHosts" "switchhosts"
install_app_if_missing "Ice" "jordanbaird-ice"
install_app_if_missing "Tencent Lemon" "tencent-lemon"
# install_app_if_missing "Visual Studio Code" "visual-studio-code"
# install_app_if_missing "Antigravity" "antigravity"
install_app_if_missing "AltTab" "alt-tab"
install_app_if_missing "KeyStats" "keystats"
install_app_if_missing "Doubao" "doubao"
install_app_if_missing "Neru" "y3owk1n/tap/neru"
install_app_if_missing "Espanso" "espanso"

clone_apps_repo
scan_and_install_dmgs "$HOME/apps/app-dmg"

mkdir -p "$CONFIG_DIR/lazygit"
mkdir -p "$CONFIG_DIR/git"
mkdir -p "$CONFIG_DIR/yazi"
mkdir -p "$CONFIG_DIR/opencode"
mkdir -p "$CONFIG_DIR/btop"
mkdir -p "$CONFIG_DIR/atuin"

ln -sf "$DOTFILES_DIR/git/gitconfig" "$HOME/.gitconfig"
ln -sf "$DOTFILES_DIR/vim/.vimrc" "$HOME/.vimrc"
ln -sf "$DOTFILES_DIR/tmux/.tmux.conf" "$HOME/.tmux.conf"
[ -d "$HOME/.hammerspoon" ] && [ ! -L "$HOME/.hammerspoon" ] && rm -rf "$HOME/.hammerspoon"
ln -sfn "$DOTFILES_DIR/hammerspoon" "$HOME/.hammerspoon"
ln -sf "$DOTFILES_DIR/lazygit/lazygit_config.yml" "$CONFIG_DIR/lazygit/config.yml"
ln -sf "$DOTFILES_DIR/git/attributes" "$CONFIG_DIR/git/attributes"
ln -sf "$DOTFILES_DIR/starship/starship.toml" "$CONFIG_DIR/starship.toml"
ln -sf "$DOTFILES_DIR/less/.lesskey" "$HOME/.lesskey"
ln -sf "$DOTFILES_DIR/yazi/keymap.toml" "$CONFIG_DIR/yazi/keymap.toml"
ln -sf "$DOTFILES_DIR/yazi/theme.toml" "$CONFIG_DIR/yazi/theme.toml"
ln -sf "$DOTFILES_DIR/yazi/yazi.toml" "$CONFIG_DIR/yazi/yazi.toml"
ln -sf "$DOTFILES_DIR/yazi/init.lua" "$CONFIG_DIR/yazi/init.lua"
ln -sf "$DOTFILES_DIR/atuin/config.toml" "$CONFIG_DIR/atuin/config.toml"
link_musicfox_config

setup_local

link_dir "kitty"
setup_kitty_icon
link_dir "tealdeer"
link_dir "mprocs"
link_dir "bat"
link_dir "btop"
link_dir "karabiner"
link_dir "pyroclear"
link_dir "neru"

setup_espanso

echo "🔗 配置 nvimpager..."
ln -sfn "$CONFIG_DIR/nvim" "$CONFIG_DIR/nvimpager"
mkdir -p "$HOME/.local/share"
ln -sfn "$HOME/.local/share/nvim" "$HOME/.local/share/nvimpager"

link_git_scripts

echo "🔗 配置文件链接完成..."

install_yazi_plugins

# mackup
ln -sf "$DOTFILES_DIR/.mackup.cfg" "$HOME/.mackup.cfg"
[ -d "$HOME/.mackup" ] && [ ! -L "$HOME/.mackup" ] && rm -rf "$HOME/.mackup"
ln -sfn "$DOTFILES_DIR/mackup/applications" "$HOME/.mackup"

source "$DOTFILES_DIR/macos/defaults.sh"
source "$DOTFILES_DIR/macos/setup-bt-fix.sh"

# 重载 zsh 和 kitty 配置
echo "🔄 重载配置..."
zsh -ic 'source ~/.zshrc && reload -a' 2>/dev/null || true
if pgrep -f kitty.app >/dev/null 2>&1; then
  for sock in /tmp/locator_vim_kitty--*; do
    kitty @ --to "unix:$sock" load-config 2>/dev/null || true
  done
  echo "✓ kitty 配置已重载"
fi
echo "✓ zsh 配置已重载"

echo "✅ 安装完成！"
echo ""
echo "💡 如需同步Map应用配置(Moom、AltTab 等)，请手动执行："
echo "   sh ./app-restore.sh"
echo "   Bob配置文件在apps中~"
