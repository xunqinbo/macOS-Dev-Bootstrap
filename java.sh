#!/usr/bin/env bash
#
# java.sh — 在 macOS 上安装一个或多个 Java LTS JDK
#
# 通过 Homebrew casks 安装 Eclipse Temurin（Adoptium）JDK，并可选安装
# `jenv` 以便在不同版本之间切换。
#
# 支持的 LTS 版本：8、11、17、21、25
#
# 用法：
#   ./java.sh              # 交互式：从菜单中选择版本
#   ./java.sh 8 11 17      # 非交互式安装指定版本
#   ./java.sh all          # 安装所有 LTS 版本
#   ./java.sh 21 --no-jenv # 安装 21 但不安装 jenv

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

brew_cask_install() {
  local pkg="$1"
  if brew list --cask "$pkg" >/dev/null 2>&1; then
    ok "$pkg 已安装，跳过"
  else
    info "正在安装 $pkg ..."
    brew install --cask "$pkg"
    ok "$pkg 已安装"
  fi
}

# ---------- 0. 环境检查 ----------
if [[ "$(uname)" != "Darwin" ]]; then
  echo "本脚本仅支持 macOS。当前系统：$(uname)" >&2
  exit 1
fi

if ! command -v brew >/dev/null 2>&1; then
  echo "需要先安装 Homebrew。请先运行 bootstrap.sh。" >&2
  exit 1
fi

# ---------- 1. LTS 版本 -> cask 映射 ----------
# Java 25 是当前最新的 LTS，由普通的 `temurin` cask 提供。
# （使用函数形式以保持脚本与 macOS /bin/bash 3.2 兼容，
#   该版本不支持关联数组）
jdk_cask() {
  case "$1" in
    8)  echo "temurin@8" ;;
    11) echo "temurin@11" ;;
    17) echo "temurin@17" ;;
    21) echo "temurin@21" ;;
    25) echo "temurin" ;;
  esac
}
LTS_VERSIONS=(8 11 17 21 25)

# ---------- 2. 解析参数 ----------
USE_JENV=true
 SELECTED=()
for arg in "$@"; do
  case "$arg" in
    --no-jenv) USE_JENV=false ;;
    all) SELECTED=("${LTS_VERSIONS[@]}") ;;
    *) SELECTED+=("$arg") ;;
  esac
done

# ---------- 3. 未指定版本时交互式（fzf）选择 ----------
if [[ ${#SELECTED[@]} -eq 0 ]]; then
  menu="$(mktemp)"
  for v in "${LTS_VERSIONS[@]}"; do
    echo "$v|Java $v  （cask：$(jdk_cask "$v")）" >> "$menu"
  done
  SELECTED=()
  while IFS= read -r _l; do [ -n "$_l" ] && SELECTED+=("$_l"); done < <(fzf_or_read "选择 Java 版本> " "$menu" "21")
  rm -f "$menu"
fi

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  warn "未选择任何版本，无需操作。"
  exit 0
fi

# ---------- 4. 安装所选 JDK ----------
info "正在安装 Java LTS 版本：${SELECTED[*]}"
for v in "${SELECTED[@]}"; do
  cask="${JDK_CASK[$v]:-}"
  if [[ -z "$cask" ]]; then
    warn "版本 '$v' 没有对应的 cask 映射，跳过"
    continue
  fi
  brew_cask_install "$cask"
done

# ---------- 5. 可选的 jenv 配置 ----------
if $USE_JENV; then
  brew_install jenv

  # 将每个已安装的 Temurin JDK 注册到 jenv
  info "正在将已安装的 JDK 注册到 jenv ..."
  for dir in /Library/Java/JavaVirtualMachines/temurin-*.jdk; do
    [ -e "$dir" ] || continue
    jenv add "$dir/Contents/Home" 2>/dev/null || true
  done

  cat <<'EOF'

已安装 jenv。若需使用，请将以下内容添加到你的 shell rc 文件
（~/.zshrc）并重启终端：

  export PATH="$HOME/.jenv/bin:$PATH"
  eval "$(jenv init -)"

随后可使用以下命令切换版本：
  jenv global 21        # 系统级默认
  jenv local 17         # 按项目设置
  jenv versions         # 列出已安装版本

EOF
fi

# ---------- 5b. 可选的 Java 构建工具 ----------
if [[ -t 0 ]]; then
  emenu="$(mktemp)"
  echo "maven|Maven  （构建自动化）"        >> "$emenu"
  echo "gradle|Gradle  （构建自动化）"      >> "$emenu"
  echo "sbt|sbt  （Scala 构建工具）"        >> "$emenu"
  ECO=()
  while IFS= read -r _l; do [ -n "$_l" ] && ECO+=("$_l"); done < <(fzf_or_read "Java 构建工具（回车跳过）> " "$emenu" "")
  rm -f "$emenu"
  # 必须先判空：bash 3.2 在 set -u 下展开空数组会报 unbound variable
  if [[ ${#ECO[@]} -gt 0 ]]; then
    for t in "${ECO[@]}"; do brew_install "$t"; done
    ok "Java 构建工具安装完成"
  fi

  # 配置 Maven / Gradle 国内镜像（阿里云）
  mkdir -p ~/.m2
  cat > ~/.m2/settings.xml <<'XML'
<settings>
  <mirrors>
    <mirror>
      <id>aliyun</id>
      <name>Aliyun Maven</name>
      <url>https://maven.aliyun.com/repository/public</url>
      <mirrorOf>*</mirrorOf>
    </mirror>
  </mirrors>
</settings>
XML
  mkdir -p ~/.gradle
  cat > ~/.gradle/init.gradle <<'GROOVY'
allprojects {
    repositories {
        maven { url 'https://maven.aliyun.com/repository/public' }
        mavenLocal()
        mavenCentral()
    }
}
GROOVY
  info "已配置 Maven/Gradle 阿里云镜像"
fi

# ---------- 6. 展示结果 ----------
ok "已安装的 JDK："
/usr/libexec/java_home -V 2>&1 | grep -i temurin || true
info "全部完成 🎉"
