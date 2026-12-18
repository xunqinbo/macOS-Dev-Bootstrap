#!/usr/bin/env bash
#
# python.sh — install one or more Python versions on macOS via pyenv
#
# Uses `pyenv` for isolated, switchable Python installs (the Pythonic
# equivalent of jenv for Java). Build dependencies are installed first so
# pyenv can compile CPython from source.
#
# Supported versions (recent stable): 3.9 3.10 3.11 3.12 3.13
#
# Usage:
#   ./python.sh             # interactive: pick versions from a menu
#   ./python.sh 3.11 3.12   # install specific versions non-interactively
#   ./python.sh all         # install every version in the list
#   ./python.sh 3.12 --no-global  # install 3.12 without setting it global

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

# ---------- 1. pyenv + build dependencies ----------
# These libs let pyenv compile CPython with SSL, readline, sqlite, etc.
info "Installing pyenv and build dependencies ..."
brew_install openssl
brew_install readline
brew_install sqlite3
brew_install xz
brew_install zlib
brew_install tcl-tk
brew_install pyenv

# make pyenv available in the current session
export PATH="$HOME/.pyenv/bin:$PATH"
eval "$(pyenv init -)"

# ---------- 2. version selection ----------
PY_VERSIONS=(3.9 3.10 3.11 3.12 3.13)
SET_GLOBAL=true
SELECTED=()

for arg in "$@"; do
  case "$arg" in
    --no-global) SET_GLOBAL=false ;;
    all) SELECTED=("${PY_VERSIONS[@]}") ;;
    *) SELECTED+=("$arg") ;;
  esac
done

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  menu="$(mktemp)"
  for v in "${PY_VERSIONS[@]}"; do
    echo "$v|Python $v" >> "$menu"
  done
  SELECTED=()
  while IFS= read -r _l; do [ -n "$_l" ] && SELECTED+=("$_l"); done < <(fzf_or_read "Select Python version(s)> " "$menu" "3.12")
  rm -f "$menu"
fi

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  warn "No versions selected, nothing to do."
  exit 0
fi

# ---------- 3. install selected versions ----------
info "Installing Python version(s): ${SELECTED[*]}"
for v in "${SELECTED[@]}"; do
  if pyenv prefix "$v" >/dev/null 2>&1; then
    ok "Python $v already installed, skipping"
  else
    info "Installing Python $v ..."
    pyenv install "$v"
    ok "Python $v installed"
  fi
done

# ---------- 4. set global default ----------
if $SET_GLOBAL; then
  DEFAULT_VER="${SELECTED[0]}"
  pyenv global "$DEFAULT_VER"
  ok "Global Python set to $DEFAULT_VER ($(python --version 2>&1))"
fi

# ---------- 3b. optional Python tooling ----------
if [[ -t 0 ]]; then
  emenu="$(mktemp)"
  echo "pipx|pipx  (install Python CLI tools in isolation)"     >> "$emenu"
  echo "poetry|Poetry  (dependency & venv manager)"            >> "$emenu"
  echo "pipenv|pipenv  (dependency & venv manager)"            >> "$emenu"
  echo "pyenv-virtualenv|pyenv-virtualenv  (pyenv plugin)"     >> "$emenu"
  ECO=()
  while IFS= read -r _l; do [ -n "$_l" ] && ECO+=("$_l"); done < <(fzf_or_read "Python tooling (Enter to skip)> " "$emenu" "")
  rm -f "$emenu"
  # guard first: bash 3.2 errors on empty-array expansion under set -u
  if [[ ${#ECO[@]} -gt 0 ]]; then
    for t in "${ECO[@]}"; do brew_install "$t"; done
    if [[ " ${ECO[*]} " == *" pyenv-virtualenv "* ]]; then
      info "Add 'eval \"\$(pyenv virtualenv-init -)\"' to ~/.zshrc to enable pyenv-virtualenv"
    fi
    ok "Python tooling done"
  fi
fi

# ---------- 5. shell rc setup ----------
cat <<'EOF'

pyenv is installed. To use it in new shells, add the following to ~/.zshrc:

  export PYENV_ROOT="$HOME/.pyenv"
  [[ -d $PYENV_ROOT/bin ]] && export PATH="$PYENV_ROOT/bin:$PATH"
  eval "$(pyenv init -)"

Switch versions with:
  pyenv global 3.12     # system-wide default
  pyenv local 3.11      # per-project (writes .python-version)
  pyenv versions        # list installed

EOF

# ---------- 6. show result ----------
ok "Installed Python versions:"
pyenv versions
info "All done 🎉"
