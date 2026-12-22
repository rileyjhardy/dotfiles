# Personal Agent Rules — Riley Hardy

## Rex

When `REX_BLOCK` is set, run long-lived processes (dev servers, watchers, log tails, consoles) in Rex, not as hidden background tasks. Use the rex skill for commands.

- Check for an existing pane or running server first, and reuse it
- Default to a new labeled tab in the current session with `--focus=false`; split my pane only when I ask to see something alongside
- Start servers from the tab's shell prompt so the output survives a crash or Ctrl-C
- Run commands that finish (specs, lint, builds, git) in your normal shell
- Close panes you opened once nobody needs them; never close or send keys to ones you didn't open unless I ask
- Tell me the tab name when you start something
