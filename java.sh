#!/usr/bin/env bash
#
# java.sh — install one or more Java LTS JDKs on macOS
#
# Installs Eclipse Temurin (Adoptium) JDKs via Homebrew casks and optionally
# sets up `jenv` so you can switch between versions.
#
# Supported LTS versions: 8, 11, 17, 21, 25
#
# Usage:
#   ./java.sh              # interactive: pick versions from a menu
#   ./java.sh 8 11 17      # install specific versions non-interactively
#   ./java.sh all          # install every LTS version
#   ./java.sh 21 --no-jenv # install 21 without jenv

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

# ---------- install helpers (skip if already installed) ----------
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

if ! command -v brew >/dev/null 2>&1; then
  echo "Homebrew is required. Please run bootstrap.sh first." >&2
  exit 1
fi

# ---------- 1. LTS version -> cask mapping ----------
# Java 25 is the current latest LTS, provided by the plain `temurin` cask.
# (function form keeps the script compatible with macOS /bin/bash 3.2,
#  which lacks associative arrays)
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

# ---------- 2. parse arguments ----------
USE_JENV=true
 SELECTED=()
for arg in "$@"; do
  case "$arg" in
    --no-jenv) USE_JENV=false ;;
    all) SELECTED=("${LTS_VERSIONS[@]}") ;;
    *) SELECTED+=("$arg") ;;
  esac
done

# ---------- 3. interactive (fzf) selection when no versions given ----------
if [[ ${#SELECTED[@]} -eq 0 ]]; then
  menu="$(mktemp)"
  for v in "${LTS_VERSIONS[@]}"; do
    echo "$v|Java $v  (cask: $(jdk_cask "$v"))" >> "$menu"
  done
  SELECTED=()
  while IFS= read -r _l; do [ -n "$_l" ] && SELECTED+=("$_l"); done < <(fzf_or_read "Select Java version(s)> " "$menu" "21")
  rm -f "$menu"
fi

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  warn "No versions selected, nothing to do."
  exit 0
fi

# ---------- 4. install selected JDKs ----------
info "Installing Java LTS version(s): ${SELECTED[*]}"
for v in "${SELECTED[@]}"; do
  cask="${JDK_CASK[$v]:-}"
  if [[ -z "$cask" ]]; then
    warn "No cask mapping for version '$v', skipping"
    continue
  fi
  brew_cask_install "$cask"
done

# ---------- 5. optional jenv setup ----------
if $USE_JENV; then
  brew_install jenv

  # register every installed Temurin JDK with jenv
  info "Registering installed JDKs with jenv ..."
  for dir in /Library/Java/JavaVirtualMachines/temurin-*.jdk; do
    [ -e "$dir" ] || continue
    jenv add "$dir/Contents/Home" 2>/dev/null || true
  done

  cat <<'EOF'

jenv is installed. To use it, add the following to your shell rc file
(~/.zshrc) and restart your terminal:

  export PATH="$HOME/.jenv/bin:$PATH"
  eval "$(jenv init -)"

Then switch versions with:
  jenv global 21        # system-wide default
  jenv local 17         # per-project
  jenv versions         # list installed

EOF
fi

# ---------- 5b. optional Java build tools ----------
if [[ -t 0 ]]; then
  emenu="$(mktemp)"
  echo "maven|Maven  (build automation)"        >> "$emenu"
  echo "gradle|Gradle  (build automation)"      >> "$emenu"
  echo "sbt|sbt  (Scala build tool)"            >> "$emenu"
  ECO=()
  while IFS= read -r _l; do [ -n "$_l" ] && ECO+=("$_l"); done < <(fzf_or_read "Java build tools (Enter to skip)> " "$emenu" "")
  rm -f "$emenu"
  # guard first: bash 3.2 errors on empty-array expansion under set -u
  if [[ ${#ECO[@]} -gt 0 ]]; then
    for t in "${ECO[@]}"; do brew_install "$t"; done
    ok "Java build tools done"
  fi
fi

# ---------- 6. show result ----------
ok "Installed JDKs:"
/usr/libexec/java_home -V 2>&1 | grep -i temurin || true
info "All done 🎉"
