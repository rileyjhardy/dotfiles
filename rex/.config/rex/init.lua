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

-- Hunk (hunk.dev) as a floating diff review over whatever is on screen. `d opens
-- it, then hides and restores it, so notes survive a trip back to the agent. `a
-- pastes the unanswered notes into the checkout's agent, which replies to them
-- inside Hunk.
local hunk_bin = "/opt/homebrew/bin/hunk"
local hunk_label = "hunk"

rex.set("resume.trust.hunk", { command = { "hunk", "resume", rex.match.uuid } })

local function must(value, err)
  if value == nil then error(err, 0) end
  return value
end

local function output(argv, cwd)
  local r = must(rex.exec(argv, { cwd = cwd }))
  return r.ok and r.stdout:match("^%s*(.-)%s*$") or nil, r.stderr
end

local function terminals(view)
  local found = {}
  for _, window in ipairs(view.windows or {}) do
    for _, layer in ipairs(window.layers or {}) do
      for _, block in ipairs(layer.blocks or {}) do
        if block.flavor == "com.superlogical.terminal.shell" then
          found[#found + 1] = { id = block.block_id, label = block.label, window = window, layer = layer }
        end
      end
    end
  end
  return found
end

local function window_of(blocks, block_id)
  for _, b in ipairs(blocks) do
    if b.id == block_id then return b.window.window_id end
  end
end

local function hunk_in(blocks, window_id)
  for _, b in ipairs(blocks) do
    if b.label == hunk_label and b.layer.kind == "floating" and b.window.window_id == window_id then return b end
  end
end

local function terminal(block_id, method, args)
  args = args or {}
  args.block_id = block_id
  return must(rex.block.call("com.superlogical.terminal", method, args))
end

local function foreground(block_id)
  local process = terminal(block_id, "process")
  return type(process.foreground) == "table" and process.foreground or {}, process.child
end

local function checkout_of(dir)
  return dir and output({ "git", "rev-parse", "--show-toplevel" }, dir)
end

-- The branch this one was cut from is the one it has the fewest commits beyond.
local function branch_base(root)
  local name, fewest
  for _, branch in ipairs{ "dev", "staging", "main", "master" } do
    local ahead = tonumber((output({ "git", "rev-list", "--count", "origin/" .. branch .. "..HEAD" }, root)))
    if ahead and (not fewest or ahead < fewest) then name, fewest = branch, ahead end
  end
  if name then return output({ "git", "merge-base", "origin/" .. name, "HEAD" }, root), name end
end

rex.action{
  name = "hunk_review",
  title = "Review Changes",
  description = "Float a Hunk diff of this checkout, or hide and restore the one already open.",
  category = "Review",
  keywords = "hunk diff git changes branch commit code review",
  args = { what = "string?" },
  run = function(ctx, args)
    if ctx.server then error("Review Changes only works in sessions on this Mac", 0) end
    local blocks = terminals(must(rex.session.view{}))
    local window_id = window_of(blocks, ctx.block_id)
    local open = hunk_in(blocks, window_id)
    if open then
      local hidden = open.layer.state == "minimized"
      must(rex.session.set_layer_state{
        layer_id = open.layer.layer_id,
        state = hidden and "normal" or "minimized",
        focus = hidden,
      })
      return
    end

    local root = checkout_of(foreground(ctx.block_id).cwd)
    if not root then error("this pane isn't in a git checkout", 0) end

    local items, commands = {}, {}
    local function offer(id, title, subtitle, icon, command)
      items[#items + 1] = { id = id, title = title, subtitle = subtitle, icon = icon }
      commands[id] = command
    end
    local base, base_name = branch_base(root)
    if base then
      offer("branch", "Everything on this branch",
        "Since " .. base_name .. ", with uncommitted work · " .. (output({ "git", "diff", "--shortstat", base }, root) or ""),
        "arrow.triangle.branch", { hunk_bin, "diff", base })
    end
    offer("uncommitted", "Uncommitted changes", output({ "git", "diff", "--shortstat", "HEAD" }, root) or "",
      "pencil", { hunk_bin, "diff", "HEAD" })
    offer("commit", "Last commit", output({ "git", "log", "-1", "--format=%s" }, root), "checkmark", { hunk_bin, "show" })
    offer("log", "Pick a commit", "Browse the history", "clock", { hunk_bin, "log" })

    local what = args.what or rex.ui.pick{ title = "Review " .. root:match("[^/]+$"), items = items }
    if not what then return end
    if not commands[what] then error("nothing to review called " .. what, 0) end

    local layer = must(rex.session.new_layer{
      window_id = window_id,
      bounds = { 0.03, 0.04, 0.94, 0.92 },
      focus = true,
      layout = rex.layout.block{
        flavor = "com.superlogical.terminal.shell",
        label = hunk_label,
        options = { command = commands[what], cwd = root, interactive = true },
      },
    })
    return { block_id = layer.block_ids[1] }
  end,
}

rex.action{
  name = "hunk_send_notes",
  title = "Send Review Notes to Agent",
  description = "Paste your unanswered Hunk notes into this checkout's Claude or Codex prompt.",
  category = "Review",
  keywords = "hunk comments feedback claude codex ask",
  run = function(ctx)
    if ctx.server then error("Send Review Notes only works in sessions on this Mac", 0) end
    local blocks = terminals(must(rex.session.view{}))
    local window_id = window_of(blocks, ctx.block_id)
    local open = hunk_in(blocks, window_id)
    if not open then error("no Hunk review is open in this tab", 0) end

    local _, child = foreground(open.id)
    local review
    for _, s in ipairs(rex.json.decode(must(output{ hunk_bin, "session", "list", "--json" })).sessions or {}) do
      if type(child) == "table" and s.pid == child.pid then review = s end
    end
    if not review then error("Hunk isn't showing a diff yet", 0) end

    local notes = rex.json.decode(must(output{
      hunk_bin, "session", "comment", "list", review.sessionId, "--type", "all", "--json",
    })).comments or {}
    local answered = {}
    for _, note in ipairs(notes) do
      if type(note.parentId) == "string" then answered[note.parentId] = true end
    end
    local asks = {}
    for _, note in ipairs(notes) do
      if note.source == "user" and not answered[note.noteId] then
        local range = type(note.newRange) == "table" and note.newRange or note.oldRange
        local side = range == note.newRange and "" or " (removed line)"
        local lines = type(range) == "table" and (range[1] == range[2] and range[1] or range[1] .. "-" .. range[2]) or "?"
        asks[#asks + 1] = ("%d. %s:%s%s [%s]\n%s"):format(#asks + 1, note.filePath, lines, side, note.noteId, note.body)
      end
    end
    if #asks == 0 then error("no unanswered notes. Press c on a line in Hunk to write one", 0) end

    local agents = {}
    for _, b in ipairs(blocks) do
      local fg = foreground(b.id)
      local name = (fg.argv0 or fg.name or ""):match("[^/]*$")
      if (name == "claude" or name == "codex") and checkout_of(fg.cwd) == review.repoRoot then
        local agent = { id = b.id, title = name, subtitle = b.window.label, window_id = b.window.window_id }
        table.insert(agents, b.window.window_id == window_id and 1 or #agents + 1, agent)
      end
    end
    if #agents == 0 then error("no Claude or Codex is running in " .. review.repoRoot, 0) end
    local agent = agents[1]
    if #agents > 1 then
      local id = rex.ui.pick{ title = "Send notes to", items = agents }
      if not id then return end
      for _, a in ipairs(agents) do
        if a.id == id then agent = a end
      end
    end

    for _, record in ipairs(terminal(agent.id, "program_status").records or {}) do
      if record.state == "blocked" then error(agent.title .. " is waiting on a question. Answer it first", 0) end
    end
    local message = "I left review notes on the diff I have open in Hunk. Answer the questions and make the changes I ask for. "
      .. "Then reply to each note with the command below, so your answer shows beside the code:\n\n"
      .. "hunk session comment add " .. review.sessionId .. " --reply-to <note id> --author "
      .. agent.title:gsub("^%l", string.upper) .. " --summary \"...\"\n\n" .. table.concat(asks, "\n\n")
    message = message:gsub("%c", function(c) return c == "\n" and c or "" end)
    terminal(agent.id, "write", { data = "\27[200~" .. message .. "\27[201~" })
    must(rex.session.set_layer_state{ layer_id = open.layer.layer_id, state = "minimized" })
    must(rex.session.focus_block{ block_id = agent.id })
    return { notes = #asks, agent = agent.title }
  end,
}

rex.bind("`>d", "hunk_review")
rex.bind("`>a", "hunk_send_notes")
