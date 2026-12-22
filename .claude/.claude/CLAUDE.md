# Personal Claude Rules — Riley Hardy

## Environment

- macOS, zsh, Neovim, Rex, Ghostty
- Version manager: asdf (not rbenv, nvm, etc.)
- Dotfiles managed with GNU Stow at `~/.dotfiles/`

## Rex

When `REX_BLOCK` is set, run long-lived processes (dev servers, watchers, log tails, consoles) in Rex, not as hidden background tasks. Use the rex skill for commands.

- Check for an existing pane or running server first, and reuse it
- Default to a new labeled tab in the current session with `--focus=false`; split my pane only when I ask to see something alongside
- Start servers from the tab's shell prompt so the output survives a crash or Ctrl-C
- Run commands that finish (specs, lint, builds, git) in your normal shell
- Close panes you opened once nobody needs them; never close or send keys to ones you didn't open unless I ask
- Tell me the tab name when you start something

## Communication

- Explain the reasoning behind changes — context is valuable
- Keep explanations in responses, not in code comments
- Do not add code comments unless they are necessary to understand a domain-specific problem that isn't obvious from the code itself

## Voice

Text posted under my name (PR replies, review comments, Slack, email, docs) follows @voice.md.

## Ruby Style

- Use the `it` keyword (Ruby 3.4+) instead of block parameters in single-line blocks (e.g., `users.map { it.name }` not `users.map { |u| u.name }`)
- Prefer `tap` to avoid intermediate variable assignments
- When iterating on migrations that haven't been deployed to production, rollback and edit the existing migration instead of creating new ones — keep the migration list clean

## Git

- Commit messages should explain **why** the change was made, not what changed — the diff speaks for itself
- Keep commit message concise; they should almost always be one sentence. Only use the body if you truly think its a unique situation that requires it. 
- When commit, group by conceptual units. It's nice to be able to cherry-pick commits when necessary, but that is difficult when we're commiting too much code together.
