#!/usr/bin/env bash
#
# go.sh — 在 macOS 上安装一个或多个 Go 工具链（国内加速版 / cn 分支）
#
# 自包含方案：把 Go 官方 tarball 下载到 ~/.go/versions/goX.Y.Z，
# 并维护 ~/.go/current 符号链接指向当前启用的工具链（无需外部版本管理器）。
# 之后想切换版本，重新运行本脚本或直接改这个符号链接即可。
#
# 可选版本线：1.21 1.22 1.23 1.24（自动解析为该版本线的最新补丁版）
#
# 国内镜像：版本列表走 golang.google.cn，tarball 走阿里云镜像；
#          安装完成后自动配置 GOPROXY=goproxy.cn。
#
# 用法：
#   ./go.sh            # 交互式：从菜单中选择版本线
#   ./go.sh 1.22 1.23  # 非交互式：安装指定版本线
#   ./go.sh all        # 安装列表中的全部版本线
#   ./go.sh 1.23 --no-global  # 安装 1.23 但不设为当前启用版本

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

case "$(uname -m)" in
  arm64)  GOARCH=arm64 ;;
  x86_64) GOARCH=amd64 ;;
  *) echo "不支持的处理器架构：$(uname -m)" >&2; exit 1 ;;
esac

GO_ROOT="$HOME/.go"
VERSIONS_DIR="$GO_ROOT/versions"
mkdir -p "$VERSIONS_DIR"

# ---------- 1. 解析每条版本线的最新补丁版 ----------
info "正在获取 Go 版本发布列表 ..."
# 必须带 include=all：不加的话接口只返回最新的两个版本（当前为 1.25/1.26），
# 下面所有版本线都会解析为空字符串，导致每个选项都装不上。
GO_JSON="$(curl -fsSL 'https://golang.google.cn/dl/?mode=json&include=all')"

resolve_version() {
  local minor="$1"
  echo "$GO_JSON" \
    | grep -oE "\"version\": \"go${minor}\.[0-9]+\"" \
    | grep -oE "go${minor}\.[0-9]+" \
    | sort -V | tail -n1
}

# ---------- 2. 选择版本 ----------
GO_BANDS=(1.21 1.22 1.23 1.24)
SET_GLOBAL=true
SELECTED=()

for arg in "$@"; do
  case "$arg" in
    --no-global) SET_GLOBAL=false ;;
    all) SELECTED=("${GO_BANDS[@]}") ;;
    *) SELECTED+=("$arg") ;;
  esac
done

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  menu="$(mktemp)"
  for v in "${GO_BANDS[@]}"; do
    echo "$v|Go $v  （最新补丁版）" >> "$menu"
  done
  SELECTED=()
  while IFS= read -r _l; do [ -n "$_l" ] && SELECTED+=("$_l"); done < <(fzf_or_read "请选择 Go 版本线> " "$menu" "1.23")
  rm -f "$menu"
fi

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  warn "未选择任何版本线，无需执行任何操作。"
  exit 0
fi

# ---------- 3. 安装所选版本线 ----------
info "开始安装 Go 版本线：${SELECTED[*]}"
RESOLVED=()
for band in "${SELECTED[@]}"; do
  ver="$(resolve_version "$band")"
  if [[ -z "$ver" ]]; then
    warn "无法解析 Go $band 对应的具体版本，跳过"
    continue
  fi
  RESOLVED+=("$ver")
  target="$VERSIONS_DIR/$ver"
  if [[ -x "$target/bin/go" ]]; then
    ok "$ver 已安装，跳过"
    continue
  fi
  info "正在安装 $ver (darwin/$GOARCH) ..."
  # 从阿里云镜像下载 tarball（含完整历史版本列表），国内速度远快于官方源
  url="https://mirrors.aliyun.com/golang/${ver}.darwin-${GOARCH}.tar.gz"
  tmp="$(mktemp -d)"
  curl -fsSL "$url" -o "$tmp/go.tgz"
  mkdir -p "$target"
  tar -C "$target" --strip-components=1 -xzf "$tmp/go.tgz"
  rm -rf "$tmp"
  ok "$ver 安装完成"
done

if [[ ${#RESOLVED[@]} -eq 0 ]]; then
  warn "没有安装任何版本。"
  exit 0
fi

# ---------- 4. 设置当前启用的工具链 ----------
if $SET_GLOBAL; then
  ACTIVE="${RESOLVED[0]}"
  ln -sfn "$VERSIONS_DIR/$ACTIVE" "$GO_ROOT/current"
  export PATH="$GO_ROOT/current/bin:$PATH"
  ok "当前启用的 Go 已设为 $ACTIVE ($("$GO_ROOT/current/bin/go" version))"
fi

# ---------- 4b. 配置国内模块代理 ----------
# go env -w 会写入用户级配置，重复执行不会产生副作用（幂等）
if command -v go >/dev/null 2>&1; then
  go env -w GOPROXY=https://goproxy.cn,direct || true
  go env -w GOSUMDB=sum.golang.google.cn || true
  ok "已配置 Go 模块代理：GOPROXY=goproxy.cn，GOSUMDB=sum.golang.google.cn"
fi

# ---------- 3b. 可选的 Go 周边工具 ----------
if [[ -t 0 ]]; then
  emenu="$(mktemp)"
  echo "golangci-lint|golangci-lint  （聚合式代码检查工具）" >> "$emenu"
  echo "dlv|Delve  （调试器）"                               >> "$emenu"
  echo "air|air  （热重载）"                                 >> "$emenu"
  ECO=()
  while IFS= read -r _l; do [ -n "$_l" ] && ECO+=("$_l"); done < <(fzf_or_read "Go 周边工具（直接回车跳过）> " "$emenu" "")
  rm -f "$emenu"
  # 必须先判空：bash 3.2 在 set -u 下展开空数组会报 unbound variable
  if [[ ${#ECO[@]} -gt 0 ]]; then
    for t in "${ECO[@]}"; do
      if brew list --formula "$t" >/dev/null 2>&1; then
        ok "${t} 已安装，跳过"
      else
        brew install "$t"; ok "${t} 安装完成"
      fi
    done
    ok "Go 周边工具安装完毕"
  fi
fi

# ---------- 5. shell 配置文件设置 ----------
cat <<'EOF'

Go 已安装在 ~/.go 目录下。若想在新开的终端中使用，请在 ~/.zshrc 中添加：

  export GOROOT="$HOME/.go/current"
  export PATH="$GOROOT/bin:$PATH"
  export GOPATH="$HOME/go"

切换当前启用的工具链：
  ln -sfn ~/.go/versions/go1.23.5 ~/.go/current   # 之后重新打开终端
  go version

模块代理（本脚本已自动配置，如需手动设置）：
  go env -w GOPROXY=https://goproxy.cn,direct
  go env -w GOSUMDB=sum.golang.google.cn

EOF

# ---------- 6. 显示结果 ----------
ok "已安装的 Go 工具链："
ls "$VERSIONS_DIR"
info "全部完成 🎉"
