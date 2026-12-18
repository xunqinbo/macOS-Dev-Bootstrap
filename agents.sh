#!/usr/bin/env bash
#
# agents.sh — install AI coding agent CLIs on macOS
#
# The supported-agent list and install methods are read from this repo's agents.cfg
# (name | method | target | command per line). The in-repo cfg is the single source
# of truth.
#
# Known agents get an automated installer; the rest are reported as "manual"
# (install by hand).
#
# Compatible with macOS /bin/bash 3.2 (no associative arrays / mapfile).
#
# Usage:
#   ./agents.sh                 # interactive: pick agents from a menu
#   ./agents.sh claude codex    # install specific agents non-interactively
#   ./agents.sh all             # install every agent in the list

set -uo pipefail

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

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ---------- 1. locate the in-repo list ----------
AGENTS_CFG="$DIR/agents.cfg"
if [[ ! -f "$AGENTS_CFG" ]]; then
  echo "Missing agent list: $AGENTS_CFG" >&2
  exit 1
fi

# ---------- 2. read the in-repo agents.cfg ----------
# parallel arrays (bash 3.2 has no associative arrays): raw lines + names
AGENT_LINES=()
AGENT_ORDER=()

while IFS= read -r line; do
  [[ "$line" =~ ^[[:space:]]*# ]] && continue
  line="$(echo "$line" | xargs)"
  [[ -z "$line" ]] && continue
  AGENT_LINES+=("$line")
  AGENT_ORDER+=("${line%%|*}")
done < "$AGENTS_CFG"

# Fail on an empty list so the array stays non-empty under bash 3.2 + set -u
if [[ ${#AGENT_ORDER[@]} -eq 0 ]]; then
  echo "Empty agent list: $AGENTS_CFG" >&2
  exit 1
fi
info "Scanned agent list from $AGENTS_CFG (${#AGENT_ORDER[@]} agents)"

# Look up the full cfg line by name: name|method|target|command
agent_line() {
  local n="$1" line
  for line in "${AGENT_LINES[@]}"; do
    [ "${line%%|*}" = "$n" ] && { echo "$line"; return 0; }
  done
  return 1
}

agent_known() {
  agent_line "$1" >/dev/null
}

# ---------- 3. menu hint ----------
# Install method is read straight from the cfg line
agent_hint() {
  local line rest type target
  line="$(agent_line "$1")" || { printf "manual install"; return; }
  # split name|method|target|command — do not use case on `|` (it means OR)
  rest="${line#*|}"; type="${rest%%|*}"
  rest="${rest#*|}"; target="${rest%%|*}"
  case "$type" in
    npm)   printf "CLI (npm -g %s)" "$target" ;;
    brew)  printf "CLI (brew install %s)" "$target" ;;
    shell) printf "CLI (official install script)" ;;
    *)     printf "manual install" ;;
  esac
}

install_agent() {
  local name="$1" line rest type target cmd
  line="$(agent_line "$name")" || return 1
  # split name|method|target|command
  rest="${line#*|}"; type="${rest%%|*}"
  rest="${rest#*|}"; target="${rest%%|*}"
  cmd="${rest#*|}"
  case "$type" in
    npm)
      if ! command -v npm >/dev/null 2>&1; then warn "$name: npm not found, skipping"; return 1; fi
      if npm ls -g --depth=0 "$target" >/dev/null 2>&1; then ok "$name already installed, skipping"
      else info "Installing $name ($target) ..."; npm install -g "$target" && ok "$name installed"; fi ;;
    brew)
      if ! command -v brew >/dev/null 2>&1; then warn "$name: brew not found, skipping"; return 1; fi
      if brew list --formula "$target" >/dev/null 2>&1; then ok "$name already installed, skipping"
      else info "Installing $name ($target) ..."; brew install "$target" && ok "$name installed"; fi ;;
    shell)
      if command -v "$cmd" >/dev/null 2>&1 || [[ -x "$HOME/.local/bin/$cmd" ]]; then
        ok "$name already installed, skipping"
      else
        local script_tmp; script_tmp="$(mktemp)"
        if curl -fsSL "$target" -o "$script_tmp" && /bin/bash "$script_tmp"; then
          ok "$name installed"
        else
          warn "$name installation failed — try manually: curl -fsSL $target | bash"
        fi
        rm -f "$script_tmp"
      fi ;;
    *)
      warn "$name: no automated installer configured — install manually" ;;
  esac
}

# ---------- 4. selection ----------
SELECTED=()
for arg in "$@"; do
  case "$arg" in
    all) SELECTED=("${AGENT_ORDER[@]}") ;;
    *) SELECTED+=("$arg") ;;
  esac
done

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  menu="$(mktemp)"
  for name in "${AGENT_ORDER[@]}"; do
    printf "%s|%-10s — %s\n" "$name" "$name" "$(agent_hint "$name")" >> "$menu"
  done
  SELECTED=()
  while IFS= read -r _l; do [ -n "$_l" ] && SELECTED+=("$_l"); done < <(fzf_or_read "Select agent(s)> " "$menu" "")
  rm -f "$menu"
fi

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  warn "No agents selected, nothing to do."
  exit 0
fi

# ---------- 5. install ----------
info "Installing agent(s): ${SELECTED[*]}"
for name in "${SELECTED[@]}"; do
  if ! agent_known "$name"; then warn "Unknown agent '$name' ignored"; continue; fi
  install_agent "$name"
done

ok "agents.sh done 🎉"
