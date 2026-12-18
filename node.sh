#!/usr/bin/env bash
#
# node.sh — install Node.js via nvm on macOS, plus package managers
#
# Uses `nvm` (Node Version Manager) to install side-by-side Node versions and
# switch between them. Package managers yarn/pnpm are installed globally into
# the default Node via npm.
#
# Version lines offered: 18 20 22 (all LTS lines; latest patch auto-resolved)
#
# Usage:
#   ./node.sh            # interactive: pick version lines from a menu
#   ./node.sh 20 22      # install specific lines non-interactively
#   ./node.sh all        # install every line in the list
#   ./node.sh 20 --no-default  # install 20 without setting it default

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

# ---------- interactive multi-select (fzf, with read fallback) ----------
# Usage: fzf_or_read "<prompt>" <file-of-"value|label"-lines> [default]
# Prints the selected values (one per line) to stdout. Uses `fzf --multi`
# when available (arrow keys + space to toggle + Enter to confirm); falls
# back to a plain prompt (type space-separated tokens, or 'a' for all) when
# fzf is missing. User-facing messages go to /dev/tty so the function stays
# safe inside a process substitution.
fzf_or_read() {
  local prompt="$1" file="$2" default="${3:-}"
  local out; out="$(mktemp)"
  if command -v fzf >/dev/null 2>&1; then
    fzf --multi --prompt="$prompt " --delimiter='|' --with-nth=2 \
        --bind='ctrl-a:select-all,ctrl-d:deselect-all' \
        < "$file" | cut -d'|' -f1 > "$out"
  else
    echo "  (fzf not found — type space-separated choices, or 'a' for all)" >/dev/tty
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
          warn "Unknown '$tok' ignored" >/dev/tty
        fi
      done
    fi
  fi
  cat "$out"; rm -f "$out"
}

# ---------- 0. environment check ----------
if [[ "$(uname)" != "Darwin" ]]; then
  echo "This script only supports macOS. Current system: $(uname)" >&2
  exit 1
fi
if ! command -v git >/dev/null 2>&1; then
  echo "git is required by nvm. Please run bootstrap.sh first." >&2
  exit 1
fi

# ---------- 1. install nvm (if missing) ----------
export NVM_DIR="$HOME/.nvm"
if [ -s "$NVM_DIR/nvm.sh" ]; then
  ok "nvm already installed"
else
  info "Installing nvm ..."
  curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.39.7/install.sh | bash
  ok "nvm installed"
fi
# load nvm into the current session
# shellcheck disable=SC1091
. "$NVM_DIR/nvm.sh"

# ---------- 2. version selection ----------
# Node 14 has no native arm64 build, so only offer it on Intel Macs
# (where it runs natively); Apple Silicon keeps the modern LTS lines.
if [[ "$(uname -m)" == "x86_64" ]]; then
  NODE_LINES=(14 18 20 22)
else
  NODE_LINES=(18 20 22)
fi
SET_DEFAULT=true
SELECTED=()

for arg in "$@"; do
  case "$arg" in
    --no-default) SET_DEFAULT=false ;;
    all) SELECTED=("${NODE_LINES[@]}") ;;
    *) SELECTED+=("$arg") ;;
  esac
done

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  menu="$(mktemp)"
  for v in "${NODE_LINES[@]}"; do
    if [[ "$v" == "14" ]]; then note="EOL"; else note="LTS line"; fi
    echo "$v|Node $v  ($note)" >> "$menu"
  done
  SELECTED=()
  while IFS= read -r _l; do [ -n "$_l" ] && SELECTED+=("$_l"); done < <(fzf_or_read "Select Node line(s)> " "$menu" "20")
  rm -f "$menu"
fi

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  warn "No lines selected, nothing to do."
  exit 0
fi

# ---------- 3. install selected lines ----------
info "Installing Node line(s): ${SELECTED[*]}"
for line in "${SELECTED[@]}"; do
  info "Installing Node $line (latest patch) ..."
  nvm install "$line"
  ok "Node $line installed"
done

# ---------- 4. set default ----------
if $SET_DEFAULT; then
  DEFAULT_LINE="${SELECTED[0]}"
  nvm alias default "$DEFAULT_LINE" >/dev/null
  nvm use default >/dev/null
  ok "Default Node set to $DEFAULT_LINE ($(node --version))"
fi

# ---------- 5. optional package managers ----------
npm_g_install() {
  local pkg="$1"
  if npm ls -g --depth=0 "$pkg" >/dev/null 2>&1; then
    ok "$pkg already installed, skipping"
  else
    info "Installing $pkg globally ..."
    npm install -g "$pkg"
    ok "$pkg installed"
  fi
}

if [[ -t 0 ]]; then
  emenu="$(mktemp)"
  echo "yarn|yarn  (package manager)"  >> "$emenu"
  echo "pnpm|pnpm  (package manager)"  >> "$emenu"
  ECO=()
  while IFS= read -r _l; do [ -n "$_l" ] && ECO+=("$_l"); done < <(fzf_or_read "Node package managers (Enter to skip)> " "$emenu" "")
  rm -f "$emenu"
  # guard first: bash 3.2 errors on empty-array expansion under set -u
  if [[ ${#ECO[@]} -gt 0 ]]; then
    for t in "${ECO[@]}"; do npm_g_install "$t"; done
    ok "Node package managers done"
  fi
fi

# ---------- 6. shell rc note ----------
cat <<'EOF'

nvm is installed. The installer already added the nvm block to ~/.zshrc.
If a new terminal does not find `nvm`, add:

  export NVM_DIR="$HOME/.nvm"
  [ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"

Switch versions with:
  nvm use 20          # current shell
  nvm alias default 20 # system-wide default
  nvm ls              # list installed

EOF

# ---------- 7. show result ----------
ok "Active Node: $(node --version) | npm: $(npm --version)"
info "All done 🎉"
