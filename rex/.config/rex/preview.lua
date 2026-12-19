-- A sandbox worktree's app in this Mac's browser, so reviewing it doesn't take a
-- second checkout. The ports match on both ends because Rails and Vite put them
-- in the URLs they generate. A preview-<name> session does the forwarding, and
-- closing it stops the preview.
local lib = require("lib")
local hosts = require("hosts")
local worktrees = require("worktrees")

local function answers(url, wait)
  return lib.must(rex.exec({ "curl", "-s", "-o", "/dev/null", "--retry", wait and "12" or "0", "--retry-delay", "1",
    "--retry-connrefused", "--max-time", "20", url }, { timeout = 22 })).ok
end

local function browse(url)
  local r = lib.must(rex.exec{ "/usr/bin/open", url })
  if not r.ok then error(r.stderr, 0) end
end

rex.action{
  name = "ns_preview",
  title = "Preview Sandbox Worktree",
  description = "Open a sandbox worktree's running app in your default browser.",
  category = "Worktrees",
  keywords = "hs-backend browser forward port localhost remote review",
  args = { name = "string?" },
  run = function(ctx, args)
    local running = {}
    local all, note = worktrees.survey{ hosts.sandbox }
    for _, w in ipairs(all) do
      if w.running and (not args.name or w.name == args.name) then running[#running + 1] = w end
    end
    if #running == 0 then
      error("no sandbox worktree has its server running" .. note .. ". Open one from NS Worktrees first", 0)
    end
    local w = args.name and running[1] or worktrees.pick("Preview which worktree?" .. note, running, function(w)
      return ":" .. w.web_port
    end)
    if not w then return end

    local label = "preview-" .. w.name:gsub("^hs%-backend%-", "")
    local url = "http://localhost:" .. w.web_port
    local existing = hosts.session_ids(hosts.mac)[label]
    if existing and answers(url) then return browse(url) end
    if existing then hosts.rex(hosts.mac, "kill", existing) end
    if answers(url) then error("port " .. w.web_port .. " is already in use on this Mac", 0) end

    local argv = { "new", label, "--window", "forward", "--shell=none", "--",
      hosts.rex_bin, "-S", w.host.server, "forward", "new",
      "-L", ("%d:127.0.0.1:%d"):format(w.web_port, w.web_port),
      "-L", ("%d:127.0.0.1:%d"):format(w.vite_port, w.vite_port) }
    if w.session_id then
      argv[#argv + 1] = "-s"
      argv[#argv + 1] = w.session_id
    end
    hosts.rex(hosts.mac, unpack(argv))
    if not answers(url, true) then error("no answer. See the " .. label .. " session", 0) end
    return browse(url)
  end,
}
