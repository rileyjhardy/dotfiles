-- Guarded because rexweb installs itself outside these dotfiles, and a failed
-- require stops the file.
pcall(function() require("rexweb").setup{} end)

require("worktrees")
require("preview")
require("railway")
require("sandbox")
require("keys")
