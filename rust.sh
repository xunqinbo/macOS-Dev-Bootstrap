#!/usr/bin/env bash
#
# rust.sh — install Rust via rustup on macOS
#
# rustup is the official Rust toolchain manager (the Rust equivalent of
# jenv/pyenv). It installs side-by-side toolchains and lets you switch with
# `rustup default` / `rustup override`.
#
# Toolchains offered: stable beta nightly (plus any pinned version as arg,
# e.g. ./rust.sh 1.85.0)
#
# Usage:
#   ./rust.sh                 # interactive: pick toolchains from a menu
#   ./rust.sh stable nightly  # install specific toolchains non-interactively
#   ./rust.sh all             # install stable + beta + nightly
#   ./rust.sh stable --no-default  # install without setting the default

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

# ---------- 1. install rustup (if missing) ----------
export PATH="$HOME/.cargo/bin:$PATH"
if command -v rustup >/dev/null 2>&1; then
  ok "rustup already installed: $(rustup --version)"
else
  info "Installing rustup ..."
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs \
    | sh -s -- -y --no-modify-path
  ok "rustup installed"
fi
export PATH="$HOME/.cargo/bin:$PATH"

# ---------- 2. toolchain selection ----------
RUST_CHANNELS=(stable beta nightly)
SET_DEFAULT=true
SELECTED=()

for arg in "$@"; do
  case "$arg" in
    --no-default) SET_DEFAULT=false ;;
    all) SELECTED=("${RUST_CHANNELS[@]}") ;;
    *) SELECTED+=("$arg") ;;
  esac
done

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  menu="$(mktemp)"
  for v in "${RUST_CHANNELS[@]}"; do
    echo "$v|Rust $v" >> "$menu"
  done
  echo "  (tip: pass a pinned version as an argument, e.g. ./rust.sh 1.85.0)" >/dev/tty
  SELECTED=()
  while IFS= read -r _l; do [ -n "$_l" ] && SELECTED+=("$_l"); done < <(fzf_or_read "Select Rust toolchain(s)> " "$menu" "stable")
  rm -f "$menu"
fi

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  warn "No toolchains selected, nothing to do."
  exit 0
fi

# ---------- 3. install selected toolchains ----------
info "Installing Rust toolchain(s): ${SELECTED[*]}"
for tc in "${SELECTED[@]}"; do
  if rustup toolchain list 2>/dev/null | grep -q "$tc"; then
    ok "Rust $tc already installed, skipping"
  else
    info "Installing Rust $tc ..."
    rustup toolchain install "$tc"
    ok "Rust $tc installed"
  fi
done

# ---------- 3b. optional Rust tooling ----------
if [[ -t 0 ]]; then
  emenu="$(mktemp)"
  echo "rustfmt|rustfmt  (formatter, rustup component)"    >> "$emenu"
  echo "clippy|clippy  (linter, rustup component)"         >> "$emenu"
  echo "cargo-watch|cargo-watch  (rebuild on change)"      >> "$emenu"
  echo "cargo-nextest|cargo-nextest  (test runner)"        >> "$emenu"
  echo "cargo-edit|cargo-edit  (cargo add/rm)"             >> "$emenu"
  ECO=()
  while IFS= read -r _l; do [ -n "$_l" ] && ECO+=("$_l"); done < <(fzf_or_read "Rust tooling (Enter to skip)> " "$emenu" "")
  rm -f "$emenu"
  # guard first: bash 3.2 errors on empty-array expansion under set -u
  if [[ ${#ECO[@]} -gt 0 ]]; then
    for t in "${ECO[@]}"; do
      case "$t" in
        rustfmt|clippy) rustup component add "$t" ;;
        *) if brew list --formula "$t" >/dev/null 2>&1; then
             ok "$t already installed, skipping"
           else
             brew install "$t"
           fi ;;
      esac
      ok "$t ready"
    done
    ok "Rust tooling done"
  fi
fi

# ---------- 4. set default toolchain ----------
if $SET_DEFAULT; then
  DEFAULT_TC="${SELECTED[0]}"
  rustup default "$DEFAULT_TC"
  ok "Default toolchain set to $DEFAULT_TC ($(rustc --version))"
fi

# ---------- 5. shell rc setup ----------
cat <<'EOF'

Rust is installed under ~/.cargo. To use it in new shells, add to ~/.zshrc:

  export PATH="$HOME/.cargo/bin:$PATH"

Switch toolchains with:
  rustup default stable        # system-wide default
  rustup override set nightly  # per-directory (writes rust-toolchain file)
  rustup toolchain list        # list installed

EOF

# ---------- 6. show result ----------
ok "Installed Rust toolchains:"
rustup toolchain list
info "All done 🎉"
