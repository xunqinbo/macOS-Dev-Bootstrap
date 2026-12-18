#!/usr/bin/env bash
#
# ruby.sh — 通过 rbenv 在 macOS 上安装一个或多个 Ruby 版本
#
# 使用 `rbenv` + `ruby-build`（相当于 pyenv 的 Ruby 版）。先安装构建
# 依赖，以便 Ruby 编译时能支持 OpenSSL/readline。每个次版本的最新补丁
# 会自动解析。
#
# 提供的版本区间：3.1 3.2 3.3 3.4（自动解析最新补丁）
#
# 用法：
#   ./ruby.sh            # 交互式：从菜单中选择版本区间
#   ./ruby.sh 3.2 3.3    # 非交互式安装指定区间
#   ./ruby.sh all        # 安装列表中的所有区间
#   ./ruby.sh 3.3 --no-global  # 安装 3.3 但不设为全局默认

set -euo pipefail

# ---------- 彩色输出 ----------
if [ -t 1 ]; then
  C_RESET=$'\033[0m'; C_INFO=$'\033[1;34m'; C_OK=$'\033[1;32m'; C_WARN=$'\033[1;33m'
else
  C_RESET=""; C_INFO=""; C_OK=""; C_WARN=""
fi
info()  { echo "${C_INFO}[信息]${C_RESET} $*"; }
ok()    { echo "${C_OK}[完成]${C_RESET} $*"; }
warn()  { echo "${C_WARN}[警告]${C_RESET} $*"; }

# ---------- 交互式多选（优先 fzf，回退到 read） ----------
# 用法：fzf_or_read "<提示词>" <以"值|标签"为行的文件> [默认值]
# 将所选值（每行一个）输出到 stdout。优先使用 `fzf --multi`
# （方向键 + 空格切换 + 回车确认）；若未安装 fzf，则回退到普通提示
# （输入空格分隔的选项，或输入 'a' 选择全部）。面向用户的提示输出到
# /dev/tty，以保证在函数被进程替换调用时依然安全。
fzf_or_read() {
  local prompt="$1" file="$2" default="${3:-}"
  local out; out="$(mktemp)"
  if command -v fzf >/dev/null 2>&1; then
    fzf --multi --prompt="$prompt " --delimiter='|' --with-nth=2 \
        --bind='ctrl-a:select-all,ctrl-d:deselect-all' \
        < "$file" | cut -d'|' -f1 > "$out"
  else
    echo "  （未找到 fzf — 请输入空格分隔的选项，或输入 'a' 选择全部）" >/dev/tty
    sed 's/|/  /' "$file" >/dev/tty
    read -r -p "$prompt " REPLY </dev/tty
    REPLY="${REPLY:-$default}"
    if [[ "$REPLY" == a || "$REPLY" == all ]]; then
      cut -d'|' -f1 "$file" > "$out"
    else
      for tok in $REPLY; do
        if grep -q "^${tok}|" "$file"; then
          echo "$tok" >> "$out"
        else
          warn "未知的 '$tok' 已忽略" >/dev/tty
        fi
      done
    fi
  fi
  cat "$out"; rm -f "$out"
}

# ---------- 安装辅助函数（已安装则跳过） ----------
brew_install() {
  local pkg="$1"
  if brew list --formula "$pkg" >/dev/null 2>&1; then
    ok "$pkg 已安装，跳过"
  else
    info "正在安装 $pkg ..."
    brew install "$pkg"
    ok "$pkg 已安装"
  fi
}

# ---------- 0. 环境检查 ----------
if [[ "$(uname)" != "Darwin" ]]; then
  echo "本脚本仅支持 macOS。当前系统：$(uname)" >&2
  exit 1
fi

if ! command -v brew >/dev/null 2>&1; then
  echo "需要 Homebrew。请先运行 bootstrap.sh。" >&2
  exit 1
fi

# ---------- 1. rbenv + ruby-build + 构建依赖 ----------
info "正在安装 rbenv、ruby-build 及构建依赖 ..."
brew_install openssl@3
brew_install readline
brew_install libyaml
brew_install gmp
brew_install rbenv
brew_install ruby-build

# 在当前会话中启用 rbenv
export PATH="$HOME/.rbenv/bin:$PATH"
eval "$(rbenv init -)"
# 让构建过程指向 Homebrew 的 OpenSSL/readline
export RUBY_CONFIGURE_OPTS="--with-openssl-dir=$(brew --prefix openssl@3) --with-readline-dir=$(brew --prefix readline)"

