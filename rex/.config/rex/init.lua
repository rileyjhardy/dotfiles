rex.bind("`>`", "pane.send_key", { key = "`" })

rex.bind("`>r", "client.config.reload")
rex.bind("`>j", "client.tab.goto", { index = 1 })
rex.bind("`>k", "client.tab.goto", { index = 2 })
rex.bind("`>;", "client.tab.goto", { index = 4 })

rex.bind("`>i", "client.tab.next")
rex.bind("`>right", "client.tab.next")
rex.bind("`>left", "client.tab.previous")
rex.bind("`>1", "client.tab.goto", { index = 1 })
rex.bind("`>2", "client.tab.goto", { index = 2 })
rex.bind("`>3", "client.tab.goto", { index = 3 })
rex.bind("`>4", "client.tab.goto", { index = 4 })
rex.bind("`>5", "client.tab.goto", { index = 5 })
rex.bind("`>6", "client.tab.goto", { index = 6 })
rex.bind("`>7", "client.tab.goto", { index = 7 })
rex.bind("`>8", "client.tab.goto", { index = 8 })
rex.bind("`>9", "client.tab.goto", { index = 9 })
rex.bind("`>shift+left", "client.tab.move", { direction = "backward" })
rex.bind("`>shift+right", "client.tab.move", { direction = "forward" })
rex.bind("`>-", "pane.split", { direction = "right" })
rex.bind("`>h", "pane.focus", { direction = "left" })
rex.bind("`>down", "pane.focus", { direction = "down" })
rex.bind("`>up", "pane.focus", { direction = "up" })
rex.bind("`>l", "pane.focus", { direction = "right" })

rex.bind("shift+enter", "pane.send_key", { key = "ctrl+j" })
rex.bind("shift+cmd+left", "client.tab.move", { direction = "backward" })
rex.bind("shift+cmd+right", "client.tab.move", { direction = "forward" })
rex.bind("ctrl+shift+6", "pane.send_key", { key = "ctrl+shift+6" })
rex.bind("cmd+backspace", "pane.send_key", { key = "ctrl+u" })
rex.bind("alt+backspace", "pane.send_key", { key = "ctrl+w" })
rex.bind("cmd+left", "pane.send_key", { key = "ctrl+a" })
rex.bind("cmd+right", "pane.send_key", { key = "ctrl+e" })
rex.bind("delete", "pane.send_key", { key = "ctrl+d" })

pcall(function() require("rexweb").setup{} end)

-- New hs-backend worktree, on this Mac or on the Railway sandbox. Both build it
-- with bin/create-worktree in a `setup` tab of a new ns-<branch> session; a
-- failed setup leaves that tab at a shell prompt. The sandbox has no dotfiles,
-- so its script opens the tabs that nswt and ns open here.
local ns_hosts = {
  {
    id = "local",
    title = "This Mac",
    subtitle = "Docker",
    icon = "terminal",
    root = os.getenv("HOME") .. "/our-tech/hs-backend",
    script = [[NS_AGENT="$2" nswt "$1" || exec zsh -i]],
  },
  {
    id = "riley-sandbox",
    title = "riley-sandbox",
    subtitle = "Railway",
    icon = "server",
    server = "riley-sandbox",
    root = "/data/workspace/hs-backend",
    script = [[
      bin/create-worktree "$1" && cd "../hs-backend-${1//\//-}" && . ./.env.local || exec zsh -i
      rex window new "server :$WEB_PORT" -c "$PWD" --focus=false --interactive --keep-open -- bin/dev >/dev/null
      rex window new code -c "$PWD" --focus=false --interactive -- nvim >/dev/null
      rex window new "$2" -c "$PWD" --interactive --keep-open -- zsh -ic '
        echo "Waiting for Rails on :$1 so the agent picks up the tidewave MCP server..."
        for _ in {1..150}; do
          curl -s -o /dev/null -m 2 "http://127.0.0.1:$1/tidewave/mcp" && break
          sleep 2
        done
        "$2"
        exec zsh -i' agent "$WEB_PORT" "$2" >/dev/null || exec zsh -i
    ]],
  },
}

-- Through the CLI because rex.call goes to the focused session's server, which
-- may be the other host, and session.select only finds a session through the
-- server that owns it. By full path because the app's server doesn't have rex on
-- its PATH.
local rex_bin = os.getenv("HOME")
  .. "/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"

local function ns_rex(host, ...)
  local argv = { rex_bin }
  if host.server then argv = { rex_bin, "-S", host.server } end
  for _, arg in ipairs({ ... }) do argv[#argv + 1] = arg end
  local r, err = rex.exec(argv, { env = { REX_SERVER = false, REX_SESSION = false, REX_BLOCK = false } })
  if r == nil then error(err, 0) end
  if not r.ok then error(r.stderr, 0) end
  return r.stdout
end

rex.action{
  name = "ns_worktree",
  title = "New NS Worktree",
  category = "Session",
  keywords = "nswt hs-backend branch create sandbox remote",
  args = { host = "string?", branch = "string?", agent = "string?" },
  run = function(ctx, args)
    local items = {}
    for i, h in ipairs(ns_hosts) do
      items[i] = { id = h.id, title = h.title, subtitle = h.subtitle, icon = h.icon }
    end
    local host_id = args.host or rex.ui.pick{ title = "Where should the worktree live?", items = items }
    if not host_id then return end
    local host
    for _, h in ipairs(ns_hosts) do
      if h.id == host_id then host = h end
    end
    if not host then error("unknown host: " .. host_id, 0) end

    local branch = args.branch or rex.ui.input{ title = "Branch", placeholder = "feat/…", confirm = "Create worktree" }
    if not branch then return end
    branch = branch:match("^%s*(.-)%s*$")
    local valid, err = rex.exec{ "git", "check-ref-format", "--branch", branch }
    if valid == nil then error(err, 0) end
    if not valid.ok then error("not a valid branch name: " .. branch, 0) end

    local label = "ns-" .. branch:gsub("/", "-")
    for _, s in ipairs(rex.json.decode(ns_rex(host, "session", "ls", "--json")).sessions or {}) do
      if s.label == label then
        ns_rex(host, "do", "session.select", "session_id=" .. s.session_id)
        return { session_id = s.session_id }
      end
    end

    local agent = args.agent or rex.ui.pick{ title = "Agent", items = { "claude", "codex" } }
    if not agent then return end

    local created = rex.json.decode(ns_rex(host, "new", label, "-c", host.root, "--window", "setup", "--json",
      "--", "zsh", "-ic", host.script, "ns-worktree", branch, agent))
    ns_rex(host, "do", "session.select", "session_id=" .. created.session_id)
    return { session_id = created.session_id }
  end,
}
