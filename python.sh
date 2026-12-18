#!/usr/bin/env bash
#
# python.sh — 通过 pyenv 在 macOS 上安装一个或多个 Python 版本
#
# 使用 `pyenv` 进行隔离、可切换的 Python 安装（相当于 Java 生态中
# jenv 的 Python 版）。先安装构建依赖，以便 pyenv 能从源码编译 CPython。
#
# 支持的版本（近期稳定版）：3.9 3.10 3.11 3.12 3.13
#
# 用法：
#   ./python.sh             # 交互式：从菜单中选择版本
#   ./python.sh 3.11 3.12   # 非交互式安装指定版本
#   ./python.sh all         # 安装列表中的所有版本
#   ./python.sh 3.12 --no-global  # 安装 3.12 但不设为全局默认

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

# ---------- 1. pyenv + 构建依赖 ----------
# 这些库让 pyenv 能在编译 CPython 时支持 SSL、readline、sqlite 等。
info "正在安装 pyenv 及构建依赖 ..."
brew_install openssl
brew_install readline
brew_install sqlite3
brew_install xz
brew_install zlib
brew_install tcl-tk
brew_install pyenv

# 在当前会话中启用 pyenv
export PATH="$HOME/.pyenv/bin:$PATH"
eval "$(pyenv init -)"

# ---------- 2. 版本选择 ----------
PY_VERSIONS=(3.9 3.10 3.11 3.12 3.13)
SET_GLOBAL=true
SELECTED=()

for arg in "$@"; do
  case "$arg" in
    --no-global) SET_GLOBAL=false ;;
    all) SELECTED=("${PY_VERSIONS[@]}") ;;
    *) SELECTED+=("$arg") ;;
  esac
done

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  menu="$(mktemp)"
  for v in "${PY_VERSIONS[@]}"; do
    echo "$v|Python $v" >> "$menu"
  done
  SELECTED=()
  while IFS= read -r _l; do [ -n "$_l" ] && SELECTED+=("$_l"); done < <(fzf_or_read "选择 Python 版本> " "$menu" "3.12")
  rm -f "$menu"
fi

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  warn "未选择任何版本，无需操作。"
  exit 0
fi

# ---------- 3. 安装所选版本 ----------
info "正在安装 Python 版本：${SELECTED[*]}"
  export PYTHON_BUILD_MIRROR_URL="https://mirrors.tuna.tsinghua.edu.cn/python"
for v in "${SELECTED[@]}"; do
  if pyenv prefix "$v" >/dev/null 2>&1; then
    ok "Python $v 已安装，跳过"
  else
    info "正在安装 Python $v ..."
    pyenv install "$v"
    ok "Python $v 已安装"
  fi
done

# ---------- 4. 设置全局默认 ----------
if $SET_GLOBAL; then
  DEFAULT_VER="${SELECTED[0]}"
  pyenv global "$DEFAULT_VER"
  ok "已将全局 Python 设为 $DEFAULT_VER ($(python --version 2>&1))"
  # 配置 pip 国内镜像（清华源）
  PIP_MIRROR="https://pypi.tuna.tsinghua.edu.cn/simple"
  "$(pyenv prefix "$DEFAULT_VER")/bin/python" -m pip config set global.index-url "$PIP_MIRROR" 2>/dev/null \
    || pip config set global.index-url "$PIP_MIRROR" 2>/dev/null \
    || true
  info "已配置 pip 镜像：$PIP_MIRROR"
fi

# ---------- 3b. 可选的 Python 工具 ----------
if [[ -t 0 ]]; then
  emenu="$(mktemp)"
  echo "pipx|pipx  （隔离安装 Python 命令行工具）"      >> "$emenu"
  echo "poetry|Poetry  （依赖与虚拟环境管理）"          >> "$emenu"
  echo "pipenv|pipenv  （依赖与虚拟环境管理）"          >> "$emenu"
  echo "pyenv-virtualenv|pyenv-virtualenv  （pyenv 插件）" >> "$emenu"
  ECO=()
  while IFS= read -r _l; do [ -n "$_l" ] && ECO+=("$_l"); done < <(fzf_or_read "Python 工具（回车跳过）> " "$emenu" "")
  rm -f "$emenu"
  # 必须先判空：bash 3.2 在 set -u 下展开空数组会报 unbound variable
  if [[ ${#ECO[@]} -gt 0 ]]; then
    for t in "${ECO[@]}"; do brew_install "$t"; done
    if [[ " ${ECO[*]} " == *" pyenv-virtualenv "* ]]; then
      info "请将 'eval \"\$(pyenv virtualenv-init -)\"' 加入 ~/.zshrc 以启用 pyenv-virtualenv"
    fi
    ok "Python 工具安装完成"
  fi
fi

# ---------- 5. shell 配置 ----------
cat <<'EOF'

pyenv 已安装。要在新 shell 中使用，请将以下内容加入 ~/.zshrc：

  export PYENV_ROOT="$HOME/.pyenv"
  [[ -d $PYENV_ROOT/bin ]] && export PATH="$PYENV_ROOT/bin:$PATH"
  eval "$(pyenv init -)"

切换版本：
  pyenv global 3.12     # 系统级默认
  pyenv local 3.11      # 单项目（写入 .python-version）
  pyenv versions        # 列出已安装版本

EOF

# ---------- 6. 显示结果 ----------
ok "已安装的 Python 版本："
pyenv versions
info "全部完成 🎉"
