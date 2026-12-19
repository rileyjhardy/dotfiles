local lib = require("lib")
local hosts = require("hosts")

-- What is using the sandbox's PID limit. Railway counts threads, not processes,
-- so everything here is in threads. Read-only: choosing a row just closes it.
rex.action{
  name = "sandbox_processes",
  title = "Sandbox Processes",
  category = "Host",
  keywords = "pid count threads limit memory riley-sandbox remote railway top",
  run = function(ctx, args)
    local r = hosts.exec(hosts.sandbox, { "python3", "-c", lib.script("threads.py") }, { timeout = 20 })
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
