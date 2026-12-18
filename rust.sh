#!/usr/bin/env bash
#
# rust.sh — 在 macOS 上通过 rustup 安装 Rust（国内加速版 / cn 分支）
#
# rustup 是 Rust 官方的工具链管理器（相当于 Rust 版的 jenv/pyenv）。
# 它支持多个工具链并存，可用 `rustup default` / `rustup override` 切换。
#
# 可选工具链：stable beta nightly（也可以用参数指定固定版本，
# 例如 ./rust.sh 1.85.0）
#
# 国内镜像：rustup 分发源与 crates.io 索引均切换到 rsproxy.cn。
#
# 用法：
#   ./rust.sh                 # 交互式：从菜单中选择工具链
#   ./rust.sh stable nightly  # 非交互式：安装指定工具链
#   ./rust.sh all             # 安装 stable + beta + nightly
#   ./rust.sh stable --no-default  # 安装但不设为默认工具链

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

# ---------- 交互式多选（优先 fzf，缺失时回退到 read） ----------
# 用法：fzf_or_read "<提示语>" <每行为 "值|标签" 的文件> [默认值]
# 把选中的值逐行输出到 stdout。若系统有 fzf 则使用 `fzf --multi`
#（方向键移动 + 空格切换选中 + 回车确认）；没有 fzf 时回退为普通提示
#（输入以空格分隔的选项，或输入 'a' 表示全选）。
# 面向用户的提示信息统一输出到 /dev/tty，这样该函数在进程替换中使用也安全。
fzf_or_read() {
  local prompt="$1" file="$2" default="${3:-}"
  local out; out="$(mktemp)"
  if command -v fzf >/dev/null 2>&1; then
    fzf --multi --prompt="$prompt " --delimiter='|' --with-nth=2 \
        --bind='ctrl-a:select-all,ctrl-d:deselect-all' \
        < "$file" | cut -d'|' -f1 > "$out"
  else
    echo "  （未找到 fzf —— 请输入以空格分隔的选项，或输入 'a' 全选）" >/dev/tty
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
          warn "已忽略无法识别的选项 '$tok'" >/dev/tty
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

# ---------- 1. 安装 rustup（若尚未安装） ----------
export PATH="$HOME/.cargo/bin:$PATH"
if command -v rustup >/dev/null 2>&1; then
  ok "rustup 已安装：$(rustup --version)"
else
  info "正在安装 rustup（使用 rsproxy.cn 国内镜像）..."
  # 让 rustup 本体与后续工具链下载都走国内镜像
  export RUSTUP_DIST_SERVER="https://rsproxy.cn"
  export RUSTUP_UPDATE_ROOT="https://rsproxy.cn/rustup"
  curl --proto '=https' --tlsv1.2 -sSf https://rsproxy.cn/rustup-init.sh \
    | sh -s -- -y --no-modify-path
  ok "rustup 安装完成"
fi
export PATH="$HOME/.cargo/bin:$PATH"

# 已安装 rustup 的情况下也需要设置，确保后续 toolchain 下载同样走镜像
export RUSTUP_DIST_SERVER="https://rsproxy.cn"
export RUSTUP_UPDATE_ROOT="https://rsproxy.cn/rustup"

# ---------- 1b. 配置 crates.io 国内镜像 ----------
# 幂等处理：文件已包含 rsproxy 配置时直接跳过，不重复追加
CARGO_CONFIG="$HOME/.cargo/config.toml"
if [ -f "$CARGO_CONFIG" ] && grep -q "rsproxy" "$CARGO_CONFIG"; then
  ok "crates.io 镜像已配置，跳过"
else
  mkdir -p "$HOME/.cargo"
  cat >> "$CARGO_CONFIG" <<'EOF'

[source.crates-io]
replace-with = 'rsproxy-sparse'
[source.rsproxy-sparse]
registry = "sparse+https://rsproxy.cn/index/"
[registries.rsproxy]
index = "sparse+https://rsproxy.cn/index/"
[net]
git-fetch-with-cli = true
EOF
  ok "已写入 crates.io 国内镜像配置：$CARGO_CONFIG"
fi

# ---------- 2. 选择工具链 ----------
RUST_CHANNELS=(stable beta nightly)
SET_DEFAULT=true
SELECTED=()

for arg in "$@"; do
  case "$arg" in
    --no-default) SET_DEFAULT=false ;;
    all) SELECTED=("${RUST_CHANNELS[@]}") ;;
    *) SELECTED+=("$arg") ;;
  esac
