local M = {}

function M.must(value, err)
  if value == nil then error(err, 0) end
  return value
end

-- A file from scripts/, as text, so it can run on a host that doesn't have it.
function M.script(name)
  local file = assert(io.open(os.getenv("HOME") .. "/.config/rex/scripts/" .. name))
  local text = file:read("*a")
  file:close()
  return text
end

return M
