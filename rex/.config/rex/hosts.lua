-- The machines that hold hs-backend checkouts. `create` runs in the main
-- checkout as (branch, agent, open) and `open` runs in a worktree as (agent).
-- Both run in a `setup` tab that closes when they finish, or drops to a shell if
-- they fail. The sandbox has no dotfiles, so its script opens the tabs that nswt
-- and ns open here.
local lib = require("lib")

local M = {}

M.mac = {
  id = "local",
  title = "This Mac",
  subtitle = "Docker",
  icon = "terminal",
  root = os.getenv("HOME") .. "/our-tech/hs-backend",
  create = [[NS_AGENT="$2" nswt "$1" || exec zsh -i]],
  open = [[NS_AGENT="$1" ns "$PWD" || exec zsh -i]],
}

M.sandbox = {
  id = "riley-sandbox",
  title = "riley-sandbox",
  subtitle = "Railway",
  icon = "server",
  server = "riley-sandbox",
  root = "/data/workspace/hs-backend",
  create = [[bin/create-worktree "$1" && cd "../hs-backend-${1//\//-}" && zsh -ic "$3" ns-worktree "$2" || exec zsh -i]],
  open = lib.script("sandbox-tabs.sh"),
}

M.list = { M.mac, M.sandbox }

function M.find(id)
  for _, host in ipairs(M.list) do
    if host.id == id then return host end
  end
  error("unknown host: " .. id, 0)
end

function M.items()
  local items = {}
  for i, h in ipairs(M.list) do
    items[i] = { id = h.id, title = h.title, subtitle = h.subtitle, icon = h.icon }
  end
  return items
end

local function quote(word)
  return "'" .. word:gsub("'", [['\'']]) .. "'"
end

-- rex.exec always runs on this Mac, so the sandbox is reached over ssh. Sharing
-- one connection takes each call after the first from a second to a tenth.
local function command(host, argv)
  if not host.server then return argv end
  local words = {}
  for i, word in ipairs(argv) do words[i] = quote(word) end
  return {
    "ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=8",
    "-o", "ControlMaster=auto", "-o", "ControlPersist=120", "-o", "ControlPath=~/.ssh/rex-%C",
    host.server,
    ". /etc/profile.d/sandbox.sh; cd " .. quote(host.root) .. " && exec " .. table.concat(words, " "),
  }
end

function M.exec(host, argv, opts)
  return lib.must(rex.exec(command(host, argv), opts))
end

function M.start(host, argv)
  return lib.must(rex.exec.start(command(host, argv)))
end

-- Through the CLI because rex.call goes to the focused session's server, which
-- may be the other host, and session.select only finds a session through the
-- server that owns it. By full path because the app's server doesn't have rex on
-- its PATH.
M.rex_bin = os.getenv("HOME")
  .. "/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"

function M.rex(host, ...)
  local argv = { M.rex_bin }
  if host.server then argv = { M.rex_bin, "-S", host.server } end
  for _, arg in ipairs({ ... }) do argv[#argv + 1] = arg end
  local r = lib.must(rex.exec(argv, { env = { REX_SERVER = false, REX_SESSION = false, REX_BLOCK = false } }))
  if not r.ok then error(r.stderr, 0) end
  return r.stdout
end

function M.session_ids(host)
  local ids = {}
  for _, s in ipairs(rex.json.decode(M.rex(host, "session", "ls", "--json")).sessions or {}) do
    if s.label then ids[s.label] = s.session_id end
  end
  return ids
end

function M.show(host, session_id)
  M.rex(host, "do", "session.select", "session_id=" .. session_id)
  return { session_id = session_id }
end

return M
