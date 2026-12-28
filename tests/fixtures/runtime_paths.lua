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
-- Both existing entries share their first component through the comma.
-- Prepending the manager must keep the whole second path.
local prefix = root .. "/existing\\, config"
local existing = prefix .. "," .. prefix .. "/after"
vim.go.rtp = vim.go.rtp .. "," .. existing
dofile("bootstrap.lua")
assert(vim.go.rtp:find(existing, 1, true), "bootstrap split an existing option entry")
assert(require("literal") == "right", "bootstrap resolved the wrong module")
package.loaded.literal = nil

-- A user can add a path before its contents are installed. Loading a plugin
-- must not discard the missing directory or freeze a glob at its first match.
local later = root .. "/not-yet-installed"
local packages = root .. "/packages"
write(packages .. "/first/plugin/first.lua", "vim.g.first_package = true")

local lazy = require("lazy")
lazy.setup({
  spec = { { import = "myplugins" } },
  local_spec = false,
  performance = { rtp = { paths = { later, packages .. "/*" } } },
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
assert(vim.g.first_package, "initial wildcard match was not sourced")
assert(vim.o.rtp:find(later, 1, true), "dropped a future directory: " .. vim.o.rtp)
assert(vim.o.rtp:find(packages .. "/*", 1, true), "lost a wildcard: " .. vim.o.rtp)
write(later .. "/plugin/future.lua", "vim.g.future = true")
write(packages .. "/second/plugin/second.lua", "vim.g.second_package = true")
-- Reload performs another runtimepath write, refreshing Neovim's cache.
vim.cmd("Lazy reload icons")
vim.cmd("runtime! plugin/future.lua")
vim.cmd("runtime! plugin/second.lua")
assert(vim.g.future and vim.g.second_package, "late runtime directories are invisible")

local norm = require("lazy.core.util").norm
local seen, order = {}, {}
for i, path in ipairs(vim.api.nvim_list_runtime_paths()) do
  path = norm(path)
  seen[path] = (seen[path] or 0) + 1
  order[path] = i
end
assert(seen[norm(dir)] == 1 and seen[norm(dir) .. "/after"] == 1 and not seen[norm(other)], vim.inspect(seen))
assert(seen[norm(config_dir)] == 1 and seen[norm(config_dir) .. "/after"] == 1, vim.inspect(seen))
local manager = require("lazy.core.config").me
assert(order[norm(dir)] == order[manager] + 1, vim.inspect(order))
assert(order[norm(dir) .. "/after"] < order[norm(config_dir) .. "/after"], vim.inspect(order))
-- Neovim 0.10 loads the language without returning a status.
vim.treesitter.language.add("vim")
assert(vim.treesitter.language.inspect("vim"))

-- In Neovim 0.13 :helptags can expand an environment variable after Ex
-- parsing. Run in a plain child because the test runner replaces assert().
local docs = require("lazy.manage.task.plugin").docs
local function tags(path)
  docs.run({ plugin = { dir = path, _ = { is_local = true } }, log = function() end })
end
local variable = root .. "/$LAZY_TEST_DIR"
local sibling = root .. "/sibling"
write(variable .. "/doc/test.txt", "*test-literal-tag*")
write(sibling .. "/doc/test.txt", "*wrong-tag*")
write(sibling .. "/doc/tags", "preserve")
write(variable .. "/init.lua", "vim.g.literal_source = 'right'")
write(sibling .. "/init.lua", "vim.g.literal_source = 'wrong'")
vim.env.LAZY_TEST_DIR = "sibling"
require("lazy.core.loader").source(variable .. "/init.lua")
local ok, err = pcall(tags, variable)
assert(vim.fn.readfile(sibling .. "/doc/tags")[1] == "preserve", "helptags overwrote a sibling")
assert(not ok and tostring(err):find("LAZY_TEST_DIR"), tostring(err))
assert(vim.g.literal_source == "right", "sourced the expanded path")

-- Only the README filename is a pattern. Its parent must stay literal.
write(dir .. "/README.md", "# Right")
write(other .. "/README.md", "# Wrong")
vim.fn.mkdir(require("lazy.core.config").options.readme.root .. "/doc", "p")
local index = require("lazy.help").index({ dir = norm(dir), name = "icons" })
assert(index["icons-right"] and not index["icons-wrong"], vim.inspect(index))

-- Older :helptags versions glob the directory while scanning for files.
-- Keep a matching sibling with its own help text and a protected index.
write(other .. "/doc/test.txt", "*wrong-glob-tag*")
write(other .. "/doc/tags", "keep sibling")
write(dir .. "/doc/test.txt", "*test-literal-tag*")
local cwd = vim.uv.cwd()
tags(dir)
assert(vim.uv.cwd() == cwd)
assert(vim.fn.readfile(other .. "/doc/tags")[1] == "keep sibling")
assert(vim.fn.readfile(dir .. "/doc/tags")[1]:find("test-literal-tag", 1, true))
-- A failed child must also fail the install task.
write(dir .. "/doc/duplicate.txt", "*test-literal-tag*")
local indexed, failure = pcall(tags, dir)
assert(not indexed and tostring(failure):find("E154"), tostring(failure))
assert(vim.fn.readfile(other .. "/doc/tags")[1] == "keep sibling")
io.write("runtime paths verified")
