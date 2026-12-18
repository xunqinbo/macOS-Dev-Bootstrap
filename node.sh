#!/usr/bin/env bash
#
# node.sh — 在 macOS 上通过 nvm 安装 Node.js，并安装包管理器
#
# 使用 `nvm`（Node 版本管理器）安装并存放在一起的多个 Node 版本，
# 并在它们之间切换。包管理器 yarn/pnpm 会通过 npm 全局安装到
# 默认 Node 中。
#
# 提供的版本线：18 20 22（均为 LTS 线；自动解析最新补丁版本）
#
# 用法：
#   ./node.sh            # 交互式：从菜单中选择版本线
#   ./node.sh 20 22      # 非交互式安装指定版本线
#   ./node.sh all        # 安装列表中的全部版本线
#   ./node.sh 20 --no-default  # 安装 20 但不设为默认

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

# ---------- 交互式多选（fzf，附带 read 回退） ----------
# 用法：fzf_or_read "<提示>" <"value|label" 行组成的文件> [默认值]
# 将选中的值（每行一个）打印到 stdout。若 `fzf --multi` 可用则使用它
# （方向键 + 空格切换 + 回车确认）；若缺少 fzf 则回退到普通提示
# （输入以空格分隔的选项，或输入 'a' 表示全部）。面向用户的消息输出到
# /dev/tty，以保证该函数可安全用于进程替换。
fzf_or_read() {
  local prompt="$1" file="$2" default="${3:-}"
  local out; out="$(mktemp)"
  if command -v fzf >/dev/null 2>&1; then
    fzf --multi --prompt="$prompt " --delimiter='|' --with-nth=2 \
        --bind='ctrl-a:select-all,ctrl-d:deselect-all' \
        < "$file" | cut -d'|' -f1 > "$out"
  else
    echo "  （未找到 fzf — 请输入以空格分隔的选项，或输入 'a' 表示全部）" >/dev/tty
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
          warn "未知选项 '$tok' 已忽略" >/dev/tty
        fi
      done
    fi
  fi
  cat "$out"; rm -f "$out"
}

# ---------- 0. 环境检查 ----------
if [[ "$(uname)" != "Darwin" ]]; then
  echo "本脚本仅支持 macOS。当前系统：$(uname)" >&2
  exit 1
fi
if ! command -v git >/dev/null 2>&1; then
  echo "nvm 需要 git。请先运行 bootstrap.sh。" >&2
  exit 1
fi

# ---------- 1. 安装 nvm（若缺失） ----------
export NVM_DIR="$HOME/.nvm"
if [ -s "$NVM_DIR/nvm.sh" ]; then
  ok "nvm 已安装"
else
  info "正在安装 nvm ..."
  curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.39.7/install.sh | bash
  ok "nvm 已安装"
fi
# 将 nvm 加载到当前会话
# shellcheck disable=SC1091
. "$NVM_DIR/nvm.sh"

# ---------- 2. 版本选择 ----------
# Node 14 没有原生的 arm64 构建，因此仅在 Intel Mac 上提供
# （在该平台可原生运行）；Apple Silicon 保留现代 LTS 线。
if [[ "$(uname -m)" == "x86_64" ]]; then
  NODE_LINES=(14 18 20 22)
else
  NODE_LINES=(18 20 22)
fi
SET_DEFAULT=true
SELECTED=()

for arg in "$@"; do
  case "$arg" in
    --no-default) SET_DEFAULT=false ;;
    all) SELECTED=("${NODE_LINES[@]}") ;;
    *) SELECTED+=("$arg") ;;
  esac
done

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  menu="$(mktemp)"
  for v in "${NODE_LINES[@]}"; do
    if [[ "$v" == "14" ]]; then note="已停止维护"; else note="LTS 版本线"; fi
    echo "$v|Node $v  （${note}）" >> "$menu"
  done
  SELECTED=()
  while IFS= read -r _l; do [ -n "$_l" ] && SELECTED+=("$_l"); done < <(fzf_or_read "选择 Node 版本线> " "$menu" "20")
  rm -f "$menu"
fi

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  warn "未选择任何版本线，无需操作。"
  exit 0
fi

# ---------- 3. 安装所选版本线 ----------
info "正在安装 Node 版本线：${SELECTED[*]}"
  export NVM_NODEJS_ORG_MIRROR="https://npmmirror.com/mirrors/node"
for line in "${SELECTED[@]}"; do
  info "正在安装 Node ${line}（最新补丁版本）..."
  nvm install "$line"
  ok "Node $line 已安装"
done

# ---------- 4. 设置默认版本 ----------
if $SET_DEFAULT; then
  DEFAULT_LINE="${SELECTED[0]}"
  nvm alias default "$DEFAULT_LINE" >/dev/null
  nvm use default >/dev/null
  ok "默认 Node 已设为 $DEFAULT_LINE ($(node --version))"
  npm config set registry https://registry.npmmirror.com
fi

# ---------- 5. 可选的包管理器 ----------
npm_g_install() {
  local pkg="$1"
  if npm ls -g --depth=0 "$pkg" >/dev/null 2>&1; then
    ok "$pkg 已安装，跳过"
  else
    info "正在全局安装 $pkg ..."
    npm install -g "$pkg"
    ok "$pkg 已安装"
  fi
}

if [[ -t 0 ]]; then
  emenu="$(mktemp)"
  echo "yarn|yarn  （包管理器）"  >> "$emenu"
  echo "pnpm|pnpm  （包管理器）"  >> "$emenu"
  ECO=()
  while IFS= read -r _l; do [ -n "$_l" ] && ECO+=("$_l"); done < <(fzf_or_read "Node 包管理器（回车跳过）> " "$emenu" "")
  rm -f "$emenu"
  # 必须先判空：bash 3.2 在 set -u 下展开空数组会报 unbound variable
  if [[ ${#ECO[@]} -gt 0 ]]; then
    for t in "${ECO[@]}"; do npm_g_install "$t"; done
    ok "Node 包管理器安装完成"
  fi
fi

# ---------- 6. shell rc 提示 ----------
cat <<'EOF'

已安装 nvm。安装程序已将 nvm 配置块添加到 ~/.zshrc。
如果新终端找不到 `nvm`，请添加：

  export NVM_DIR="$HOME/.nvm"
  [ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"

切换版本：
  nvm use 20          # 当前 shell
  nvm alias default 20 # 系统级默认
  nvm ls              # 列出已安装版本

EOF

# ---------- 7. 展示结果 ----------
ok "当前 Node：$(node --version) | npm：$(npm --version)"
info "全部完成 🎉"
