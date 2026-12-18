#!/usr/bin/env bash
#
# cpp.sh — install a C/C++ development toolchain on macOS
#
# Unlike the other language scripts, C/C++ has no single "version manager".
# This script installs a curated set of build tools, compilers, and package
# managers via Homebrew, each install skipped if already present.
#
# Components (brew package in parentheses):
#   llvm     - Clang, LLD, clang-format, clang-tidy  (llvm)
#   gcc      - GNU compiler collection (g++)          (gcc)
#   cmake    - build system generator                 (cmake)
#   ninja    - fast build executor                    (ninja)
#   ccache   - compiler cache                         (ccache)
#   conan    - C/C++ package manager                  (conan)
#   vcpkg    - C/C++ package manager (Microsoft)      (vcpkg)
#   gdb      - GNU debugger                           (gdb)
#
# Usage:
#   ./cpp.sh            # interactive: pick components from a menu
#   ./cpp.sh llvm cmake ninja   # install specific components
#   ./cpp.sh all         # install every component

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

# ---------- 1. component selection ----------
# Component names map 1:1 to their brew package names, so reuse them directly.
COMPONENTS=(llvm gcc cmake ninja ccache conan vcpkg gdb meson bazel)
DEFAULTS=(llvm cmake ninja ccache conan)

SELECTED=()
for arg in "$@"; do
  if [[ "$arg" == "all" ]]; then
    SELECTED=("${COMPONENTS[@]}")
  else
    SELECTED+=("$arg")
  fi
done

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  menu="$(mktemp)"
# bash 3.2 has no associative arrays — expose descriptions via a function
comp_desc() {
  case "$1" in
    llvm)  echo "Clang/LLD/clang-format/clang-tidy" ;;
    gcc)   echo "GNU compiler collection (g++)" ;;
    cmake) echo "build system generator" ;;
    ninja) echo "fast build executor" ;;
    ccache) echo "compiler cache" ;;
    conan) echo "C/C++ package manager" ;;
    vcpkg) echo "C/C++ package manager (Microsoft)" ;;
    gdb)   echo "GNU debugger" ;;
    meson) echo "build system (fast, user-friendly)" ;;
    bazel) echo "build system (Google)" ;;
  esac
}
  for c in "${COMPONENTS[@]}"; do
    printf "%s|%-7s — %s\n" "$c" "$c" "$(comp_desc "$c")" >> "$menu"
  done
  SELECTED=()
  while IFS= read -r _l; do [ -n "$_l" ] && SELECTED+=("$_l"); done < <(fzf_or_read "Select C/C++ component(s)> " "$menu" "${DEFAULTS[*]}")
  rm -f "$menu"
fi

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  warn "No components selected, nothing to do."
  exit 0
fi

# ---------- 2. install selected components ----------
info "Installing C/C++ component(s): ${SELECTED[*]}"
for c in "${SELECTED[@]}"; do
  brew_install "$c"
done

# ---------- 3. shell rc setup ----------
# Homebrew's llvm is keg-only (not on PATH by default); add it explicitly.
LLVM_PREFIX="/opt/homebrew/opt/llvm"
[[ "$(uname -m)" == "x86_64" ]] && LLVM_PREFIX="/usr/local/opt/llvm"

cat <<EOF

C/C++ tooling installed via Homebrew. If you installed 'llvm', add it to PATH
in ~/.zshrc so the brewed clang/clang-format are used instead of Apple Clang:

  export PATH="$LLVM_PREFIX/bin:\$PATH"

Verify:
  clang --version      # brewed clang (if llvm on PATH)
  cmake --version
  conan --version

EOF

# ---------- 4. show result ----------
ok "Installed components: ${SELECTED[*]}"
info "All done 🎉"
