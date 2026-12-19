# finish-worktree check|remove|discard PATH SEEN [PR PR_HEAD]
#
# `check` exits 3 when the worktree holds work that would be lost: uncommitted
# files, or commits that are neither on dev nor in the merged PR. It prints that
# work to stderr and a fingerprint of it to stdout. `discard` takes the
# fingerprint as SEEN and removes the worktree only if nothing has changed since.
# db/structure.sql alone doesn't count as work, because migrating rewrites it.
set -uo pipefail
mode="$1" path="$2" seen="$3" pr="${4:-}" pr_head="${5:-}"

stop() { printf '%s\n' "$*" >&2; exit 1; }

cd "$path" || stop "$path is gone"
main="$(git worktree list --porcelain | awk '/^worktree /{sub(/^worktree /,"");print;exit}')"
[ "$path" != "$main" ] || stop "this is the main checkout"

fingerprint() {
  {
    git rev-parse HEAD
    git status --porcelain
    git diff HEAD --binary
    git ls-files -z --others --exclude-standard | xargs -0 git hash-object --
  } | git hash-object --stdin
}

if [ "$mode" = discard ]; then
  [ "$(fingerprint)" = "$seen" ] || stop "it changed since you looked, so nothing was removed. Run Finish again"
else
  status="$(git status --porcelain)" || stop "git status failed"
  dirty="$(grep -v '^ M db/structure.sql$' <<<"$status")"
  if [ -n "$pr" ] && ! git cat-file -e "$pr_head^{commit}" 2>/dev/null; then
    git fetch --quiet origin "pull/$pr/head" || stop "couldn't fetch PR #$pr to compare against"
  fi
  commits="$(git log --format='commit %h %s' HEAD --not origin/dev ${pr_head:+"$pr_head"})" || stop "git log failed"

  if [ -n "$dirty$commits" ]; then
    reason=""
    [ -z "$dirty" ] || reason="$(wc -l <<<"$dirty" | tr -d ' ') uncommitted"
    [ -z "$commits" ] || reason="${reason:+$reason, }$(wc -l <<<"$commits" | tr -d ' ') not on dev"
    printf '%s\n' "$reason" ${commits:+"$commits"} ${dirty:+"$dirty"} >&2
    fingerprint
    exit 3
  fi
fi

if [ "$mode" = check ]; then
  [ -z "$status" ] || echo "discards changes to db/structure.sql"
  exit 0
fi

if [ -z "${DEV_SANDBOX:-}" ]; then
  docker info >/dev/null 2>&1 || stop "Docker isn't running, so its databases would be left behind. Start it first"
  exec zsh -ic 'nswtrm --yes --force "$1"' nswtrm "$path"
fi

branch="$(git branch --show-current)"
name="$(basename "$path")"
session="$(rex ls --json | jq -r --arg l "ns-${name#hs-backend-}" '.sessions[] | select(.label==$l) | .session_id' | head -1)"
[ -z "$session" ] || rex kill "$session" >/dev/null
cd "$main" || stop "can't reach $main"
bin/remove-worktree --keep-branch --force "$path" || exit 1
[ -z "$branch" ] || git branch -D "$branch"
