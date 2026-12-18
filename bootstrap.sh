#!/usr/bin/env bash
#
# bootstrap.sh — macOS developer machine bootstrap script
#
# Target: a clean macOS install (Apple Silicon / Intel both supported)
# Default install: Xcode CLT + Homebrew + Git + common language-agnostic CLI tools
# Optional: Docker Desktop (prompted at runtime)
# Shell/Term section (iTerm2 / Oh My Zsh / Starship) is commented out by default — uncomment as needed
#
# Usage:
#   chmod +x bootstrap.sh
#   ./bootstrap.sh
#
# Note: safe to re-run. Already-installed packages are skipped by brew.

set -euo pipefail

# ---------- colored output ----------
if [ -t 1 ]; then
  C_RESET=$'\033[0m'; C_INFO=$'\033[1;34m'; C_OK=$'\033[1;32m'; C_WARN=$'\033[1;33m'
else
  C_RESET=""; C_INFO=""; C_OK=""; C_WARN=""
fi
info()  { echo "${C_INFO}[INFO]${C_RESET} $*"; }
ok()    { echo "${C_OK}[ OK ]${C_RESET} $*"; }
warn()  { echo "${C_WARN}[WARN]${C_RESET} $*"; }

# ---------- install helpers (skip if already installed) ----------
# install a brew formula only when it is not present
brew_install() {
  local pkg="$1"
  if brew list --formula "$pkg" >/dev/null 2>&1; then
    ok "$pkg already installed, skipping"
  else
    info "Installing $pkg ..."
    brew install "$pkg"
    ok "$pkg installed"
  fi
}

# install a brew cask only when it is not present
brew_cask_install() {
  local pkg="$1"
  if brew list --cask "$pkg" >/dev/null 2>&1; then
    ok "$pkg already installed, skipping"
  else
    info "Installing $pkg ..."
    brew install --cask "$pkg"
    ok "$pkg installed"
  fi
}

# ---------- 0. environment check ----------
if [[ "$(uname)" != "Darwin" ]]; then
  echo "This script only supports macOS. Current system: $(uname)" >&2
  exit 1
fi
info "Running on: $(sw_vers -productName) $(sw_vers -productVersion) ($(uname -m))"

# ---------- 1. Xcode Command Line Tools ----------
info "Checking Xcode Command Line Tools ..."
if xcode-select -p >/dev/null 2>&1; then
  ok "Xcode CLT already installed"
else
  info "Installing Xcode Command Line Tools (a license dialog will appear)..."
  xcode-select --install
  # --install is asynchronous; wait until it finishes
  until xcode-select -p >/dev/null 2>&1; do
    sleep 5
  done
  ok "Xcode CLT installation complete"
fi

# ---------- 2. Homebrew ----------
info "Checking Homebrew ..."
if command -v brew >/dev/null 2>&1; then
  ok "Homebrew already installed: $(brew --version | head -n1)"
else
  info "Installing Homebrew ..."
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  # put brew on PATH for the current shell (Apple Silicon default path)
  if [[ "$(uname -m)" == "arm64" ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  else
    eval "$(/usr/local/bin/brew shellenv)"
  fi
  ok "Homebrew installation complete"
fi

# make sure brew is available in the current session
if ! command -v brew >/dev/null 2>&1; then
  if [[ -x /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [[ -x /usr/local/bin/brew ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
  fi
fi

info "Updating Homebrew ..."
brew update

# ---------- 3. Git ----------
# Xcode CLT ships a git, but we install a newer one via brew and prefer it on PATH
brew_install git
ok "Git: $(git --version)"

# ---------- 4. common language-agnostic CLI tools ----------
info "Installing common CLI tools ..."
# wget       download utility
# tree       directory tree view
# jq         JSON processor
# htop       interactive process viewer
# ripgrep    code search (rg)
# fd         user-friendly file finder
# bat        cat with syntax highlighting
# fzf        fuzzy finder
# tmux       terminal multiplexer
# coreutils  GNU core utilities (ls/grep etc.)
CLI_TOOLS=(wget tree jq htop ripgrep fd bat fzf tmux coreutils)
for t in "${CLI_TOOLS[@]}"; do
  brew_install "$t"
done
ok "CLI tools ready: ${CLI_TOOLS[*]}"

# ---------- 5. Docker (optional, off by default) ----------
# Docker Desktop is a large download from the vendor CDN and has licensing
# implications for commercial use, so it is not part of the default install.
# Prompt in interactive runs; skip in non-interactive (CI).
WANT_DOCKER=0
if [[ -t 0 ]]; then
  read -r -p "Install Docker Desktop? [y/N] " ANS </dev/tty || ANS=""
  [[ "$ANS" =~ ^[Yy] ]] && WANT_DOCKER=1
fi

if [[ "$WANT_DOCKER" == "1" ]]; then
  brew_cask_install docker
  ok "Docker Desktop ready (open it from Launchpad once to finish setup)"
else
  info "Skipping Docker Desktop (optional; re-run this script to choose again)"
fi

# =====================================================================
# Optional sections (commented out by default — uncomment as needed)
# =====================================================================

# ---------- Shell / Terminal experience ----------
# info "Installing shell/terminal tools ..."
# brew_cask_install iterm2         # terminal emulator
# sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended  # Oh My Zsh
# brew_install starship            # cross-shell prompt (add to ~/.zshrc: eval "$(starship init zsh)")

# ---------- Language runtimes (uncomment as needed) ----------
# Node.js (via nvm version manager)
# curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.39.7/install.sh | bash
# Python (via pyenv)
# brew_install pyenv && pyenv install 3.12
# Go
# brew_install go
# Rust
# curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh

# ---------- Editors (uncomment as needed) ----------
# VS Code
# brew_cask_install visual-studio-code
# Neovim
# brew_install neovim

# ---------- Cloud-native / cloud CLIs (uncomment as needed) ----------
# brew_install kubectl helm terraform
# brew_install awscli

# =====================================================================
info "All done 🎉  Open a new terminal window to pick up PATH changes."