done

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  menu="$(mktemp)"
  for v in "${RUST_CHANNELS[@]}"; do
    echo "$v|Rust $v" >> "$menu"
  done
  echo "  （提示：可用参数指定固定版本，例如 ./rust.sh 1.85.0）" >/dev/tty
  SELECTED=()
  while IFS= read -r _l; do [ -n "$_l" ] && SELECTED+=("$_l"); done < <(fzf_or_read "请选择 Rust 工具链> " "$menu" "stable")
  rm -f "$menu"
fi

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  warn "未选择任何工具链，无需执行任何操作。"
  exit 0
fi

# ---------- 3. 安装所选工具链 ----------
info "开始安装 Rust 工具链：${SELECTED[*]}"
for tc in "${SELECTED[@]}"; do
  if rustup toolchain list 2>/dev/null | grep -q "$tc"; then
    ok "Rust $tc 已安装，跳过"
  else
    info "正在安装 Rust $tc ..."
    rustup toolchain install "$tc"
    ok "Rust $tc 安装完成"
  fi
done

# ---------- 3b. 可选的 Rust 周边工具 ----------
if [[ -t 0 ]]; then
  emenu="$(mktemp)"
  echo "rustfmt|rustfmt  （代码格式化，rustup 组件）"       >> "$emenu"
  echo "clippy|clippy  （代码检查，rustup 组件）"           >> "$emenu"
  echo "cargo-watch|cargo-watch  （文件变更自动重新构建）"  >> "$emenu"
  echo "cargo-nextest|cargo-nextest  （测试运行器）"        >> "$emenu"
  echo "cargo-edit|cargo-edit  （cargo add/rm 子命令）"     >> "$emenu"
  ECO=()
  while IFS= read -r _l; do [ -n "$_l" ] && ECO+=("$_l"); done < <(fzf_or_read "Rust 周边工具（直接回车跳过）> " "$emenu" "")
  rm -f "$emenu"
  # 必须先判空：bash 3.2 在 set -u 下展开空数组会报 unbound variable
  if [[ ${#ECO[@]} -gt 0 ]]; then
    for t in "${ECO[@]}"; do
      case "$t" in
        rustfmt|clippy) rustup component add "$t" ;;
        *) if brew list --formula "$t" >/dev/null 2>&1; then
             ok "${t} 已安装，跳过"
           else
             brew install "$t"
           fi ;;
      esac
      ok "${t} 已就绪"
    done
    ok "Rust 周边工具安装完毕"
  fi
fi

# ---------- 4. 设置默认工具链 ----------
if $SET_DEFAULT; then
  DEFAULT_TC="${SELECTED[0]}"
  rustup default "$DEFAULT_TC"
  ok "默认工具链已设为 $DEFAULT_TC ($(rustc --version))"
fi

# ---------- 5. shell 配置文件设置 ----------
cat <<'EOF'

Rust 已安装在 ~/.cargo 目录下。若想在新开的终端中使用，请在 ~/.zshrc 中添加：

  export PATH="$HOME/.cargo/bin:$PATH"

切换工具链：
  rustup default stable        # 设置全局默认版本
  rustup override set nightly  # 按目录覆盖（会写入 rust-toolchain 文件）
  rustup toolchain list        # 列出已安装的工具链

国内镜像（本脚本已自动配置）：
  crates.io 索引  → ~/.cargo/config.toml 中的 rsproxy-sparse
  rustup 分发源   → 如需长期生效，可在 ~/.zshrc 中添加：
    export RUSTUP_DIST_SERVER="https://rsproxy.cn"
    export RUSTUP_UPDATE_ROOT="https://rsproxy.cn/rustup"

EOF

# ---------- 6. 显示结果 ----------
ok "已安装的 Rust 工具链："
rustup toolchain list
info "全部完成 🎉"
