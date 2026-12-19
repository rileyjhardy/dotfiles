local lib = require("lib")
local hosts = require("hosts")

-- A shell on a Railway service, in a new session. railway ssh finds the service by
-- name on every run, so PR environments need no ssh config. It runs from the
-- main checkout because that directory is the one linked to the project.
local railway_bin = "/opt/homebrew/bin/railway"
-- Rex keeps a session with no tabs, so the shell takes its session with it. One
-- that fails straight away stays, to show why.
local closing = [["$@"; code=$?; [ $code != 0 ] && [ $SECONDS -lt 10 ] && exit $code; exec "$0" kill "$REX_BLOCK"]]
local railway_order = { dev = 1, staging = 2, production = 3 }

rex.action{
  name = "railway_shell",
  title = "Railway Shell",
  description = "Open a shell on a Railway service in a new session.",
  category = "Host",
  keywords = "ssh environment production staging dev pr console remote",
  args = { environment = "string?", service = "string?" },
  run = function(ctx, args)
    local service = args.service or "hs-backend web"

    local env = args.environment
    if not env then
      local r = lib.must(rex.exec({ railway_bin, "status", "--json" }, { cwd = hosts.mac.root, timeout = 20 }))
      if not r.ok then error(r.timed_out and "Railway didn't answer within 20 seconds" or r.stderr, 0) end
      local items = {}
      for _, e in ipairs(rex.json.decode(r.stdout).environments.edges) do
        for _, instance in ipairs(e.node.serviceInstances.edges) do
          if instance.node.serviceName == service then items[#items + 1] = { id = e.node.name, icon = "server" } end
        end
      end
      table.sort(items, function(a, b)
        local x, y = railway_order[a.id] or 9, railway_order[b.id] or 9
        if x ~= y then return x < y end
        return a.id < b.id
      end)
      env = rex.ui.pick{ title = "Shell on " .. service, items = items }
      if not env then return end
    end

    local short = env:gsub("^hs%-backend%-", "")
    local created = rex.json.decode(hosts.rex(hosts.mac, "new", "railway-" .. short, "-c", hosts.mac.root, "--window", short,
      "--json", "--shell=none", "--", "/bin/bash", "-c", closing, hosts.rex_bin, railway_bin, "ssh", "-e", env, "-s", service))
    return hosts.show(hosts.mac, created.session_id)
  end,
}
