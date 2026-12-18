#!/usr/bin/env bash
#
# go.sh — install one or more Go toolchains on macOS
#
# Self-contained: downloads official Go tarballs into ~/.go/versions/goX.Y.Z
# and maintains a ~/.go/current symlink as the active toolchain (no external
# version manager needed). To switch later, re-run or change the symlink.
#
# Version bands offered: 1.21 1.22 1.23 1.24 (latest patch auto-resolved)
#
# Usage:
#   ./go.sh            # interactive: pick version bands from a menu
#   ./go.sh 1.22 1.23  # install specific bands non-interactively
#   ./go.sh all        # install every band in the list
#   ./go.sh 1.23 --no-global  # install 1.23 without setting it active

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

case "$(uname -m)" in
  arm64)  GOARCH=arm64 ;;
  x86_64) GOARCH=amd64 ;;
  *) echo "Unsupported architecture: $(uname -m)" >&2; exit 1 ;;
esac

GO_ROOT="$HOME/.go"
VERSIONS_DIR="$GO_ROOT/versions"
mkdir -p "$VERSIONS_DIR"

# ---------- 1. resolve latest patch for each minor band ----------
info "Fetching Go release list ..."
# include=all is required: without it the endpoint only returns the two newest
# releases (currently 1.25/1.26), so every band below resolves to an empty
# string and nothing gets installed.
GO_JSON="$(curl -fsSL 'https://go.dev/dl/?mode=json&include=all')"

resolve_version() {
  local minor="$1"
  echo "$GO_JSON" \
    | grep -oE "\"version\": \"go${minor}\.[0-9]+\"" \
    | grep -oE "go${minor}\.[0-9]+" \
    | sort -V | tail -n1
}

# ---------- 2. version selection ----------
GO_BANDS=(1.21 1.22 1.23 1.24)
SET_GLOBAL=true
SELECTED=()

for arg in "$@"; do
  case "$arg" in
    --no-global) SET_GLOBAL=false ;;
    all) SELECTED=("${GO_BANDS[@]}") ;;
    *) SELECTED+=("$arg") ;;
  esac
done

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  menu="$(mktemp)"
  for v in "${GO_BANDS[@]}"; do
    echo "$v|Go $v  (latest patch)" >> "$menu"
  done
  SELECTED=()
  while IFS= read -r _l; do [ -n "$_l" ] && SELECTED+=("$_l"); done < <(fzf_or_read "Select Go band(s)> " "$menu" "1.23")
  rm -f "$menu"
fi

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  warn "No bands selected, nothing to do."
  exit 0
fi

# ---------- 3. install selected bands ----------
info "Installing Go band(s): ${SELECTED[*]}"
RESOLVED=()
for band in "${SELECTED[@]}"; do
  ver="$(resolve_version "$band")"
  if [[ -z "$ver" ]]; then
    warn "Could not resolve a version for Go $band, skipping"
    continue
  fi
  RESOLVED+=("$ver")
  target="$VERSIONS_DIR/$ver"
  if [[ -x "$target/bin/go" ]]; then
    ok "$ver already installed, skipping"
    continue
  fi
  info "Installing $ver (darwin/$GOARCH) ..."
  url="https://go.dev/dl/${ver}.darwin-${GOARCH}.tar.gz"
  tmp="$(mktemp -d)"
  curl -fsSL "$url" -o "$tmp/go.tgz"
  mkdir -p "$target"
  tar -C "$target" --strip-components=1 -xzf "$tmp/go.tgz"
  rm -rf "$tmp"
  ok "$ver installed"
done

if [[ ${#RESOLVED[@]} -eq 0 ]]; then
  warn "Nothing installed."
  exit 0
fi

# ---------- 4. set active toolchain ----------
if $SET_GLOBAL; then
  ACTIVE="${RESOLVED[0]}"
  ln -sfn "$VERSIONS_DIR/$ACTIVE" "$GO_ROOT/current"
  export PATH="$GO_ROOT/current/bin:$PATH"
  ok "Active Go set to $ACTIVE ($("$GO_ROOT/current/bin/go" version))"
fi

# ---------- 3b. optional Go tooling ----------
if [[ -t 0 ]]; then
  emenu="$(mktemp)"
  echo "golangci-lint|golangci-lint  (linter aggregator)" >> "$emenu"
  echo "dlv|Delve  (debugger)"                              >> "$emenu"
  echo "air|air  (live reload)"                             >> "$emenu"
  ECO=()
  while IFS= read -r _l; do [ -n "$_l" ] && ECO+=("$_l"); done < <(fzf_or_read "Go tooling (Enter to skip)> " "$emenu" "")
  rm -f "$emenu"
  # guard first: bash 3.2 errors on empty-array expansion under set -u
  if [[ ${#ECO[@]} -gt 0 ]]; then
    for t in "${ECO[@]}"; do
      if brew list --formula "$t" >/dev/null 2>&1; then
        ok "$t already installed, skipping"
      else
        brew install "$t"; ok "$t installed"
      fi
    done
    ok "Go tooling done"
  fi
fi

# ---------- 5. shell rc setup ----------
cat <<'EOF'

Go is installed under ~/.go. To use it in new shells, add to ~/.zshrc:

  export GOROOT="$HOME/.go/current"
  export PATH="$GOROOT/bin:$PATH"
  export GOPATH="$HOME/go"

Switch the active toolchain:
  ln -sfn ~/.go/versions/go1.23.5 ~/.go/current   # then reopen terminal
  go version

EOF

# ---------- 6. show result ----------
ok "Installed Go toolchains:"
ls "$VERSIONS_DIR"
info "All done 🎉"
