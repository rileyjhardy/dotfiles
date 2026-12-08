---
name: hs-backend-worktree-cleanup
description: "Find hs-backend worktrees whose PRs are merged or closed and remove them with nswtrm. Use when Riley asks to clean up, prune, or tidy hs-backend / ns worktrees."
---

# hs-backend worktree cleanup

Worktrees live at `~/our-tech/hs-backend-<suffix>`, with the main checkout at `~/our-tech/hs-backend`. They are removed with `nswtrm`, a zsh function from `~/.dotfiles/zsh/functions/nswtrm.sh` that tears down the docker stack and volumes, the tmux session, the Herdr workspace, the worktree, and the branch.

## 1. Survey

Run the bundled script (it fetches, then prints a TSV row per worktree):

```bash
~/.claude/skills/hs-backend-worktree-cleanup/survey.sh | column -t -s $'\t'
```

Columns:

- `dirty` — uncommitted/untracked files in the worktree
- `ahead` — commits on HEAD not in `origin/dev` (override with `HS_BACKEND_BASE`)
- `unmerged_patches` — `git cherry` count of commits whose patch isn't in `origin/dev` (0 means everything landed, even via squash/rebase)
- `pr` / `pr_state` — the PR found for the worktree: `MERGED`, `CLOSED`, `OPEN`, or `NONE`
- `matched_by` — how the PR was found: `branch` (branch name), `dir-name` (the worktree's `<suffix>`, since `nswt` branches sometimes get renamed), or `head-sha` (PR containing the HEAD commit). `dir-name` and `head-sha` matches are weaker — mention them.
- `head_vs_pr` — `same` or `behind-pr` means every local commit is on the PR; `local-commits` means the worktree has commits the PR never had; `unknown` means the PR head isn't fetched locally

## 2. Classify

- **Remove** — `pr_state` is `MERGED` or `CLOSED`, `dirty` is 0, and `head_vs_pr` is `same`/`behind-pr`. Also treat `unmerged_patches` 0 with `dirty` 0 as removable even with no PR (the work is already in `dev`).
- **Needs a decision** — merged/closed but `dirty` > 0, `head_vs_pr` is `local-commits`/`unknown`, or the PR was `CLOSED` without merging (the work was abandoned — say so). Show the dirty files (`git -C <wt> status --short`) or the extra commits (`git -C <wt> log --oneline <pr-head>..HEAD`) so Riley can judge.
- **Keep** — `OPEN` PRs, and `NONE` with unmerged patches. Just list them.

## 3. Confirm, then remove

Show Riley the three groups in a compact table and ask which to remove. Never remove anything without that confirmation, and never pass `--force` over a dirty worktree or local-only commits unless Riley explicitly says to discard them.

`nswtrm`'s interactive prompt can't be answered from the Bash tool, so always pass `--yes` (the confirmation above replaces it). Run one worktree per call so a failure doesn't hide the others:

```bash
nswtrm --yes ~/our-tech/hs-backend-<suffix>
```

`nswtrm` refuses without `--force` when the branch's upstream is gone (GitHub deleted it on merge) or when the branch tracks `origin/dev` and so looks "ahead". For a worktree classified **Remove**, those refusals are expected: re-run with `nswtrm --yes --force <path>`. Survey data already showed nothing is lost, and `--force` also deletes the squash-merged branch with `-D`, which plain `-d` can't.

If `nswtrm` says you're inside that worktree's Herdr workspace, skip it and tell Riley to run it from another workspace.

## 4. Report

Summarize what was removed, what was skipped and why, and anything `nswtrm` printed as left behind (volumes, kept branches).
