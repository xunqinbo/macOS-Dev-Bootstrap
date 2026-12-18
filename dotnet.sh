#!/usr/bin/env bash
#
# dotnet.sh — 在 macOS 上安装一个或多个 .NET SDK
#
# 使用微软官方的 `dotnet-install.sh`，多个 SDK 会并存安装到 ~/.dotnet。
# 版本切换通过项目级的 `global.json`（.NET 官方机制）完成 —— 详见脚本末尾说明。
# .NET 没有 jenv/pyenv 那样的全局版本切换器；如果确实需要，请改用
# `asdf` + `asdf-dotnet` 插件。
#
# 提供的版本通道：6.0 (LTS) 7.0 (STS) 8.0 (LTS) 9.0 (STS) 10.0 (LTS)
#
# 国内镜像：安装完成后会自动配置 NuGet 华为云镜像源，加速包还原；
#          dotnet-install.sh 本身仍从 dot.net 获取（暂无稳定的国内镜像）。
#
# 用法：
#   ./dotnet.sh            # 交互式：从菜单中选择版本通道
#   ./dotnet.sh 8.0 9.0    # 非交互式安装指定版本通道
#   ./dotnet.sh all        # 安装列表中的全部版本通道
#   ./dotnet.sh 8.0 --no-rc  # （rc 参数为预留项，不影响安装行为）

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

# ---------- 0. 环境检查 ----------
if [[ "$(uname)" != "Darwin" ]]; then
  echo "本脚本仅支持 macOS，当前系统：$(uname)" >&2
  exit 1
fi

# ---------- 1. 准备 dotnet-install.sh 与安装目录 ----------
DOTNET_ROOT="${DOTNET_ROOT:-$HOME/.dotnet}"
export DOTNET_ROOT
export PATH="$DOTNET_ROOT:$PATH"

INSTALLER="/tmp/dotnet-install.sh"
info "正在下载微软官方的 dotnet-install.sh ..."
curl -fsSL https://dot.net/v1/dotnet-install.sh -o "$INSTALLER"
chmod +x "$INSTALLER"
ok "安装器已就绪：$INSTALLER"

# ---------- 2. 版本选择 ----------
# 长期支持 (LTS)：6.0、8.0、10.0   |   标准支持 (STS)：7.0、9.0
DOTNET_BANDS=(6.0 7.0 8.0 9.0 10.0)
SELECTED=()

for arg in "$@"; do
  case "$arg" in
    --no-rc) : ;;   # 仅为保持参数对称而接受，对安装无影响
    all) SELECTED=("${DOTNET_BANDS[@]}") ;;
    *) SELECTED+=("$arg") ;;
  esac
done

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  menu="$(mktemp)"
  for v in "${DOTNET_BANDS[@]}"; do
    case "$v" in
      6.0|8.0|10.0) tag="长期支持 LTS" ;;
      *) tag="标准支持 STS" ;;
    esac
    echo "$v|.NET $v  ($tag)" >> "$menu"
  done
  SELECTED=()
  while IFS= read -r _l; do [ -n "$_l" ] && SELECTED+=("$_l"); done < <(fzf_or_read "请选择要安装的 .NET 版本通道> " "$menu" "8.0")
  rm -f "$menu"
fi

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  warn "未选择任何版本通道，无需执行任何操作。"
  exit 0
fi

# ---------- 3. 安装所选版本通道 ----------
info "即将安装 .NET SDK 版本通道：${SELECTED[*]}"
for band in "${SELECTED[@]}"; do
  # 是否已安装？"dotnet --list-sdks" 的输出形如 "8.0.100 [...]"
  if dotnet --list-sdks 2>/dev/null | grep -q "^${band}\."; then
    ok ".NET $band 已安装，跳过"
  else
    info "正在安装 .NET $band SDK（最新补丁版本）..."
    "$INSTALLER" --channel "$band" --install-dir "$DOTNET_ROOT"
    ok ".NET $band 安装完成"
  fi
done

# ---------- 3b. 配置 NuGet 国内镜像源 ----------
# 幂等：先检查是否已存在名为 huaweicloud 的源，已存在则跳过，避免重复添加报错。
# 所有失败均已兜底，镜像配置不成功也不会中断整个脚本。
if dotnet nuget list source 2>/dev/null | grep -q "huaweicloud"; then
  ok "NuGet 国内镜像源 huaweicloud 已配置，跳过"
else
  info "正在添加 NuGet 华为云镜像源 ..."
  if dotnet nuget add source https://repo.huaweicloud.com/repository/nuget/v3/index.json -n huaweicloud; then
    ok "NuGet 华为云镜像源配置完成（移除命令：dotnet nuget remove source huaweicloud）"
  else
    warn "NuGet 镜像源配置失败，可稍后手动配置，不影响本次安装"
  fi
fi

# ---------- 3c. 可选的 .NET 全局工具 ----------
if [[ -t 0 ]]; then
  emenu="$(mktemp)"
  echo "dotnet-ef|Entity Framework Core 工具" >> "$emenu"
  echo "csharpier|C# 代码格式化工具"           >> "$emenu"
  ECO=()
  while IFS= read -r _l; do [ -n "$_l" ] && ECO+=("$_l"); done < <(fzf_or_read ".NET 全局工具（直接回车可跳过）> " "$emenu" "")
  rm -f "$emenu"
  # 必须先判空：bash 3.2 在 set -u 下展开空数组会报 unbound variable
  if [[ ${#ECO[@]} -gt 0 ]]; then
    for t in "${ECO[@]}"; do
      if dotnet tool list --global 2>/dev/null | grep -q "$t"; then
        ok "${t} 已安装，跳过"
      else
        info "正在安装 dotnet 工具 ${t} ..."
        dotnet tool install --global "$t"
        ok "${t} 安装完成"
      fi
    done
    ok ".NET 全局工具安装完毕"
  fi
fi

# ---------- 4. shell 配置文件设置 ----------
cat <<'EOF'

.NET 已安装到 ~/.dotnet。若要在新开的终端中使用，请在 ~/.zshrc 中追加：

  export DOTNET_ROOT="$HOME/.dotnet"
  export PATH="$DOTNET_ROOT:$PATH"

按项目切换 SDK：在项目根目录放置 global.json：

  {
    "sdk": { "version": "8.0.100", "rollForward": "latestFeature" }
  }

常用命令：
  dotnet --list-sdks         # 查看已安装的 SDK
  dotnet --version           # 查看当前生效的 SDK
  dotnet nuget list source   # 查看 NuGet 包源（含已配置的国内镜像）

EOF

# ---------- 5. 输出结果 ----------
ok "已安装的 .NET SDK："
dotnet --list-sdks
info "全部完成 🎉"
