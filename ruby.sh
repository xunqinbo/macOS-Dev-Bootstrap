#!/usr/bin/env bash
#
# ruby.sh — install one or more Ruby versions on macOS via rbenv
#
# Uses `rbenv` + `ruby-build` (the Ruby equivalent of pyenv). Build
# dependencies are installed first so Ruby compiles with OpenSSL/readline.
# The latest patch for each minor band is resolved automatically.
#
# Version bands offered: 3.1 3.2 3.3 3.4 (latest patch auto-resolved)
#
# Usage:
#   ./ruby.sh            # interactive: pick version bands from a menu
#   ./ruby.sh 3.2 3.3    # install specific bands non-interactively
#   ./ruby.sh all        # install every band in the list
#   ./ruby.sh 3.3 --no-global  # install 3.3 without setting it global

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

# ---------- install helper (skip if already installed) ----------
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

# ---------- 0. environment check ----------
if [[ "$(uname)" != "Darwin" ]]; then
  echo "This script only supports macOS. Current system: $(uname)" >&2
  exit 1
fi

if ! command -v brew >/dev/null 2>&1; then
  echo "Homebrew is required. Please run bootstrap.sh first." >&2
  exit 1
fi

# ---------- 1. rbenv + ruby-build + build dependencies ----------
info "Installing rbenv, ruby-build and build dependencies ..."
brew_install openssl@3
brew_install readline
brew_install libyaml
brew_install gmp
brew_install rbenv
brew_install ruby-build

# make rbenv available in the current session
export PATH="$HOME/.rbenv/bin:$PATH"
eval "$(rbenv init -)"
# point the build at Homebrew's OpenSSL/readline
export RUBY_CONFIGURE_OPTS="--with-openssl-dir=$(brew --prefix openssl@3) --with-readline-dir=$(brew --prefix readline)"

# ---------- 2. resolve latest patch for each minor band ----------
resolve_ruby() {
  local minor="$1"
  ruby-build --definitions 2>/dev/null \
    | grep -E "^${minor}\.[0-9]+$" \
    | sort -V | tail -n1
}

# ---------- 3. version selection ----------
RUBY_BANDS=(3.1 3.2 3.3 3.4)
SET_GLOBAL=true
SELECTED=()

for arg in "$@"; do
  case "$arg" in
    --no-global) SET_GLOBAL=false ;;
    all) SELECTED=("${RUBY_BANDS[@]}") ;;
    *) SELECTED+=("$arg") ;;
  esac
done

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  menu="$(mktemp)"
  for v in "${RUBY_BANDS[@]}"; do
    echo "$v|Ruby $v  (latest patch)" >> "$menu"
  done
  SELECTED=()
  while IFS= read -r _l; do [ -n "$_l" ] && SELECTED+=("$_l"); done < <(fzf_or_read "Select Ruby band(s)> " "$menu" "3.3")
  rm -f "$menu"
fi

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  warn "No bands selected, nothing to do."
  exit 0
fi

# ---------- 4. install selected bands ----------
info "Installing Ruby band(s): ${SELECTED[*]}"
RESOLVED=()
for band in "${SELECTED[@]}"; do
  ver="$(resolve_ruby "$band")"
  if [[ -z "$ver" ]]; then
    warn "Could not resolve a version for Ruby $band, skipping"
    continue
  fi
  RESOLVED+=("$ver")
  if rbenv prefix "$ver" >/dev/null 2>&1; then
    ok "Ruby $ver already installed, skipping"
  else
    info "Installing Ruby $ver ..."
    rbenv install "$ver"
    ok "Ruby $ver installed"
  fi
done

if [[ ${#RESOLVED[@]} -eq 0 ]]; then
  warn "Nothing installed."
  exit 0
fi

# ---------- 5. set global default ----------
if $SET_GLOBAL; then
  DEFAULT_VER="${RESOLVED[0]}"
  rbenv global "$DEFAULT_VER"
  rbenv rehash
  ok "Global Ruby set to $DEFAULT_VER ($(ruby --version))"
fi

# ---------- 4b. optional Ruby tooling ----------
if [[ -t 0 ]]; then
  emenu="$(mktemp)"
  echo "bundler|Bundler  (gem)"                       >> "$emenu"
  echo "rails|Rails  (gem)"                           >> "$emenu"
  echo "rbenv-default-gems|rbenv-default-gems  (plugin)" >> "$emenu"
  ECO=()
  while IFS= read -r _l; do [ -n "$_l" ] && ECO+=("$_l"); done < <(fzf_or_read "Ruby tooling (Enter to skip)> " "$emenu" "")
  rm -f "$emenu"
  # guard first: bash 3.2 errors on empty-array expansion under set -u
  if [[ ${#ECO[@]} -gt 0 ]]; then
    for t in "${ECO[@]}"; do
      case "$t" in
        bundler|rails) gem install "$t" ;;
        *) brew_install "$t" ;;
      esac
      ok "$t ready"
    done
    ok "Ruby tooling done"
  fi
fi

# ---------- 6. shell rc setup ----------
cat <<'EOF'

rbenv is installed. To use it in new shells, add to ~/.zshrc:

  export PATH="$HOME/.rbenv/bin:$PATH"
  eval "$(rbenv init -)"

Switch versions with:
  rbenv global 3.3       # system-wide default
  rbenv local 3.2        # per-project (writes .ruby-version)
  rbenv versions         # list installed

EOF

# ---------- 7. show result ----------
ok "Installed Ruby versions:"
rbenv versions
info "All done 🎉"
