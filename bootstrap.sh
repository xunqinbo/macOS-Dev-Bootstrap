#!/usr/bin/env bash
#
# bootstrap.sh — macOS 开发者裸机初始化脚本（国内加速版 / cn 分支）
#
# 适用：干净的 macOS（Apple Silicon / Intel 均可）
# 默认安装：Xcode CLT + Homebrew + Git + 常用语言无关 CLI 工具
# 可选安装：Docker Desktop（运行时询问）
# Shell/Terminal 区块（iTerm2 / Oh My Zsh / Starship）默认注释，按需取消注释
#
# 国内镜像：Homebrew 安装脚本、git 仓库源、二进制 bottle 均切换到清华镜像，
#          大幅加速在国内的下载速度。
#
# 用法：
#   chmod +x bootstrap.sh
#   ./bootstrap.sh
#
# 说明：脚本可重复运行，已安装的包会被 brew 跳过，不会重复操作。

set -euo pipefail

# ---------- 颜色输出 ----------
if [ -t 1 ]; then
  C_RESET=$'\033[0m'; C_INFO=$'\033[1;34m'; C_OK=$'\033[1;32m'; C_WARN=$'\033[1;33m'
else
  C_RESET=""; C_INFO=""; C_OK=""; C_WARN=""
fi
info()  { echo "${C_INFO}[信息]${C_RESET} $*"; }
ok()    { echo "${C_OK}[完成]${C_RESET} $*"; }
warn()  { echo "${C_WARN}[警告]${C_RESET} $*"; }

# ---------- 0. 环境检查 ----------
if [[ "$(uname)" != "Darwin" ]]; then
  echo "本脚本仅支持 macOS，当前系统：$(uname)" >&2
  exit 1
fi
info "运行环境：$(sw_vers -productName) $(sw_vers -productVersion) ($(uname -m))"

# ---------- 1. Xcode Command Line Tools ----------
info "检查 Xcode Command Line Tools ..."
if xcode-select -p >/dev/null 2>&1; then
  ok "Xcode CLT 已安装"
else
  info "安装 Xcode Command Line Tools（会弹出许可协议，请同意）..."
  xcode-select --install
  # --install 是异步的，等待安装完成
  until xcode-select -p >/dev/null 2>&1; do
    sleep 5
  done
  ok "Xcode CLT 安装完成"
fi

# ---------- 2. Homebrew（使用清华镜像） ----------
info "检查 Homebrew ..."
if command -v brew >/dev/null 2>&1; then
  ok "Homebrew 已安装：$(brew --version | head -n1)"
