#!/bin/bash
set -uo pipefail

main="${HS_BACKEND_MAIN:-$HOME/our-tech/hs-backend}"
base="${HS_BACKEND_BASE:-origin/dev}"

git -C "$main" fetch --quiet --prune origin || echo "warning: fetch failed, results may be stale" >&2

find_pr() {
  local query="$1"
  shift
  gh pr list --repo Our-Technology/hs-backend --state all --limit 5 "$@" "$query" \
    --json number,state,headRefName,headRefOid,url 2>/dev/null |
    jq -c 'map(select(.headRefName != "dev" and .headRefName != "staging" and .headRefName != "main")) | sort_by(if .state == "OPEN" then 0 elif .state == "MERGED" then 1 else 2 end) | .[0] // empty'
}

printf 'path\tbranch\tdirty\tahead\tunmerged_patches\tpr\tpr_state\tmatched_by\thead_vs_pr\n'

git -C "$main" worktree list --porcelain | awk '/^worktree /{sub(/^worktree /,"");print}' | tail -n +2 |
while read -r wt; do
  branch="$(git -C "$wt" rev-parse --abbrev-ref HEAD 2>/dev/null || echo '?')"
  head="$(git -C "$wt" rev-parse HEAD 2>/dev/null)"
  dirty="$(git -C "$wt" status --porcelain 2>/dev/null | wc -l | tr -d ' ')"
  ahead="$(git -C "$wt" rev-list --count "$base..HEAD" 2>/dev/null || echo '?')"
  unmerged="$(git -C "$wt" cherry "$base" HEAD 2>/dev/null | grep -c '^+')"
  suffix="$(basename "$wt")"; suffix="${suffix#hs-backend-}"

  pr="" matched_by=""
  if [ "$branch" != "HEAD" ] && pr="$(find_pr "$branch" --head)" && [ -n "$pr" ]; then
    matched_by="branch"
  elif [ "$suffix" != "$branch" ] && pr="$(find_pr "$suffix" --head)" && [ -n "$pr" ]; then
    matched_by="dir-name"
  elif [ "$ahead" != 0 ] && pr="$(find_pr "$head" --search)" && [ -n "$pr" ]; then
    matched_by="head-sha"
  fi

  number="-" state="NONE" head_vs_pr="-"
  if [ -n "$pr" ]; then
    number="#$(jq -r .number <<<"$pr")"
    state="$(jq -r .state <<<"$pr")"
    pr_head="$(jq -r .headRefOid <<<"$pr")"
    if [ "$head" = "$pr_head" ]; then
      head_vs_pr="same"
    elif git -C "$wt" merge-base --is-ancestor "$head" "$pr_head" 2>/dev/null; then
      head_vs_pr="behind-pr"
    elif git -C "$wt" cat-file -e "$pr_head" 2>/dev/null; then
      head_vs_pr="local-commits"
    else
      head_vs_pr="unknown"
    fi
  fi

  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$wt" "$branch" "$dirty" "$ahead" "$unmerged" "$number" "$state" "${matched_by:--}" "$head_vs_pr"
done
