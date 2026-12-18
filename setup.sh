#!/usr/bin/env bash
#
# setup.sh — master bootstrap menu for a macOS developer machine
#
# Presents an fzf multi-select menu of all the per-tool scripts. `bootstrap.sh`
# is mandatory and always runs (auto-added even if left unselected). Every other
# script is optional and can be multi-selected. With no fzf available, falls back
# to a plain typed prompt.
#
# Usage:
#   ./setup.sh            # interactive menu
#   ./setup.sh java python go   # run bootstrap + the named scripts (no menu)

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

# ---------- locate this script's directory ----------
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$DIR"

# ---------- script catalog ----------
MANDATORY="bootstrap.sh"
ALL_SCRIPTS=(bootstrap.sh java.sh python.sh dotnet.sh go.sh rust.sh ruby.sh node.sh cpp.sh agents.sh)

menu="$(mktemp)"
printf "bootstrap.sh|%s  (MANDATORY)\n" "Base"                                      >> "$menu"
printf "java.sh|%s\n"   "Java 8/11/17/21/25 (jenv + Temurin)"                >> "$menu"
printf "python.sh|%s\n" "Python 3.9-3.13 (pyenv)"                            >> "$menu"
printf "dotnet.sh|%s\n" ".NET 6/7/8/9/10 (dotnet-install.sh)"                >> "$menu"
printf "go.sh|%s\n"     "Go 1.21-1.24"                                       >> "$menu"
printf "rust.sh|%s\n"   "Rust stable/beta/nightly (rustup)"                  >> "$menu"
printf "ruby.sh|%s\n"   "Ruby 3.1-3.4 (rbenv)"                               >> "$menu"
printf "node.sh|%s\n"   "Node 18/20/22 (nvm) + yarn/pnpm"                    >> "$menu"
printf "cpp.sh|%s\n"    "C/C++ toolchain (llvm/cmake/ninja/ccache/conan/..)" >> "$menu"
printf "agents.sh|%s\n" "AI agents (claude/codex/opencode/.. ) from agents.cfg" >> "$menu"

SELECTED=()

# ---------- CLI args: skip the menu ----------
if [[ $# -gt 0 ]]; then
  for arg in "$@"; do
    if [[ " ${ALL_SCRIPTS[*]} " == *" $arg "* ]]; then
      SELECTED+=("$arg")
    else
      warn "Unknown script '$arg' ignored"
    fi
  done
else
  # ---------- interactive (fzf) menu ----------
  if command -v fzf >/dev/null 2>&1; then
    SELECTED=()
    while IFS= read -r _l; do [ -n "$_l" ] && SELECTED+=("$_l"); done < <(fzf --multi \
        --prompt="Select scripts> " \
        --delimiter='|' --with-nth=2 \
        --bind='ctrl-a:select-all' \
        < "$menu" | cut -d'|' -f1)
  else
    echo "  (fzf not found — type space-separated script names, or 'a' for all)" >/dev/tty
    sed 's/|/  /' "$menu" >/dev/tty
    read -r -p "Select scripts> " REPLY </dev/tty
    if [[ "$REPLY" == a || "$REPLY" == all ]]; then
      SELECTED=("${ALL_SCRIPTS[@]}")
    else
      for tok in $REPLY; do
        if grep -q "^${tok}|" "$menu"; then
          SELECTED+=("$tok")
        else
          warn "Unknown '$tok' ignored" >/dev/tty
        fi
      done
    fi
  fi
fi
rm -f "$menu"

# ---------- force the mandatory script ----------
# Selecting nothing is a normal path (Esc in fzf), but bash 3.2 errors on
# empty-array expansion under set -u, so handle the empty case separately
# instead of expanding SELECTED.
if [[ ${#SELECTED[@]} -eq 0 ]]; then
  SELECTED=("$MANDATORY")
  info "$MANDATORY is mandatory — added automatically"
elif [[ " ${SELECTED[*]} " != *" $MANDATORY "* ]]; then
  SELECTED=("$MANDATORY" "${SELECTED[@]}")
  info "$MANDATORY is mandatory — added automatically"
fi

# ---------- run selected scripts in order ----------
ok "Will run: ${SELECTED[*]}"
echo
for s in "${SELECTED[@]}"; do
  if [[ -f "$s" ]]; then
    info "===== Running $s ====="
    bash "$s"
    echo
  else
    warn "$s not found, skipping"
  fi
done

ok "setup complete 🎉"
