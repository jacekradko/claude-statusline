#!/usr/bin/env zsh
# statusline-refresh.sh  (zsh)
# Background refresher for the statusline cache. Called fire-and-forget by
# statusline.sh when its cache is stale or missing. Output is discarded.

emulate -L zsh

repo="$1"
cache_file="$2"
index_mtime="$3"

[[ -z "$repo" || -z "$cache_file" || ! -d "$repo" ]] && exit 0

# Single-flight lock: skip if another refresh for this cache is already running.
# The lock is self-healing. A refresh killed before its EXIT trap fires (SIGKILL,
# SIGHUP, system sleep, power loss) would otherwise leave an orphaned lock that
# blocks every future refresh forever, freezing the cached branch. So reclaim any
# lock older than a refresh could plausibly take before claiming our own.
lock="${cache_file}.lock"
# GNU stat first (Linux), then BSD (macOS); GNU `stat -f` means --file-system.
lock_mtime=$(stat -c %Y "$lock" 2>/dev/null || stat -f %m "$lock" 2>/dev/null || echo 0)
if (( lock_mtime > 0 )) && (( $(date +%s) - lock_mtime > 30 )); then
  rm -f "$lock"
fi
if ! ( set -o noclobber; : > "$lock" ) 2>/dev/null; then
  exit 0
fi
trap 'rm -f "$lock"' EXIT INT TERM HUP

branch=$(git -C "$repo" rev-parse --abbrev-ref HEAD 2>/dev/null)
[[ "$branch" == "HEAD" ]] && branch=""

dirty=""
if [[ -n "$branch" ]]; then
  if ! git -C "$repo" diff --quiet 2>/dev/null \
     || ! git -C "$repo" diff --cached --quiet 2>/dev/null; then
    dirty=1
  fi
fi

now=$(date +%s)
tmp=$(mktemp "${cache_file}.XXXXXX") || exit 0
{
  print -r -- "cached_repo=${(qqq)repo}"
  print -r -- "cached_branch=${(qqq)branch}"
  print -r -- "cached_dirty=${(qqq)dirty}"
  print -r -- "cached_index_mtime=$index_mtime"
  print -r -- "cached_ts=$now"
} > "$tmp"
mv -f "$tmp" "$cache_file"
