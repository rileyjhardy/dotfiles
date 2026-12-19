-- hs-backend worktrees on this Mac and the sandbox. Each has a Rex session named
-- after its directory: ns-<suffix>, or ns for the main checkout.
local lib = require("lib")
local hosts = require("hosts")

local M = {}

local function pick_agent()
  return rex.ui.pick{ title = "Agent", items = { "claude", "codex" } }
end

local function open_session(host, label, cwd, script, ...)
  local created = rex.json.decode(hosts.rex(host, "new", label, "-c", cwd, "--window", "setup", "--json",
    "--", "zsh", "-ic", script, "ns-worktree", ...))
  return hosts.show(host, created.session_id)
end

local function pull_requests(json)
  local by_branch = {}
  for _, pr in ipairs(rex.json.decode(json)) do
    local seen = by_branch[pr.headRefName]
    if not seen or (pr.state == "OPEN" and seen.state ~= "OPEN") then by_branch[pr.headRefName] = pr end
  end
  return by_branch
end

-- Every checkout, newest commit first, and a note about anything that couldn't
-- be read. An unreachable sandbox shouldn't hide the worktrees on this Mac.
function M.survey(only)
  local prs = lib.must(rex.exec.start{ "/opt/homebrew/bin/gh", "pr", "list", "--repo", "Our-Technology/hs-backend",
    "--state", "all", "--limit", "500", "--json", "number,state,headRefName,headRefOid" })
  local running, missing = {}, {}
  for i, host in ipairs(only or hosts.list) do
    running[i] = { host = host, survey = hosts.start(host, { "python3", "-c", lib.script("survey.py"), host.root }) }
  end

  local found = {}
  for _, job in ipairs(running) do
    local r = job.survey:wait(15)
    if r and r.ok then
      local sessions = hosts.session_ids(job.host)
      for _, w in ipairs(rex.json.decode(r.stdout)) do
        w.host = job.host
        w.label = w.main and "ns" or "ns-" .. w.name:gsub("^hs%-backend%-", "")
        w.session_id = sessions[w.label]
        found[#found + 1] = w
      end
    else
      missing[#missing + 1] = job.host.title
    end
  end

  local r = prs:wait(15)
  if r and r.ok then
    local by_branch = pull_requests(r.stdout)
    for _, w in ipairs(found) do
      if not w.main then w.pr = by_branch[w.branch] end
    end
  else
    missing[#missing + 1] = "GitHub"
  end

  table.sort(found, function(a, b) return a.committed > b.committed end)
  return found, #missing > 0 and " (no answer from " .. table.concat(missing, ", ") .. ")" or ""
end

local function ago(time)
  local days = math.floor((os.time() - time) / 86400)
  if days < 1 then return "today" end
  return days == 1 and "yesterday" or days .. " days ago"
end

function M.item(w, detail)
  local facts = { w.host.title }
  local function fact(when, text) if when then facts[#facts + 1] = text end end
  fact(w.main, "main checkout")
  fact(not w.main and w.label ~= "ns-" .. w.branch:gsub("/", "-"), "in " .. w.name)
  fact(w.pr, w.pr and "#" .. w.pr.number .. " " .. w.pr.state:lower())
  fact(w.dirty > 0, w.dirty .. " uncommitted")
  fact(w.unpushed > 0 and not (w.pr and w.pr.state == "MERGED"), w.unpushed .. " unpushed")
  fact(true, ago(w.committed))
  return {
    id = w.host.id .. ":" .. w.path,
    title = w.branch ~= "" and w.branch or "detached at " .. w.head,
    subtitle = table.concat(facts, " · "),
    icon = w.host.icon,
    detail = detail,
  }
end

function M.pick(title, worktrees, detail)
  local items, by_id = {}, {}
  for i, w in ipairs(worktrees) do
    items[i] = M.item(w, detail and detail(w))
    by_id[items[i].id] = w
  end
  local id = rex.ui.pick{ title = title, placeholder = "Filter by branch, machine or PR", items = items }
  return id and by_id[id]
end

local function open(w)
  if w.session_id then return hosts.show(w.host, w.session_id) end
  local agent = pick_agent()
  if not agent then return end
  return open_session(w.host, w.label, w.path, w.host.open, agent)
end

local function finish(w, mode, seen)
  local argv = { "bash", "-c", lib.script("finish-worktree.sh"), "finish-worktree", mode, w.path, seen or "-" }
  if w.pr then
    argv[#argv + 1] = tostring(w.pr.number)
    argv[#argv + 1] = w.pr.headRefOid
  end
  return argv
end

-- In its own session, because removal outlasts an action's 30 seconds and closes
-- the worktree's session. It kills that session on success, since Rex keeps one
-- with no tabs, and leaves a shell in it on failure.
local function remove(w, mode, seen)
  hosts.rex(w.host, "new", "finish-" .. w.name:gsub("^hs%-backend%-", ""), "-c", w.host.root, "--",
    "zsh", "-ic", [["$@" && exec rex kill "$REX_BLOCK" || exec zsh -i]], "finish", unpack(finish(w, mode, seen)))
end

local function trim(text)
  return text:match("^%s*(.-)%s*$")
end

-- The work that finishing would lose, and what to do about it. `seen` is absent
-- when something other than that work is in the way.
local function blocked(w, reason, seen)
  local lines = {}
  for line in reason:gmatch("[^\n]+") do lines[#lines + 1] = line end
  local items = { { id = "open", title = "Open it", subtitle = w.host.title, icon = w.host.icon } }
  if seen then
    items[2] = { id = "discard", title = "Discard all of this and remove it", icon = "branch",
      subtitle = "Permanent. Its session, databases and local branch go too" }
  end
  for i = 2, #lines do items[#items + 1] = { id = "line" .. i, title = lines[i], icon = "document" } end
  local answer = rex.ui.pick{ title = w.name .. ": " .. (lines[1] or "check failed"), items = items }
  if answer == "open" then return open(w) end
  if answer == "discard" then remove(w, "discard", seen) end
end

rex.action{
  name = "ns_worktrees",
  title = "NS Worktrees",
  description = "Go to any hs-backend worktree, on this Mac or the sandbox.",
  category = "Worktrees",
  keywords = "hs-backend branch switch open list sandbox remote pr",
  run = function()
    local worktrees, note = M.survey()
    local w = M.pick("NS Worktrees" .. note, worktrees, function(w) return w.session_id and "open" end)
    return w and open(w)
  end,
}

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
    branch = trim(branch)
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

rex.action{
  name = "ns_finish",
  title = "Finish NS Worktree",
  description = "Remove a worktree whose work has landed, with its session, databases and local branch.",
  category = "Worktrees",
  keywords = "nswtrm hs-backend remove delete clean up merged prune",
  run = function()
    local all, note = M.survey()
    local landed = {}
    for _, w in ipairs(all) do
      local merged = w.pr and w.pr.state == "MERGED"
      if not w.main and (merged or (w.ahead == 0 and not w.pr)) then landed[#landed + 1] = w end
    end
    local w = M.pick("Finish which worktree?" .. note, landed, function(w)
      return w.pr and "merged" or "nothing beyond dev"
    end)
    if not w then return end

    local check = hosts.exec(w.host, finish(w, "check"), { timeout = 20 })
    if not check.ok then return blocked(w, check.stderr, check.code == 3 and trim(check.stdout) or nil) end

    local warning = trim(check.stdout)
    local answer = rex.ui.pick{
      title = "Remove " .. w.name .. " from " .. w.host.title .. "?",
      items = {
        { id = "keep", title = "Keep it", icon = "folder" },
        { id = "remove", title = "Remove it", icon = "branch",
          subtitle = "Its session, databases and local branch go too" .. (warning ~= "" and " · " .. warning or "") },
      },
    }
    if answer == "remove" then remove(w, "remove") end
  end,
}

return M
