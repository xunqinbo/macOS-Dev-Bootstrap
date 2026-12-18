#!/usr/bin/env bash
#
# cpp.sh — 在 macOS 上安装 C/C++ 开发工具链
#
# 与其他语言脚本不同，C/C++ 没有统一的“版本管理器”。
# 本脚本通过 Homebrew 安装一组精选的构建工具、编译器和包管理器，
# 已安装的组件会自动跳过。
#
# 国内镜像：本脚本直接复用 bootstrap.sh 已配置好的 Homebrew 清华镜像
#          （HOMEBREW_BOTTLE_DOMAIN 以及 brew / homebrew-core 的 git remote），
#          因此这里不需要再单独设置下载源，请先执行 bootstrap.sh。
#
# 组件（括号内为 brew 包名）：
#   llvm     - Clang、LLD、clang-format、clang-tidy   (llvm)
#   gcc      - GNU 编译器套件 (g++)                    (gcc)
#   cmake    - 构建系统生成器                          (cmake)
#   ninja    - 高速构建执行器                          (ninja)
#   ccache   - 编译缓存                                (ccache)
#   conan    - C/C++ 包管理器                          (conan)
#   vcpkg    - C/C++ 包管理器（微软）                  (vcpkg)
#   gdb      - GNU 调试器                              (gdb)
#
# 用法：
#   ./cpp.sh            # 交互式：从菜单中选择组件
#   ./cpp.sh llvm cmake ninja   # 安装指定组件
#   ./cpp.sh all         # 安装全部组件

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

# ---------- 交互式多选（优先 fzf，缺失时回退到 read） ----------
# 用法：fzf_or_read "<提示语>" <每行为 "值|标签" 的文件> [默认值]
# 将选中的值逐行输出到 stdout。若系统中有 `fzf` 则使用 `fzf --multi`
# （方向键移动 + 空格勾选 + 回车确认）；没有 fzf 时回退为普通提示
# （输入空格分隔的选项，或输入 'a' 表示全选）。
# 面向用户的提示信息统一写入 /dev/tty，以保证本函数在进程替换中也能正常工作。
fzf_or_read() {
  local prompt="$1" file="$2" default="${3:-}"
  local out; out="$(mktemp)"
  if command -v fzf >/dev/null 2>&1; then
    fzf --multi --prompt="$prompt " --delimiter='|' --with-nth=2 \
        --bind='ctrl-a:select-all,ctrl-d:deselect-all' \
        < "$file" | cut -d'|' -f1 > "$out"
  else
    echo "  （未找到 fzf —— 请输入空格分隔的选项，或输入 'a' 表示全选）" >/dev/tty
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
          warn "未知选项 '$tok'，已忽略" >/dev/tty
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
    ok "$pkg 安装完成"
  fi
}

# ---------- 0. 环境检查 ----------
if [[ "$(uname)" != "Darwin" ]]; then
  echo "本脚本仅支持 macOS，当前系统：$(uname)" >&2
  exit 1
fi

if ! command -v brew >/dev/null 2>&1; then
  echo "本脚本依赖 Homebrew，请先运行 bootstrap.sh。" >&2
  exit 1
fi

# ---------- 1. 组件选择 ----------
# 组件名与 brew 包名一一对应，直接复用即可。
COMPONENTS=(llvm gcc cmake ninja ccache conan vcpkg gdb meson bazel)
DEFAULTS=(llvm cmake ninja ccache conan)

SELECTED=()
for arg in "$@"; do
  if [[ "$arg" == "all" ]]; then
    SELECTED=("${COMPONENTS[@]}")
  else
    SELECTED+=("$arg")
  fi
done

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  menu="$(mktemp)"
# bash 3.2 没有关联数组 —— 这里改用函数来提供各组件的描述文本
comp_desc() {
  case "$1" in
    llvm)  echo "Clang / LLD / clang-format / clang-tidy" ;;
    gcc)   echo "GNU 编译器套件 (g++)" ;;
    cmake) echo "构建系统生成器" ;;
    ninja) echo "高速构建执行器" ;;
    ccache) echo "编译缓存" ;;
    conan) echo "C/C++ 包管理器" ;;
    vcpkg) echo "C/C++ 包管理器（微软）" ;;
    gdb)   echo "GNU 调试器" ;;
    meson) echo "构建系统（快速、易用）" ;;
    bazel) echo "构建系统（谷歌）" ;;
  esac
}
  for c in "${COMPONENTS[@]}"; do
    printf "%s|%-7s — %s\n" "$c" "$c" "$(comp_desc "$c")" >> "$menu"
  done
  SELECTED=()
  while IFS= read -r _l; do [ -n "$_l" ] && SELECTED+=("$_l"); done < <(fzf_or_read "请选择要安装的 C/C++ 组件> " "$menu" "${DEFAULTS[*]}")
  rm -f "$menu"
fi

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  warn "未选择任何组件，无需执行任何操作。"
  exit 0
fi

# ---------- 2. 安装所选组件 ----------
info "即将安装 C/C++ 组件：${SELECTED[*]}"
for c in "${SELECTED[@]}"; do
  brew_install "$c"
done

# ---------- 2b. 国内加速提示（conan / vcpkg） ----------
# 仅打印提示，不会自动修改用户的任何配置。
case " ${SELECTED[*]} " in
  *" vcpkg "*)
    info "国内提示：vcpkg 下载依赖源码/二进制包较慢时，可配置资产缓存镜像，例如："
    info "  export X_VCPKG_ASSET_SOURCES='x-azurl,<你的镜像地址>,,readwrite'"
    ;;
esac
case " ${SELECTED[*]} " in
  *" conan "*)
    info "国内提示：conan 拉取 recipe / 二进制包较慢时，可配置国内 remote 或代理，例如："
    info "  conan remote add <名称> <国内源地址>   # 或设置 HTTPS_PROXY 环境变量"
    ;;
esac

# ---------- 3. shell 配置文件设置 ----------
# Homebrew 的 llvm 属于 keg-only（默认不加入 PATH），需要显式添加。
LLVM_PREFIX="/opt/homebrew/opt/llvm"
[[ "$(uname -m)" == "x86_64" ]] && LLVM_PREFIX="/usr/local/opt/llvm"

cat <<EOF

C/C++ 工具链已通过 Homebrew 安装完成。如果安装了 'llvm'，请在 ~/.zshrc 中把它
加入 PATH，这样使用的才是 brew 版的 clang/clang-format，而非系统自带的 Apple Clang：

  export PATH="$LLVM_PREFIX/bin:\$PATH"

验证：
  clang --version      # brew 版 clang（前提是 llvm 已在 PATH 中）
  cmake --version
  conan --version

EOF

# ---------- 4. 输出结果 ----------
ok "已安装的组件：${SELECTED[*]}"
info "全部完成 🎉"
