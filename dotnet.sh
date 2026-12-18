#!/usr/bin/env bash
#
# dotnet.sh — install one or more .NET SDKs on macOS
#
# Uses Microsoft's official `dotnet-install.sh`, which installs SDKs
# side-by-side into ~/.dotnet. Switching between versions is done with a
# project-level `global.json` (the official .NET mechanism) — see the notes
# at the bottom. There is no jenv/pyenv-style global switcher for .NET;
# if you prefer one, use the `asdf` + `asdf-dotnet` plugin instead.
#
# Version bands offered: 6.0 (LTS) 7.0 (STS) 8.0 (LTS) 9.0 (STS) 10.0 (LTS)
#
# Usage:
#   ./dotnet.sh            # interactive: pick version bands from a menu
#   ./dotnet.sh 8.0 9.0    # install specific bands non-interactively
#   ./dotnet.sh all        # install every band in the list
#   ./dotnet.sh 8.0 --no-rc  # (rc flag reserved; install stays the same)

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

# ---------- 1. prepare dotnet-install.sh + install dir ----------
DOTNET_ROOT="${DOTNET_ROOT:-$HOME/.dotnet}"
export DOTNET_ROOT
export PATH="$DOTNET_ROOT:$PATH"

INSTALLER="/tmp/dotnet-install.sh"
info "Downloading Microsoft's dotnet-install.sh ..."
curl -fsSL https://dot.net/v1/dotnet-install.sh -o "$INSTALLER"
chmod +x "$INSTALLER"
ok "Installer ready at $INSTALLER"

# ---------- 2. version selection ----------
# LTS bands: 6.0, 8.0, 10.0   |   STS bands: 7.0, 9.0
DOTNET_BANDS=(6.0 7.0 8.0 9.0 10.0)
SELECTED=()

for arg in "$@"; do
  case "$arg" in
    --no-rc) : ;;   # accepted for symmetry; no effect on install
    all) SELECTED=("${DOTNET_BANDS[@]}") ;;
    *) SELECTED+=("$arg") ;;
  esac
done

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  menu="$(mktemp)"
  for v in "${DOTNET_BANDS[@]}"; do
    case "$v" in
      6.0|8.0|10.0) tag="LTS" ;;
      *) tag="STS" ;;
    esac
    echo "$v|.NET $v  ($tag)" >> "$menu"
  done
  SELECTED=()
  while IFS= read -r _l; do [ -n "$_l" ] && SELECTED+=("$_l"); done < <(fzf_or_read "Select .NET band(s)> " "$menu" "8.0")
  rm -f "$menu"
fi

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  warn "No bands selected, nothing to do."
  exit 0
fi

# ---------- 3. install selected bands ----------
info "Installing .NET SDK band(s): ${SELECTED[*]}"
for band in "${SELECTED[@]}"; do
  # already installed? "dotnet --list-sdks" shows lines like "8.0.100 [...]"
  if dotnet --list-sdks 2>/dev/null | grep -q "^${band}\."; then
    ok ".NET $band already installed, skipping"
  else
    info "Installing .NET $band SDK (latest patch) ..."
    "$INSTALLER" --channel "$band" --install-dir "$DOTNET_ROOT"
    ok ".NET $band installed"
  fi
done

# ---------- 3b. optional .NET global tools ----------
if [[ -t 0 ]]; then
  emenu="$(mktemp)"
  echo "dotnet-ef|Entity Framework Core tools" >> "$emenu"
  echo "csharpier|C# code formatter"           >> "$emenu"
  ECO=()
  while IFS= read -r _l; do [ -n "$_l" ] && ECO+=("$_l"); done < <(fzf_or_read ".NET global tools (Enter to skip)> " "$emenu" "")
  rm -f "$emenu"
  # guard first: bash 3.2 errors on empty-array expansion under set -u
  if [[ ${#ECO[@]} -gt 0 ]]; then
    for t in "${ECO[@]}"; do
      if dotnet tool list --global 2>/dev/null | grep -q "$t"; then
        ok "$t already installed, skipping"
      else
        info "Installing dotnet tool $t ..."
        dotnet tool install --global "$t"
        ok "$t installed"
      fi
    done
    ok ".NET global tools done"
  fi
fi

# ---------- 4. shell rc setup ----------
cat <<'EOF'

.NET is installed to ~/.dotnet. To use it in new shells, add to ~/.zshrc:

  export DOTNET_ROOT="$HOME/.dotnet"
  export PATH="$DOTNET_ROOT:$PATH"

Switch SDK per project with a global.json in the project root:

  {
    "sdk": { "version": "8.0.100", "rollForward": "latestFeature" }
  }

Useful commands:
  dotnet --list-sdks     # show installed SDKs
  dotnet --version       # show the active SDK

EOF

# ---------- 5. show result ----------
ok "Installed .NET SDKs:"
dotnet --list-sdks
info "All done 🎉"
