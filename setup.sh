#!/usr/bin/env bash
#
# setup.sh — macOS 开发机初始化的总入口菜单（国内加速版 / cn 分支）
#
# 以 fzf 多选菜单的形式列出所有单项工具脚本。`bootstrap.sh` 是必选项，
# 始终会执行（即使没有勾选也会自动补上）。其余脚本均为可选，可多选。
# 若系统中没有 fzf，会回退为普通的手动输入提示。
#
# 用法：
#   ./setup.sh            # 交互式菜单
#   ./setup.sh java python go   # 运行 bootstrap + 指定的脚本（跳过菜单）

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

# ---------- 定位本脚本所在目录 ----------
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$DIR"

# ---------- 欢迎信息 ----------
info "欢迎使用 macOS 开发环境初始化脚本"
info "当前为 cn 分支：已针对中国大陆网络环境配置国内镜像源（Homebrew 清华源、npm npmmirror 等）"

# ---------- 脚本清单 ----------
MANDATORY="bootstrap.sh"
ALL_SCRIPTS=(bootstrap.sh java.sh python.sh dotnet.sh go.sh rust.sh ruby.sh node.sh cpp.sh agents.sh)

menu="$(mktemp)"
printf "bootstrap.sh|%s  (必选)\n" "基础环境"                                  >> "$menu"
printf "java.sh|%s\n"   "Java 8/11/17/21/25（jenv + Temurin）"               >> "$menu"
printf "python.sh|%s\n" "Python 3.9-3.13（pyenv）"                           >> "$menu"
printf "dotnet.sh|%s\n" ".NET 6/7/8/9/10（dotnet-install.sh）"               >> "$menu"
printf "go.sh|%s\n"     "Go 1.21-1.24"                                       >> "$menu"
printf "rust.sh|%s\n"   "Rust 稳定版/beta/nightly（rustup）"                  >> "$menu"
printf "ruby.sh|%s\n"   "Ruby 3.1-3.4（rbenv）"                              >> "$menu"
printf "node.sh|%s\n"   "Node 18/20/22（nvm）+ yarn/pnpm"                    >> "$menu"
printf "cpp.sh|%s\n"    "C/C++ 工具链（llvm/cmake/ninja/ccache/conan/..）"    >> "$menu"
printf "agents.sh|%s\n" "AI agent（claude/codex/opencode/..），来自 agents.cfg" >> "$menu"

SELECTED=()

# ---------- 命令行参数：跳过菜单 ----------
if [[ $# -gt 0 ]]; then
  for arg in "$@"; do
    if [[ " ${ALL_SCRIPTS[*]} " == *" $arg "* ]]; then
      SELECTED+=("$arg")
    else
      warn "已忽略未知脚本 '$arg'"
    fi
  done
else
  # ---------- 交互式（fzf）菜单 ----------
  if command -v fzf >/dev/null 2>&1; then
    SELECTED=()
    while IFS= read -r _l; do [ -n "$_l" ] && SELECTED+=("$_l"); done < <(fzf --multi \
        --prompt="请选择要执行的脚本> " \
        --delimiter='|' --with-nth=2 \
        --bind='ctrl-a:select-all' \
        < "$menu" | cut -d'|' -f1)
  else
    echo "  （未找到 fzf — 请输入以空格分隔的脚本名，或输入 'a' 表示全选）" >/dev/tty
    sed 's/|/  /' "$menu" >/dev/tty
    read -r -p "请选择要执行的脚本> " REPLY </dev/tty
    if [[ "$REPLY" == a || "$REPLY" == all ]]; then
      SELECTED=("${ALL_SCRIPTS[@]}")
    else
      for tok in $REPLY; do
        if grep -q "^${tok}|" "$menu"; then
          SELECTED+=("$tok")
        else
          warn "已忽略未知项 '$tok'" >/dev/tty
        fi
      done
    fi
  fi
fi
rm -f "$menu"

# ---------- 强制加入必选脚本 ----------
# 未选任何项是正常路径（fzf 里按 Esc 即可），但 bash 3.2 在 set -u 下展开空数组
# 会报 unbound variable，所以这里必须把空数组单独分支处理，不能直接展开。
if [[ ${#SELECTED[@]} -eq 0 ]]; then
  SELECTED=("$MANDATORY")
  info "${MANDATORY} 为必选项 — 已自动加入"
elif [[ " ${SELECTED[*]} " != *" $MANDATORY "* ]]; then
  SELECTED=("$MANDATORY" "${SELECTED[@]}")
  info "${MANDATORY} 为必选项 — 已自动加入"
fi

# ---------- 按顺序执行所选脚本 ----------
ok "即将执行：${SELECTED[*]}"
echo
for s in "${SELECTED[@]}"; do
  if [[ -f "$s" ]]; then
    info "===== 正在执行 $s ====="
    bash "$s"
    echo
  else
    warn "未找到 ${s}，跳过"
  fi
done

ok "全部安装完成 🎉"
