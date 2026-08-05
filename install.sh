#!/bin/sh
# install.sh
# Installs the status line: puts both scripts in your Claude Code config dir and
# wires the statusLine block into settings.json without disturbing your other keys.
#
# Run it from a clone, or straight from the network:
#   ./install.sh
#   curl -fsSL https://raw.githubusercontent.com/jacekradko/claude-statusline/main/install.sh | sh
#
# POSIX sh on purpose: the status line itself is zsh, but the installer has to run
# under whatever `curl | sh` hands it.
#
# Environment:
#   CLAUDE_DIR   install target (default: ~/.claude)
#   RAW_BASE     where to fetch the scripts when not run from a clone

set -eu

CLAUDE_DIR="${CLAUDE_DIR:-$HOME/.claude}"
RAW_BASE="${RAW_BASE:-https://raw.githubusercontent.com/jacekradko/claude-statusline/main}"
SCRIPTS="statusline.sh statusline-refresh.sh"

say()  { printf '%s\n' "$*"; }
warn() { printf '  warning: %s\n' "$*" >&2; }
die()  { printf '  error: %s\n' "$*" >&2; exit 1; }

say "claude-statusline"
say ""

# --- requirements -----------------------------------------------------------
# zsh and jq are hard requirements: the status line is zsh and parses its input
# with jq on every render. git is optional, the branch segment just disappears.
command -v zsh >/dev/null 2>&1 || die "zsh is required (the scripts use zsh-only features)."
command -v jq  >/dev/null 2>&1 || die "jq is required. Install it: brew install jq / apt install jq"
command -v git >/dev/null 2>&1 || warn "git not found. The branch segment will be omitted."

# --- locate the scripts -----------------------------------------------------
# Run from a clone, copy the siblings. Piped from curl, there is no script dir,
# so fetch them instead. They must land in the same directory either way:
# statusline.sh resolves its refresher as a sibling of its own resolved path.
src_dir=""
case "${0:-}" in
  */*) candidate=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd) || candidate=""
       [ -n "$candidate" ] && [ -f "$candidate/statusline.sh" ] && src_dir="$candidate" ;;
esac

mkdir -p "$CLAUDE_DIR"

if [ -n "$src_dir" ]; then
  say "  source: $src_dir"
  for f in $SCRIPTS; do
    [ -f "$src_dir/$f" ] || die "missing $f in $src_dir"
    cp "$src_dir/$f" "$CLAUDE_DIR/$f"
  done
else
  command -v curl >/dev/null 2>&1 || die "curl is required to install without a clone."
  say "  source: $RAW_BASE"
  tmp=$(mktemp -d) || die "could not create a temp directory"
  trap 'rm -rf "$tmp"' EXIT INT TERM HUP
  for f in $SCRIPTS; do
    curl -fsSL "$RAW_BASE/$f" -o "$tmp/$f" || die "could not download $f"
    [ -s "$tmp/$f" ] || die "$f downloaded empty"
  done
  # Both files are known-good before either is moved into place, so a failed
  # download can't leave a half-installed pair behind.
  for f in $SCRIPTS; do
    mv "$tmp/$f" "$CLAUDE_DIR/$f"
  done
fi

for f in $SCRIPTS; do
  chmod +x "$CLAUDE_DIR/$f"
done
say "  installed: $CLAUDE_DIR/statusline.sh"
say "  installed: $CLAUDE_DIR/statusline-refresh.sh"

# --- wire settings.json -----------------------------------------------------
settings="$CLAUDE_DIR/settings.json"
command="zsh $CLAUDE_DIR/statusline.sh"

if [ -f "$settings" ]; then
  jq -e . "$settings" >/dev/null 2>&1 || die "$settings is not valid JSON. Fix or move it, then re-run."
  backup="$settings.backup.$(date +%Y%m%d%H%M%S)"
  cp "$settings" "$backup"
  say "  backed up: $backup"
  previous=$(jq -r '.statusLine.command // empty' "$settings")
  if [ -n "$previous" ] && [ "$previous" != "$command" ]; then
    warn "replacing an existing statusLine command: $previous"
  fi
else
  printf '{}\n' > "$settings"
fi

# Merge, never overwrite: every other key in settings.json is carried through.
tmp_settings=$(mktemp "$CLAUDE_DIR/.settings.json.XXXXXX") || die "could not write to $CLAUDE_DIR"
jq --arg cmd "$command" \
   '.statusLine = {type: "command", command: $cmd, refreshInterval: 30}' \
   "$settings" > "$tmp_settings"
mv -f "$tmp_settings" "$settings"
say "  configured: $settings"

# --- Nerd Font --------------------------------------------------------------
# Best effort only. fc-list is common on Linux and absent on stock macOS, so a
# miss here means "could not tell", not "not installed".
if command -v fc-list >/dev/null 2>&1; then
  fc-list 2>/dev/null | grep -qi "nerd" || warn "no Nerd Font detected. The icons will render as tofu boxes."
fi

say ""
say "Done. Restart Claude Code, or run /statusline."
say ""
say "The icons need a Nerd Font selected in your terminal (nerdfonts.com),"
say "and the usage gradient needs a truecolor terminal."
