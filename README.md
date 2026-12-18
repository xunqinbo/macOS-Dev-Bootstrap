# macOS Developer Bootstrap（cn 分支）

面向中国大陆网络环境的 macOS 裸机初始化脚本集：基础 CLI、主流语言工具链、AI 编码 agent。
下载源已切换为国内镜像（Homebrew 清华源、npm npmmirror、Go goproxy.cn、crates.io rsproxy 等）。

## 快速开始

```bash
./setup.sh                       # 交互式菜单：勾选需要的脚本
./setup.sh java python go        # 跳过菜单，直接执行指定脚本
```

- `bootstrap.sh` 是唯一必选脚本，始终会执行；其余脚本按需勾选。
- 所有脚本幂等：已安装的包与版本会自动跳过，可重复运行。
- 兼容 macOS 自带的 `/bin/bash` 3.2，无需先升级 bash。
- 各语言脚本默认交互式选择版本；也可用参数非交互安装，例如 `./java.sh 21`、`./python.sh all`。

## 脚本一览

| 脚本 | 用途 |
| --- | --- |
| `bootstrap.sh` | 基础环境（必选） |
| `java.sh` | Eclipse Temurin JDK + jenv |
| `python.sh` | pyenv 管理 Python |
| `dotnet.sh` | .NET SDK（dotnet-install.sh） |
| `go.sh` | Go 工具链（自包含 + 符号链接切换） |
| `rust.sh` | rustup 工具链 |
| `ruby.sh` | rbenv + ruby-build |
| `node.sh` | nvm 管理 Node.js |
| `cpp.sh` | C/C++ 编译器、构建系统与包管理器 |
| `agents.sh` | AI 编码 agent 命令行工具 |

## 支持的技术栈

勾选含义：`[x]` 表示脚本默认安装或默认选中的项；`[ ]` 表示可选项，需手动勾选或显式开启。
有 fzf 时可在菜单中自由勾选；无 fzf 时回车采用脚本内置的默认值。

### 基础环境（`bootstrap.sh`，必选）

- [x] Xcode Command Line Tools
- [x] Homebrew（清华镜像）
- [x] Git
- [x] wget
- [x] tree
- [x] jq
- [x] htop
- [x] ripgrep（rg）
- [x] fd
- [x] bat
- [x] fzf
- [x] tmux
- [x] coreutils
- [ ] Docker Desktop（运行时询问，默认不装）
- [ ] iTerm2（脚本中取消注释后安装）
- [ ] Oh My Zsh（同上）
- [ ] Starship（同上）
- [ ] Visual Studio Code（同上）
- [ ] Neovim（同上）
- [ ] kubectl（同上）
- [ ] helm（同上）
- [ ] terraform（同上）
- [ ] awscli（同上）

### Java（`java.sh`）

- [ ] JDK 8（temurin@8）
- [ ] JDK 11（temurin@11）
- [ ] JDK 17（temurin@17）
- [x] JDK 21（temurin@21，默认）
- [ ] JDK 25（temurin）
- [x] jenv（默认安装，`--no-jenv` 可跳过）
- [ ] Maven
- [ ] Gradle
- [ ] sbt

安装后会自动写入 `~/.m2/settings.xml` 与 `~/.gradle/init.gradle`，使用阿里云镜像。

### Python（`python.sh`）

- [ ] Python 3.9
- [ ] Python 3.10
- [ ] Python 3.11
- [x] Python 3.12（默认）
- [ ] Python 3.13
- [x] pyenv 及构建依赖（openssl / readline / sqlite3 / xz / zlib / tcl-tk）
- [ ] pipx
- [ ] Poetry
- [ ] pipenv
- [ ] pyenv-virtualenv

默认把所选第一个版本设为全局默认，并配置 pip 清华源；`--no-global` 可跳过。

### .NET（`dotnet.sh`）

- [ ] .NET 6.0（LTS）
- [ ] .NET 7.0（STS）
- [x] .NET 8.0（LTS，默认）
- [ ] .NET 9.0（STS）
- [ ] .NET 10.0（LTS）
- [x] NuGet 华为云镜像源（自动配置）
- [ ] dotnet-ef
- [ ] csharpier

多版本并存于 `~/.dotnet`，按项目用 `global.json` 切换。

### Go（`go.sh`）

- [ ] Go 1.21
- [ ] Go 1.22
- [x] Go 1.23（默认）
- [ ] Go 1.24
- [x] GOPROXY / GOSUMDB 国内代理（自动配置）
- [ ] golangci-lint
- [ ] Delve（dlv）
- [ ] air

工具链下载到 `~/.go/versions`，通过 `~/.go/current` 符号链接切换当前版本。

### Rust（`rust.sh`）

- [x] Rust stable（默认）
- [ ] Rust beta
- [ ] Rust nightly
- [x] crates.io 国内镜像（rsproxy，自动配置）
- [ ] rustfmt
- [ ] clippy
- [ ] cargo-watch
- [ ] cargo-nextest
- [ ] cargo-edit

rustup 分发源同样走 rsproxy.cn；也可传固定版本号，例如 `./rust.sh 1.85.0`。

### Ruby（`ruby.sh`）

- [ ] Ruby 3.1
- [ ] Ruby 3.2
- [x] Ruby 3.3（默认）
- [ ] Ruby 3.4
- [x] rbenv + ruby-build 及构建依赖（openssl@3 / readline / libyaml / gmp）
- [ ] Bundler
- [ ] Rails
- [ ] rbenv-default-gems

默认配置 gem 镜像为 RubyChina；`--no-global` 可跳过设为全局默认。

### Node.js（`node.sh`）

- [ ] Node 14（仅 Intel Mac，已停止维护）
- [ ] Node 18（LTS）
- [x] Node 20（LTS，默认）
- [ ] Node 22（LTS）
- [x] nvm
- [x] npm 镜像（npmmirror，自动配置）
- [ ] yarn
- [ ] pnpm

Apple Silicon 上不提供 Node 14（无原生 arm64 构建）。

### C/C++（`cpp.sh`）

- [x] llvm（Clang / LLD / clang-format / clang-tidy）
- [ ] gcc
- [x] cmake
- [x] ninja
- [x] ccache
- [x] conan
- [ ] vcpkg
- [ ] gdb
- [ ] meson
- [ ] bazel

默认选中 llvm / cmake / ninja / ccache / conan；`./cpp.sh all` 安装全部组件。

### AI 编码 agent（`agents.sh`）

默认不选中任何 agent，需手动勾选；列表来自本仓库的 `agents.cfg`（中文版更全，含 CN 专属版本 `qodercn`）。

- [ ] antigravity
- [ ] claude
- [ ] cline
- [ ] codebuddy
- [ ] codex
- [ ] continue
- [ ] copilot
- [ ] cursor
- [ ] goose
- [ ] grok
- [ ] kimi
- [ ] kilo
- [ ] kiro
- [ ] openclaw
- [ ] opencode
- [ ] qoder
- [ ] qodercn
- [ ] qwen-code
- [ ] trae

安装方式写在 `agents.cfg` 每行（`name|method|target|command`）：多数 agent 走官方 shell 安装脚本，部分走 npm，goose 走 brew。增删或改安装方式只改 cfg，脚本无需改动。
