#!/usr/bin/env bash
# Claude Code status line — inspired by the avit oh-my-zsh theme

input=$(cat)

cwd=$(echo "$input" | jq -r '.workspace.current_dir // .cwd // ""')
model=$(echo "$input" | jq -r '.model.display_name // ""')
context_used=$(echo "$input" | jq -r '.context_window.used_percentage // empty')
cost=$(echo "$input" | jq -r '.cost.total_cost_usd // empty')
limit_5h=$(echo "$input" | jq -r '.rate_limits.five_hour.used_percentage // empty')
limit_7d=$(echo "$input" | jq -r '.rate_limits.seven_day.used_percentage // empty')

# Shorten cwd to last 3 path components (mirrors avit's %3~)
short_dir=$(echo "$cwd" | awk -F'/' '{
  n=NF; if (n<=3) { print $0 } else { print $(n-2)"/"$(n-1)"/"$n }
}')
# Replace $HOME prefix with ~
home="$HOME"
short_dir="${short_dir/#$home/\~}"

# Git branch (skip optional locks to avoid blocking)
git_branch=""
if git_branch_raw=$(git -C "$cwd" --no-optional-locks symbolic-ref --short HEAD 2>/dev/null); then
  git_branch="$git_branch_raw"
fi

ctx_label=""
[ -n "$context_used" ] && ctx_label="$(printf '%.0f%%' "$context_used")"
cost_label=""
[ -n "$cost" ] && cost_label="$(printf '$%.2f' "$cost")"
limits_label=""
if [ -n "$limit_5h" ] && [ -n "$limit_7d" ]; then
  limits_label="$(printf '5h %.0f%% · 7d %.0f%%' "$limit_5h" "$limit_7d")"
fi

# Build output
parts=()
parts+=("$(printf '\033[1;34m%s\033[0m' "$short_dir")")

if [ -n "$git_branch" ]; then
  parts+=("$(printf '\033[0;32m%s\033[0m' "$git_branch")")
fi

if [ -n "$model" ]; then
  parts+=("$(printf '\033[1;30m%s\033[0m' "$model")")
fi

if [ -n "$ctx_label" ]; then
  parts+=("$(printf '\033[1;30mctx:%s\033[0m' "$ctx_label")")
fi

if [ -n "$cost_label" ]; then
  parts+=("$(printf '\033[1;30m%s\033[0m' "$cost_label")")
fi

if [ -n "$limits_label" ]; then
  parts+=("$(printf '\033[1;30m%s\033[0m' "$limits_label")")
fi

printf '%s' "${parts[0]}"
for part in "${parts[@]:1}"; do
  printf ' %s' "$part"
done
printf '\n'

# Rate limits are per account, not per session, so the latest reading is
# cached for Herdr's tab bar to show once rather than in every sidebar row.
if [ -n "$limits_label" ]; then
  cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/herdr"
  mkdir -p "$cache_dir" && printf 'claude %s\n' "$limits_label" > "$cache_dir/claude-limits.tmp" \
    && mv -f "$cache_dir/claude-limits.tmp" "$cache_dir/claude-limits"
fi

# Inside a Herdr pane, publish per-session usage to the sidebar so every
# session's numbers are visible at once. Backgrounded so a slow socket can
# never hold up the status line.
if [ -n "$HERDR_PANE_ID" ] && command -v herdr >/dev/null 2>&1; then
  tokens=()
  [ -n "$ctx_label" ] && tokens+=(--token "ctx=ctx $ctx_label")
  [ -n "$cost_label" ] && tokens+=(--token "cost=$cost_label")
  if [ ${#tokens[@]} -gt 0 ]; then
    herdr pane report-metadata "$HERDR_PANE_ID" --source claude-statusline "${tokens[@]}" \
      >/dev/null 2>&1 </dev/null &
  fi
fi
