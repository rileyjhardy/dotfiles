-- hs-backend worktrees on this Mac and the sandbox. Each has a Rex session named
-- after its directory: ns-<suffix>, or ns for the main checkout.
local lib = require("lib")
local hosts = require("hosts")

local function pick_agent()
  return rex.ui.pick{ title = "Agent", items = { "claude", "codex" } }
end

local function open_session(host, label, cwd, script, ...)
  local created = rex.json.decode(hosts.rex(host, "new", label, "-c", cwd, "--window", "setup", "--json",
    "--", "zsh", "-ic", script, "ns-worktree", ...))
  return hosts.show(host, created.session_id)
end

rex.action{
  name = "ns_worktree",
  title = "New NS Worktree",
  category = "Worktrees",
  keywords = "nswt hs-backend branch create sandbox remote",
  args = { host = "string?", branch = "string?", agent = "string?" },
  run = function(ctx, args)
    local host_id = args.host or rex.ui.pick{ title = "Where should the worktree live?", items = hosts.items() }
    if not host_id then return end
    local host = hosts.find(host_id)

    local branch = args.branch or rex.ui.input{ title = "Branch", placeholder = "feat/…", confirm = "Create worktree" }
    if not branch then return end
    branch = branch:match("^%s*(.-)%s*$")
    if not lib.must(rex.exec{ "git", "check-ref-format", "--branch", branch }).ok then
      error("not a valid branch name: " .. branch, 0)
    end

    local label = "ns-" .. branch:gsub("/", "-")
    local existing = hosts.session_ids(host)[label]
    if existing then return hosts.show(host, existing) end

    local agent = args.agent or pick_agent()
    if not agent then return end
    return open_session(host, label, host.root, host.create, branch, agent, host.open)
  end,
}
