# macOS Developer Bootstrap

Bootstrap a macOS dev machine with base tooling, language toolchains, and AI coding agents.
This branch uses official upstream sources.

## Quick start

```bash
./setup.sh                       # interactive menu: pick the scripts you want
./setup.sh java python go        # skip the menu, run the listed scripts
```

- `bootstrap.sh` is the only mandatory script and always runs; everything else is opt-in.
- Every script is idempotent: already-installed packages and versions are skipped, so
  re-running is safe.
- Works with the macOS-bundled `/bin/bash` 3.2 — no newer bash required.
- Language scripts pick versions interactively by default; pass arguments for non-interactive
  installs, e.g. `./java.sh 21` or `./python.sh all`.

## Scripts

| Script | Purpose |
| --- | --- |
| `bootstrap.sh` | Base environment (mandatory) |
| `java.sh` | Eclipse Temurin JDKs + jenv |
| `python.sh` | Python versions via pyenv |
| `dotnet.sh` | .NET SDKs (dotnet-install.sh) |
| `go.sh` | Go toolchains (self-contained + symlink switching) |
| `rust.sh` | Rust toolchains via rustup |
| `ruby.sh` | Ruby via rbenv + ruby-build |
| `node.sh` | Node.js via nvm |
| `cpp.sh` | C/C++ compilers, build systems and package managers |
| `agents.sh` | AI coding agent CLIs |

## Supported stacks

Legend: `[x]` = installed or selected by default when the script runs; `[ ]` = optional,
requires explicit selection or enabling. With fzf installed you can freely toggle items;
without fzf, pressing Enter accepts the script's built-in default.

### Base environment (`bootstrap.sh`, mandatory)

- [x] Xcode Command Line Tools
- [x] Homebrew
- [x] Git
- [x] wget
- [x] tree
- [x] jq
- [x] htop
- [x] ripgrep (rg)
- [x] fd
- [x] bat
- [x] fzf
- [x] tmux
- [x] coreutils
- [ ] Docker Desktop (prompted at runtime, off by default)
- [ ] iTerm2 (uncomment in the script to install)
- [ ] Oh My Zsh (same)
- [ ] Starship (same)
- [ ] Visual Studio Code (same)
- [ ] Neovim (same)
- [ ] kubectl (same)
- [ ] helm (same)
- [ ] terraform (same)
- [ ] awscli (same)

### Java (`java.sh`)

- [ ] JDK 8 (temurin@8)
- [ ] JDK 11 (temurin@11)
- [ ] JDK 17 (temurin@17)
- [x] JDK 21 (temurin@21, default)
- [ ] JDK 25 (temurin)
- [x] jenv (installed by default; `--no-jenv` skips it)
- [ ] Maven
- [ ] Gradle
- [ ] sbt

### Python (`python.sh`)

- [ ] Python 3.9
- [ ] Python 3.10
- [ ] Python 3.11
- [x] Python 3.12 (default)
- [ ] Python 3.13
- [x] pyenv and build dependencies (openssl / readline / sqlite3 / xz / zlib / tcl-tk)
- [ ] pipx
- [ ] Poetry
- [ ] pipenv
- [ ] pyenv-virtualenv

The first selected version becomes the global default; `--no-global` skips that step.

### .NET (`dotnet.sh`)

- [ ] .NET 6.0 (LTS)
- [ ] .NET 7.0 (STS)
- [x] .NET 8.0 (LTS, default)
- [ ] .NET 9.0 (STS)
- [ ] .NET 10.0 (LTS)
- [ ] dotnet-ef
- [ ] csharpier

SDKs coexist under `~/.dotnet`; switch per project with `global.json`.

### Go (`go.sh`)

- [ ] Go 1.21
- [ ] Go 1.22
- [x] Go 1.23 (default)
- [ ] Go 1.24
- [ ] golangci-lint
- [ ] Delve (dlv)
- [ ] air

Toolchains are downloaded to `~/.go/versions`; the `~/.go/current` symlink selects the
active version.

### Rust (`rust.sh`)

- [x] Rust stable (default)
- [ ] Rust beta
- [ ] Rust nightly
- [ ] rustfmt
- [ ] clippy
- [ ] cargo-watch
- [ ] cargo-nextest
- [ ] cargo-edit

A pinned version works too, e.g. `./rust.sh 1.85.0`.

### Ruby (`ruby.sh`)

- [ ] Ruby 3.1
- [ ] Ruby 3.2
- [x] Ruby 3.3 (default)
- [ ] Ruby 3.4
- [x] rbenv + ruby-build and build dependencies (openssl@3 / readline / libyaml / gmp)
- [ ] Bundler
- [ ] Rails
- [ ] rbenv-default-gems

`--no-global` skips setting the first installed version as the global default.

### Node.js (`node.sh`)

- [ ] Node 14 (Intel Macs only, end of life)
- [ ] Node 18 (LTS)
- [x] Node 20 (LTS, default)
- [ ] Node 22 (LTS)
- [x] nvm
- [ ] yarn
- [ ] pnpm

Node 14 is not offered on Apple Silicon because it has no native arm64 build.

### C/C++ (`cpp.sh`)

- [x] llvm (Clang / LLD / clang-format / clang-tidy)
- [ ] gcc
- [x] cmake
- [x] ninja
- [x] ccache
- [x] conan
- [ ] vcpkg
- [ ] gdb
- [ ] meson
- [ ] bazel

llvm / cmake / ninja / ccache / conan are selected by default; `./cpp.sh all` installs
every component.

### AI coding agents (`agents.sh`)

No agent is selected by default. The list comes from this repo's `agents.cfg`
(international edition; CN-specific agents are only in the cn branch).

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
- [ ] qwen-code
- [ ] trae

Install methods live in `agents.cfg` on each line (`name|method|target|command`): most
agents use an official shell installer, some use npm, and goose uses brew. Edit the cfg to
add agents or change methods — no script change needed.
