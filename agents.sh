#!/usr/bin/env bash
#
# agents.sh — 在 macOS 上安装各家 AI 编码 agent 的命令行工具（国内加速版 / cn 分支）
#
# 支持的 agent 清单与安装方式全部从本仓库的 agents.cfg 读取，
# 该文件是本仓库的唯一来源。
#
# 已知的 agent 会走自动安装流程；其余的会标记为 "manual"（需手动安装）。
#
# 国内镜像：npm 安装分支会先把 registry 切换到 npmmirror；
#          brew 安装分支复用 bootstrap.sh 已配置好的清华 Homebrew 镜像。
#
# 兼容 macOS 自带的 /bin/bash 3.2（不使用关联数组 / mapfile）。
#
# 用法：
#   ./agents.sh                 # 交互式：从菜单中挑选 agent
#   ./agents.sh claude codex    # 非交互式：安装指定的 agent
#   ./agents.sh all             # 安装列表中的全部 agent

set -uo pipefail

# ---------- 颜色输出 ----------
if [ -t 1 ]; then
  C_RESET=$'\033[0m'; C_INFO=$'\033[1;34m'; C_OK=$'\033[1;32m'; C_WARN=$'\033[1;33m'
else
  C_RESET=""; C_INFO=""; C_OK=""; C_WARN=""
fi
info()  { echo "${C_INFO}[信息]${C_RESET} $*"; }
ok()    { echo "${C_OK}[完成]${C_RESET} $*"; }
warn()  { echo "${C_WARN}[警告]${C_RESET} $*"; }

# ---------- 交互式多选（优先 fzf，否则回退到 read） ----------
# 用法：fzf_or_read "<提示语>" <每行为 "value|label" 的文件> [默认值]
# 把选中的值逐行输出到 stdout。可用时使用 `fzf --multi`
# （方向键移动 + 空格切换选中 + 回车确认）；没有 fzf 时回退为
# 普通提示（输入以空格分隔的条目，或输入 'a' 表示全选）。
# 面向用户的提示信息都输出到 /dev/tty，这样该函数放在进程替换里也是安全的。
fzf_or_read() {
  local prompt="$1" file="$2" default="${3:-}"
  local out; out="$(mktemp)"
  if command -v fzf >/dev/null 2>&1; then
    fzf --multi --prompt="$prompt " --delimiter='|' --with-nth=2 \
        --bind='ctrl-a:select-all,ctrl-d:deselect-all' \
        < "$file" | cut -d'|' -f1 > "$out"
  else
    echo "  （未找到 fzf — 请输入以空格分隔的选项，或输入 'a' 表示全选）" >/dev/tty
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
          warn "已忽略未知项 '$tok'" >/dev/tty
        fi
      done
    fi
  fi
  cat "$out"; rm -f "$out"
}

# ---------- 0. 环境检查 ----------
if [[ "$(uname)" != "Darwin" ]]; then
  echo "本脚本仅支持 macOS，当前系统：$(uname)" >&2
  exit 1
fi

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ---------- 1. 定位仓库内的清单 ----------
AGENTS_CFG="$DIR/agents.cfg"
if [[ ! -f "$AGENTS_CFG" ]]; then
  echo "缺少 agent 清单：$AGENTS_CFG" >&2
  exit 1
fi

# ---------- 2. 读取仓库内 agents.cfg ----------
# 并行数组（bash 3.2 没有关联数组）：整行配置 + 名称
AGENT_LINES=()
AGENT_ORDER=()

