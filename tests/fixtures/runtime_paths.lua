-- This editor starts without the parent test suite's modules or path cache.
-- Keep an actual glob match beside the intended directory. Testing only a
-- missing match can hide a successful load from the wrong plugin.
local root = vim.fn.tempname()
local config = root .. "/config [ab], α"
vim.env.XDG_CONFIG_HOME = config
vim.env.XDG_DATA_HOME = root .. "/data"
vim.env.XDG_STATE_HOME = root .. "/state"
vim.env.XDG_CACHE_HOME = root .. "/cache"
vim.go.loadplugins = true
vim.opt.rtp:prepend(vim.uv.cwd())

local function write(path, contents)
  vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
  assert(vim.fn.writefile({ contents }, path) == 0)
end

local dir = root .. "/icons [ab], α #% $literal"
vim.env.literal = nil
local other = dir:gsub("%[ab%]", "a")
local config_dir = vim.fn.stdpath("config")
write(config_dir .. "/lua/myplugins.lua", "return { { dir = " .. vim.inspect(dir) .. ", name = 'icons' } }")
write(config_dir .. "/plugin/config.lua", "vim.g.from_config = true")
write(config_dir .. "/after/plugin/last.vim", "let g:from_after = 1")
write(dir .. "/lua/literal.lua", "return 'right'")
write(other .. "/lua/literal.lua", "return 'wrong'")
write(dir .. "/plugin/start.lua", "vim.g.started = require('literal')")
write(other .. "/plugin/start.lua", "vim.g.started = 'wrong'")
write(dir .. "/after/plugin/end.vim", "let g:finished = 1")

-- The standalone bootstrap runs before any Lazy modules can be required.
-- An explicit LAZY_PATH avoids cloning and must work without a setup reset.
vim.env.LAZY_STDPATH = nil
vim.env.LAZY_PATH = dir
dofile("bootstrap.lua")
assert(require("literal") == "right", "bootstrap resolved the wrong module")
package.loaded.literal = nil

local lazy = require("lazy")
lazy.setup({
  spec = { { import = "myplugins" } },
  local_spec = false,
  install = { missing = false },
  pkg = { enabled = false },
  rocks = { enabled = false },
  change_detection = { enabled = false },
})

assert(lazy.plugin_state("icons"), "missing config import: " .. vim.o.rtp)
assert(vim.g.started == "right", "wrong or missing script: " .. vim.o.rtp)
assert(vim.g.finished == 1 and vim.g.from_config and vim.g.from_after == 1, "missing runtime scripts")
for _ = 1, 3 do
  vim.cmd("Lazy reload icons")
  assert(require("literal") == "right")
end
local norm = require("lazy.core.util").norm
local seen = {}
for _, path in ipairs(vim.api.nvim_list_runtime_paths()) do
  path = norm(path)
  seen[path] = (seen[path] or 0) + 1
end
assert(seen[norm(dir)] == 1 and seen[norm(dir) .. "/after"] == 1 and not seen[norm(other)], vim.inspect(seen))
assert(seen[norm(config_dir)] == 1 and seen[norm(config_dir) .. "/after"] == 1, vim.inspect(seen))
assert(vim.treesitter.language.add("vim"))
io.stdout:write("runtime paths verified")