else
  info "使用清华镜像安装 Homebrew ..."
  # 让安装脚本与后续克隆都走国内镜像
  export HOMEBREW_BREW_GIT_REMOTE="https://mirrors.tuna.tsinghua.edu.cn/git/homebrew/brew.git"
  export HOMEBREW_CORE_GIT_REMOTE="https://mirrors.tuna.tsinghua.edu.cn/git/homebrew/homebrew-core.git"
  # 清华镜像不提供单文件 install.sh，只提供 install.git 仓库（官方文档写法）。
  # 注意别写成 `/bin/bash -c "$(curl ...)"`：curl 失败时命令替换结果为空，
  # 而 bash -c "" 依然退出 0，set -e 抓不到，会静默跳过安装并谎报成功。
  brew_install_tmp="$(mktemp -d)"
  if ! git clone --depth=1 \
       https://mirrors.tuna.tsinghua.edu.cn/git/homebrew/install.git \
       "$brew_install_tmp/brew-install"; then
    rm -rf "$brew_install_tmp"
    echo "拉取 Homebrew 安装程序失败，请检查网络后重试。" >&2
    exit 1
  fi
  /bin/bash "$brew_install_tmp/brew-install/install.sh"
  rm -rf "$brew_install_tmp"
  # 把 brew 加入当前 shell 的 PATH（Apple Silicon 默认路径）
  if [[ "$(uname -m)" == "arm64" ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  else
    eval "$(/usr/local/bin/brew shellenv)"
  fi
  # 安装后必须复核：上面任一步静默失败时，不能继续往下跑
  if ! command -v brew >/dev/null 2>&1; then
    echo "Homebrew 安装未成功完成，请检查上面的输出。" >&2
    exit 1
  fi
  ok "Homebrew 安装完成"
fi

# 配置国内镜像源，加速二进制 bottle 与后续 brew 操作
export HOMEBREW_BOTTLE_DOMAIN="https://mirrors.tuna.tsinghua.edu.cn/homebrew-bottles"
# 若仓库 remote 仍是官方源，则切换为国内镜像（已存在时跳过报错）
git -C "$(brew --repo)" remote set-url origin https://mirrors.tuna.tsinghua.edu.cn/git/homebrew/brew.git 2>/dev/null || true
git -C "$(brew --repo homebrew/core)" remote set-url origin https://mirrors.tuna.tsinghua.edu.cn/git/homebrew/homebrew-core.git 2>/dev/null || true

# 确保 brew 在当前会话可用
if ! command -v brew >/dev/null 2>&1; then
  if [[ -x /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [[ -x /usr/local/bin/brew ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
  fi
fi

info "更新 Homebrew ..."
brew update

# ---------- 3. Git ----------
# Xcode CLT 已带 git，这里用 brew 装一份更新的，并优先于系统 git
info "安装/更新 Git ..."
brew install git
ok "Git: $(git --version)"

# ---------- 4. 语言无关的常用 CLI 工具 ----------
info "安装常用 CLI 工具 ..."
# wget      下载工具
# tree      目录树视图
# jq        JSON 处理
# htop      进程监控
# ripgrep   代码搜索 (rg)
# fd        文件查找
# bat       带语法高亮的 cat
# fzf       模糊查找
# tmux      终端复用
# coreutils GNU 基础命令 (ls/grep 等)
CLI_TOOLS=(wget tree jq htop ripgrep fd bat fzf tmux coreutils)
for t in "${CLI_TOOLS[@]}"; do
  brew install "$t"
done
ok "CLI 工具安装完成：${CLI_TOOLS[*]}"

# ---------- 5. Docker（可选，默认不装） ----------
# Docker Desktop 体积大，cask 从官方 CDN 下载（国内镜像无法加速），且商业使用有许可限制。
# 交互运行时询问；非交互（CI）默认跳过。
WANT_DOCKER=0
if [[ -t 0 ]]; then
  read -r -p "是否安装 Docker Desktop？[y/N] " ANS </dev/tty || ANS=""
  [[ "$ANS" =~ ^[Yy] ]] && WANT_DOCKER=1
fi

if [[ "$WANT_DOCKER" == "1" ]]; then
  info "安装 Docker Desktop ..."
  if [ -d "/Applications/Docker.app" ]; then
    ok "Docker Desktop 已存在，跳过"
  else
    brew install --cask docker
    ok "Docker Desktop 已安装（首次使用请在启动台中打开并完成初始化）"
  fi
else
  info "已跳过 Docker Desktop（可选；重新运行本脚本可再次选择）"
fi

# =====================================================================
# 可选区块（默认注释，按需取消注释）
# =====================================================================

# ---------- Shell / Terminal 体验 ----------
# info "安装 Shell/Terminal 工具 ..."
# brew install --cask iterm2        # 终端模拟器
# sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattached  # Oh My Zsh
# brew install starship             # 跨 shell 提示符（在 ~/.zshrc 末尾加: eval "$(starship init zsh)"）

# ---------- 编程语言运行时（按需取消注释） ----------
# Node.js（nvm 版本管理，cn 版已配置 npmmirror 镜像）
# curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.39.7/install.sh | bash
# Python（pyenv，cn 版已配置清华/npmmirror 镜像）
# brew install pyenv && pyenv install 3.12
# Go
# brew install go
# Rust
# curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh

# ---------- 编辑器（按需取消注释） ----------
# VS Code
# brew install --cask visual-studio-code
# Neovim
# brew install neovim

# ---------- 云原生 / 云厂商 CLI（按需取消注释） ----------
# brew install kubectl helm terraform
# brew install awscli

# =====================================================================
info "全部完成 🎉  建议新开一个终端窗口使 PATH 生效。"
info "提示：已在 ~/.zshrc 中可考虑追加以下行以长期启用 Homebrew 国内镜像："
info "  export HOMEBREW_BOTTLE_DOMAIN=\"https://mirrors.tuna.tsinghua.edu.cn/homebrew-bottles\""
