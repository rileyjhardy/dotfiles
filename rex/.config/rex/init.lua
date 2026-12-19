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

-- What is using the sandbox's PID limit. Railway counts threads, not processes,
-- so everything here is in threads. Read-only: choosing a row just closes it.
local sandbox_usage = [=[
import collections, json, os, re

def read(path):
    with open(path) as f:
        return f.read().strip()

procs = []
for pid in filter(str.isdigit, os.listdir("/proc")):
    if int(pid) == os.getpid():
        continue
    try:
        status = dict(l.split(":", 1) for l in read(f"/proc/{pid}/status").splitlines() if ":" in l)
        args = read(f"/proc/{pid}/cmdline").replace("\0", " ").strip()
        cwd = os.readlink(f"/proc/{pid}/cwd")
    except OSError:
        continue
    checkout = re.match(r"/data/workspace/(?:worktrees/[^/]+/)?([^/]+)", cwd)
    procs.append({
        "pid": pid,
        "name": status["Name"].strip(),
        "args": (args or status["Name"].strip())[:80],
        "threads": int(status["Threads"]),
        "mb": int(status.get("VmRSS", "0").split()[0]) // 1024,
        "place": checkout.group(1) if checkout else "everything else",
    })

places = collections.defaultdict(collections.Counter)
for p in procs:
    places[p["place"]][p["name"]] += p["threads"]

print(json.dumps({
    "used": read("/sys/fs/cgroup/pids.current"),
    "limit": read("/sys/fs/cgroup/pids.max"),
    "places": [
        {"name": n, "threads": sum(c.values()), "top": " · ".join(f"{k} {v}" for k, v in c.most_common(4))}
        for n, c in sorted(places.items(), key=lambda i: -sum(i[1].values()))
    ],
    "procs": sorted(procs, key=lambda p: -p["threads"])[:40],
}))
]=]

rex.action{
  name = "sandbox_processes",
  title = "Sandbox Processes",
  category = "Host",
  keywords = "pid count threads limit memory riley-sandbox remote railway top",
  run = function(ctx, args)
    local r, err = rex.exec({ "ssh", "-o", "BatchMode=yes", "riley-sandbox", "python3 -" },
      { stdin = sandbox_usage, timeout = 20 })
    if r == nil then error(err, 0) end
    if r.timed_out then error("riley-sandbox didn't answer within 20 seconds", 0) end
    if not r.ok then error(r.stderr, 0) end
    local usage = rex.json.decode(r.stdout)

    local items = {}
    for _, p in ipairs(usage.places) do
      items[#items + 1] = { id = "place:" .. p.name, title = p.name, subtitle = p.top, icon = "folder",
        detail = p.threads .. " threads" }
    end
    for _, p in ipairs(usage.procs) do
      items[#items + 1] = { id = "pid:" .. p.pid, title = p.args, icon = "terminal",
        subtitle = "PID " .. p.pid .. " · " .. p.place .. " · " .. p.mb .. " MB", detail = p.threads .. " threads" }
    end

    local _, why, detail = rex.ui.pick{
      title = "riley-sandbox: " .. usage.used .. " of " .. usage.limit .. " threads",
      placeholder = "Filter by worktree, command or PID",
      items = items,
    }
    if why and why ~= "cancelled" and why ~= "timeout" then error(why .. " " .. (detail or ""), 0) end
  end,
}