# ---------- 2. 为每个次版本区间解析最新补丁 ----------
resolve_ruby() {
  local minor="$1"
  ruby-build --definitions 2>/dev/null \
    | grep -E "^${minor}\.[0-9]+$" \
    | sort -V | tail -n1
}

# ---------- 3. 版本选择 ----------
RUBY_BANDS=(3.1 3.2 3.3 3.4)
SET_GLOBAL=true
SELECTED=()

for arg in "$@"; do
  case "$arg" in
    --no-global) SET_GLOBAL=false ;;
    all) SELECTED=("${RUBY_BANDS[@]}") ;;
    *) SELECTED+=("$arg") ;;
  esac
done

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  menu="$(mktemp)"
  for v in "${RUBY_BANDS[@]}"; do
    echo "$v|Ruby $v  (latest patch)" >> "$menu"
  done
  SELECTED=()
  while IFS= read -r _l; do [ -n "$_l" ] && SELECTED+=("$_l"); done < <(fzf_or_read "选择 Ruby 版本区间> " "$menu" "3.3")
  rm -f "$menu"
fi

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  warn "未选择任何版本区间，无需操作。"
  exit 0
fi

# ---------- 4. 安装所选版本区间 ----------
info "正在安装 Ruby 版本区间：${SELECTED[*]}"
  export RUBY_BUILD_MIRROR_URL="https://mirrors.tuna.tsinghua.edu.cn/ruby"
for band in "${SELECTED[@]}"; do
  ver="$(resolve_ruby "$band")"
  if [[ -z "$ver" ]]; then
    warn "无法为 Ruby $band 解析出版本，已跳过"
    continue
  fi
  RESOLVED+=("$ver")
  if rbenv prefix "$ver" >/dev/null 2>&1; then
    ok "Ruby $ver 已安装，跳过"
  else
    info "正在安装 Ruby $ver ..."
    rbenv install "$ver"
    ok "Ruby $ver 已安装"
  fi
done

if [[ ${#RESOLVED[@]} -eq 0 ]]; then
  warn "未安装任何版本。"
  exit 0
fi

# ---------- 5. 设置全局默认 ----------
if $SET_GLOBAL; then
  DEFAULT_VER="${RESOLVED[0]}"
  rbenv global "$DEFAULT_VER"
  rbenv rehash
  ok "已将全局 Ruby 设为 $DEFAULT_VER ($(ruby --version))"
  # 配置 gem 国内镜像（RubyChina）
  gem sources --add https://gems.ruby-china.com/ --remove https://rubygems.org/ 2>/dev/null || true
  info "已配置 gem 镜像：RubyChina"
fi

# ---------- 4b. 可选的 Ruby 工具 ----------
if [[ -t 0 ]]; then
  emenu="$(mktemp)"
  echo "bundler|Bundler  （gem 依赖管理）"                >> "$emenu"
  echo "rails|Rails  （Web 框架）"                        >> "$emenu"
  echo "rbenv-default-gems|rbenv-default-gems  （rbenv 插件）" >> "$emenu"
  ECO=()
  while IFS= read -r _l; do [ -n "$_l" ] && ECO+=("$_l"); done < <(fzf_or_read "Ruby 工具（回车跳过）> " "$emenu" "")
  rm -f "$emenu"
  # 必须先判空：bash 3.2 在 set -u 下展开空数组会报 unbound variable
  if [[ ${#ECO[@]} -gt 0 ]]; then
    for t in "${ECO[@]}"; do
      case "$t" in
        bundler|rails) gem install "$t" ;;
        *) brew_install "$t" ;;
      esac
      ok "${t} 已就绪"
    done
    ok "Ruby 工具安装完成"
  fi
fi

# ---------- 6. shell 配置 ----------
cat <<'EOF'

rbenv 已安装。要在新 shell 中使用，请将以下内容加入 ~/.zshrc：

  export PATH="$HOME/.rbenv/bin:$PATH"
  eval "$(rbenv init -)"

切换版本：
  rbenv global 3.3       # 系统级默认
  rbenv local 3.2        # 单项目（写入 .ruby-version）
  rbenv versions         # 列出已安装版本

EOF

# ---------- 7. 显示结果 ----------
ok "已安装的 Ruby 版本："
rbenv versions
info "全部完成 🎉"