while IFS= read -r line; do
  [[ "$line" =~ ^[[:space:]]*# ]] && continue
  line="$(echo "$line" | xargs)"
  [[ -z "$line" ]] && continue
  AGENT_LINES+=("$line")
  AGENT_ORDER+=("${line%%|*}")
done < "$AGENTS_CFG"

# 清单为空时直接报错，避免 bash 3.2 + set -u 下展开空数组
if [[ ${#AGENT_ORDER[@]} -eq 0 ]]; then
  echo "agent 清单为空：$AGENTS_CFG" >&2
  exit 1
fi
info "已从 ${AGENTS_CFG} 扫描到 agent 列表（共 ${#AGENT_ORDER[@]} 个）"

# 按名称取回整行配置：name|method|target|command
agent_line() {
  local n="$1" line
  for line in "${AGENT_LINES[@]}"; do
    [ "${line%%|*}" = "$n" ] && { echo "$line"; return 0; }
  done
  return 1
}

agent_known() {
  agent_line "$1" >/dev/null
}

# ---------- 3. 菜单说明 ----------
# 安装方式直接读 agents.cfg 的 method/target 字段
agent_hint() {
  local line rest type target
  line="$(agent_line "$1")" || { printf "需手动安装"; return; }
  # 拆分 name|method|target|command，不要用 case 匹配 `|`（会被当成 OR）
  rest="${line#*|}"; type="${rest%%|*}"
  rest="${rest#*|}"; target="${rest%%|*}"
  case "$type" in
    npm)   printf "命令行工具（npm -g %s）" "$target" ;;
    brew)  printf "命令行工具（brew install %s）" "$target" ;;
    shell) printf "命令行工具（官方脚本安装）" ;;
    *)     printf "需手动安装" ;;
  esac
}

# ---------- npm 国内镜像 ----------
# 仅在确实要执行 npm 安装时调用。幂等：已经是 npmmirror 就跳过。
ensure_npm_mirror() {
  local current
  current="$(npm config get registry 2>/dev/null)"
  case "$current" in
    *npmmirror.com*)
      info "npm 源已是 npmmirror 镜像，跳过设置" ;;
    *)
      info "切换 npm 源到国内镜像 https://registry.npmmirror.com ..."
      npm config set registry https://registry.npmmirror.com ;;
  esac
}

install_agent() {
  local name="$1" line rest type target cmd
  line="$(agent_line "$name")" || return 1
  # 拆分 name|method|target|command，不要用 case 匹配 `|`（会被当成 OR）
  rest="${line#*|}"; type="${rest%%|*}"
  rest="${rest#*|}"; target="${rest%%|*}"
  cmd="${rest#*|}"
  case "$type" in
    npm)
      if ! command -v npm >/dev/null 2>&1; then warn "${name}：未找到 npm，跳过"; return 1; fi
      if npm ls -g --depth=0 "$target" >/dev/null 2>&1; then ok "$name 已安装，跳过"
      else ensure_npm_mirror; info "正在安装 ${name}（${target}）..."; npm install -g "$target" && ok "$name 安装完成"; fi ;;
    brew)
      # brew 走 bootstrap.sh 已配置好的清华 Homebrew 镜像，这里无需额外设置
      if ! command -v brew >/dev/null 2>&1; then warn "${name}：未找到 brew，跳过"; return 1; fi
      if brew list --formula "$target" >/dev/null 2>&1; then ok "$name 已安装，跳过"
      else info "正在安装 ${name}（${target}）..."; brew install "$target" && ok "$name 安装完成"; fi ;;
    shell)
      # 官方脚本安装：先下载到临时文件，避免 curl 失败时静默跳过
      if command -v "$cmd" >/dev/null 2>&1 || [[ -x "$HOME/.local/bin/$cmd" ]]; then
        ok "$name 已安装，跳过"
      else
        local script_tmp; script_tmp="$(mktemp)"
        if curl -fsSL "$target" -o "$script_tmp" && /bin/bash "$script_tmp"; then
          ok "$name 安装完成"
        else
          warn "$name 安装失败，可手动运行：curl -fsSL $target | bash"
        fi
        rm -f "$script_tmp"
      fi ;;
    *)
      warn "${name}：未配置自动安装方式 — 请手动安装" ;;
  esac
}

# ---------- 4. 选择 ----------
SELECTED=()
for arg in "$@"; do
  case "$arg" in
    all) SELECTED=("${AGENT_ORDER[@]}") ;;
    *) SELECTED+=("$arg") ;;
  esac
done

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  menu="$(mktemp)"
  for name in "${AGENT_ORDER[@]}"; do
    printf "%s|%-10s — %s\n" "$name" "$name" "$(agent_hint "$name")" >> "$menu"
  done
  SELECTED=()
  while IFS= read -r _l; do [ -n "$_l" ] && SELECTED+=("$_l"); done < <(fzf_or_read "请选择 agent> " "$menu" "")
  rm -f "$menu"
fi

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  warn "未选择任何 agent，无需执行。"
  exit 0
fi

# ---------- 5. 安装 ----------
info "开始安装 agent：${SELECTED[*]}"
for name in "${SELECTED[@]}"; do
  if ! agent_known "$name"; then warn "已忽略未知 agent '$name'"; continue; fi
  install_agent "$name"
done

ok "agents.sh 执行完毕 🎉"
