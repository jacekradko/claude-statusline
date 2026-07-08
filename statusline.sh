#!/usr/bin/env zsh
# statusline.sh  (zsh)
# A Claude Code status line.
# Visual glow-up: Nerd Font icons + powerline chevrons + 256-color palette.
# Performance: the expensive git status/diff is cached to disk and refreshed in
# the background (statusline-refresh.sh), kept off the render hot path so large
# monorepos don't stall the line.
#
# Requires a Nerd Font in the terminal for the icons to render.
#
# Optional configuration (environment variables):
#   STATUSLINE_BRANCH_PREFIX  If set, this prefix is stripped from the branch
#                             name shown in the status line. e.g. "alice/" turns
#                             "alice/fix-bug" into "fix-bug". Unset = show as-is.
#   STATUSLINE_SENSOR_CMD     If set to an executable path, it's invoked
#                             fire-and-forget after each render with the four
#                             rate-limit fields as arguments (see bottom of file).
#                             Lets you feed an external usage tracker. Unset = off.

emulate -L zsh
setopt no_unset 2>/dev/null || true

input=$(cat)

# One jq call pulling every field at once (much faster than separate calls).
# Fields are joined with ASCII Unit Separator (US, \x1f) rather than tabs: tab
# is an IFS whitespace char, so `read` would collapse runs of empty fields and
# shift everything left (e.g. a blank model would pull the next value into its
# slot). US is non-whitespace, so empty fields are preserved positionally.
raw_cwd=""; model=""; used_pct=""; effort=""; five_hr=""; five_hr_reset=""; seven_day=""; seven_day_reset=""; worktree=""
IFS=$'\x1f' read -r raw_cwd model used_pct effort five_hr five_hr_reset seven_day seven_day_reset worktree <<<"$(
  print -r -- "$input" | jq -r '
    [ .workspace.current_dir // .cwd // ""
    , .model.display_name // .model.id // ""
    , ((.context_window.used_percentage | numbers | tostring) // "")
    , .effort.level // ""
    , ((.rate_limits.five_hour.used_percentage | numbers | tostring) // "")
    , ((.rate_limits.five_hour.resets_at | numbers | tostring) // "")
    , ((.rate_limits.seven_day.used_percentage | numbers | tostring) // "")
    , ((.rate_limits.seven_day.resets_at | numbers | tostring) // "")
    , .workspace.git_worktree // ""
    ] | join("\u001f")' 2>/dev/null
)"

# ── pretty cwd ───────────────────────────────────────────────────────────────
cwd="${raw_cwd/#$HOME/~}"
seg_count=${#${(s:/:)cwd}}
if (( seg_count > 4 )); then
  segs=("${(@s:/:)cwd}")
  cwd="${segs[1]}/${segs[2]}/${segs[3]}/…/${segs[-1]}"
fi

# ── git (cached, background-refreshed) ───────────────────────────────────────
branch=""
dirty=""
cached_repo=""; cached_branch=""; cached_dirty=""; cached_index_mtime=0; cached_ts=0

if [[ -n "$raw_cwd" && -d "$raw_cwd" ]]; then
  git_dir=$(git -C "$raw_cwd" rev-parse --git-dir 2>/dev/null)
  if [[ -n "$git_dir" ]]; then
    if [[ "$git_dir" = /* ]]; then
      abs_git_dir="$git_dir"
    else
      abs_git_dir="$raw_cwd/$git_dir"
    fi
    index_file="$abs_git_dir/index"
    # GNU stat first (Linux), then BSD stat (macOS). The reverse order is a
    # trap: GNU `stat -f` means --file-system and dumps a multiline block.
    index_mtime=$(stat -c %Y "$index_file" 2>/dev/null \
              || stat -f %m "$index_file" 2>/dev/null \
              || echo 0)

    cache_dir="$HOME/.claude/cache/statusline"
    mkdir -p "$cache_dir" 2>/dev/null
    cwd_hash=$(print -rn -- "$raw_cwd" | { shasum 2>/dev/null || sha1sum; } | cut -d' ' -f1)
    cache_file="$cache_dir/${cwd_hash}.cache"

    cache_hit=0
    if [[ -f "$cache_file" ]]; then
      source "$cache_file" 2>/dev/null
      if [[ "$cached_repo" == "$raw_cwd" ]]; then
        branch="$cached_branch"
        dirty="$cached_dirty"
        cache_hit=1
      fi
    fi

    now=$(date +%s)
    age=$(( now - cached_ts ))
    needs_refresh=0
    if (( cache_hit == 0 )); then
      needs_refresh=1
    elif [[ "$cached_index_mtime" != "$index_mtime" ]]; then
      needs_refresh=1
    elif (( age > 2 )); then
      needs_refresh=1
    fi

    # Cold cache: get branch synchronously so the first render isn't empty;
    # dirty will fill in on the next render via the background refresh.
    if (( cache_hit == 0 )); then
      branch=$(git -C "$raw_cwd" rev-parse --abbrev-ref HEAD 2>/dev/null)
      [[ "$branch" == "HEAD" ]] && branch=""
    fi

    if (( needs_refresh )); then
      refresh="${0:A:h}/statusline-refresh.sh"
      if [[ -x "$refresh" ]]; then
        ( "$refresh" "$raw_cwd" "$cache_file" "$index_mtime" >/dev/null 2>&1 & ) &!
      fi
    fi

    # Strip a personal branch prefix if one is configured (e.g. "alice/").
    [[ -n "${STATUSLINE_BRANCH_PREFIX:-}" ]] && branch="${branch#${STATUSLINE_BRANCH_PREFIX}}"
  fi
fi

# ── tidy model name ──────────────────────────────────────────────────────────
model="${model/Claude /}"
model="${model/ (self-moderated)/}"

# ── palette (256-color) ──────────────────────────────────────────────────────
C_CYAN=$'\e[38;5;81m'      # bright cyan
C_GREEN=$'\e[38;5;114m'    # soft green
C_YELLOW=$'\e[38;5;221m'   # warm amber
C_ORANGE=$'\e[38;5;215m'   # peach
C_RED=$'\e[38;5;203m'      # coral
C_PURPLE=$'\e[38;5;141m'   # lavender
C_PINK=$'\e[38;5;212m'     # pink
C_GREY=$'\e[38;5;245m'     # mid grey
C_DIM=$'\e[2;38;5;240m'    # dim grey
BOLD=$'\e[1m'
RST=$'\e[0m'

# Nerd Font glyphs (requires a Nerd Font).
G_SEP=$''        #
G_FOLDER=$''     #
G_BRANCH=$''     #
G_WORKTREE=$''   #
G_MODEL=$''      # microchip
G_CTX=$''        # database
G_BOLT=$''       # bolt
G_CLOCK=$''      # hourglass
G_DOT="●"

# ── danger-gradient color for a 0–100 percentage ─────────────────────────────
# Maps a percentage to a truecolor hue: green at 0% → yellow → orange → red at
# 100%, so the hotter the number the more alarming it looks. Only the hue moves
# (fixed S=0.68, L=0.58 → constant chroma c and offset m); result lands in $_hue.
# Truecolor (SGR 38;2;r;g;b) is used here; the threshold segments above stay on
# the 256-color palette. Both render fine in Warp and other modern terminals.
_hue=""
hue_for_pct() {
  local -i p=$1
  (( p < 0 )) && p=0
  (( p > 100 )) && p=100
  local -F h x r g b
  local -F c=0.5712 m=0.2944        # chroma + lightness offset for S=0.68 L=0.58
  h=$(( 120.0 - 1.2 * p ))          # 120°=green at 0%, 0°=red at 100%
  if (( h < 60 )); then             # red→yellow sector: (c, x, 0)
    x=$(( c * (h / 60.0) ));        r=$c; g=$x; b=0.0
  else                              # yellow→green sector: (x, c, 0)
    x=$(( c * (2.0 - h / 60.0) ));  r=$x; g=$c; b=0.0
  fi
  local -i R=$(( (r + m) * 255 + 0.5 ))
  local -i G=$(( (g + m) * 255 + 0.5 ))
  local -i B=$(( (b + m) * 255 + 0.5 ))
  _hue=$'\e['"38;2;${R};${G};${B}m"
}

# ── compose segments ─────────────────────────────────────────────────────────
parts=()

parts+=("${C_CYAN}${BOLD}${G_FOLDER}${RST} ${C_CYAN}${cwd}${RST}")

if [[ -n "$branch" ]]; then
  if [[ -n "$dirty" ]]; then
    bc="$C_YELLOW"
    ds=" ${C_RED}${G_DOT}${RST}"
  else
    bc="$C_GREEN"
    ds=""
  fi
  bseg="${bc}${G_BRANCH}${RST} ${bc}${branch}${RST}${ds}"
  if [[ -n "$worktree" ]]; then
    bseg="${bseg} ${C_DIM}${G_WORKTREE}${RST}"
  fi
  parts+=("$bseg")
fi

if [[ -n "$model" ]]; then
  parts+=("${C_PURPLE}${G_MODEL}${RST} ${C_GREY}${model}${RST}")
fi

if [[ -n "$used_pct" ]]; then
  ui=${${used_pct%%.*}:-0}
  hue_for_pct $ui; col=$_hue
  parts+=("${col}${G_CTX} ${ui}%${RST}")
fi

if [[ -n "$effort" ]]; then
  case "$effort" in
    low)    label="low";    col="$C_DIM"   ;;
    medium) label="med";    col="$C_GREY"  ;;
    high)   label="high";   col="$C_YELLOW";;
    xhigh)  label="xhigh";  col="$C_PINK"  ;;
    max)    label="max";    col="$C_RED"   ;;
    *)      label="$effort";col="$C_DIM"   ;;
  esac
  parts+=("${col}${G_BOLT} ${label}${RST}")
fi

if [[ -n "$five_hr" ]]; then
  fi5=${${five_hr%%.*}:-0}
  hue_for_pct $fi5; col=$_hue

  # Time left until the window resets (resets_at is Unix epoch seconds).
  time_suffix=""
  if [[ -n "$five_hr_reset" ]]; then
    now=$(date +%s)
    rem=$(( five_hr_reset - now ))
    if (( rem > 0 )); then
      rh=$(( rem / 3600 ))
      rm=$(( (rem % 3600) / 60 ))
      if (( rh > 0 )); then
        rem_str=$(printf '%dh%02dm' "$rh" "$rm")
      else
        rem_str="${rm}m"
      fi
      time_suffix=" ${C_DIM}·${RST} ${col}${rem_str}${RST}"
    fi
  fi

  parts+=("${col}${G_CLOCK} 5h ${fi5}%${RST}${time_suffix}")
fi

if [[ -n "$seven_day" ]]; then
  d7=${${seven_day%%.*}:-0}
  hue_for_pct $d7; col=$_hue

  # Weekly window reset can be days out; show days+hours.
  time7=""
  if [[ -n "$seven_day_reset" ]]; then
    now=$(date +%s)
    rem=$(( seven_day_reset - now ))
    if (( rem > 0 )); then
      dd=$(( rem / 86400 ))
      rh=$(( (rem % 86400) / 3600 ))
      if (( dd > 0 )); then
        rem_str=$(printf '%dd%dh' "$dd" "$rh")
      else
        rem_str=$(printf '%dh' "$rh")
      fi
      time7=" ${C_DIM}·${RST} ${col}${rem_str}${RST}"
    fi
  fi

  parts+=("${col}${G_CLOCK} 7d ${d7}%${RST}${time7}")
fi

sep=" ${C_DIM}${G_SEP}${RST} "
out=""
for p in "${parts[@]}"; do
  if [[ -z "$out" ]]; then
    out="$p"
  else
    out+="${sep}${p}"
  fi
done
print -rn -- "$out"

# ── optional sensor hook (fire-and-forget; runs after the line is printed) ───
# If $STATUSLINE_SENSOR_CMD points to an executable, it's invoked with the four
# rate-limit fields (5h used%, 5h reset epoch, 7d used%, 7d reset epoch) so you
# can feed an external usage tracker. No-ops if unset or not executable. Forked
# and disowned so it never adds to render latency.
sensor="${STATUSLINE_SENSOR_CMD:-}"
if [[ -n "$sensor" && -x "$sensor" ]]; then
  ( "$sensor" "$five_hr" "$five_hr_reset" "$seven_day" "$seven_day_reset" >/dev/null 2>&1 & ) &!
fi
