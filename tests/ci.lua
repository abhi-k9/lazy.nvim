-- Use the upstream MiniTest reporter with fixed, pre-fetched test dependencies.
-- No plugin installation, registry, LuaRocks or update checks during tests.
vim.opt.rtp:prepend(".")
local deps = vim.uv.cwd() .. "/.tests/deps/"
package.path = deps .. "say/src/?.lua;" .. deps .. "say/src/?/init.lua;" .. package.path
table.insert(package.loaders, function(name)
  if name == "luassert" or name:find("^luassert%.") then
    local path = name == "luassert" and "init" or name:sub(10):gsub("%.", "/")
    return loadfile(deps .. "luassert/src/" .. path .. ".lua")
      or loadfile(deps .. "luassert/src/" .. path .. "/init.lua")
  end
end)
vim.env.LAZY_STDPATH = ".tests"
local minit = require("lazy.minit")
local opts = minit.minitest.setup({})
opts.spec = { { dir = vim.uv.cwd() }, { dir = deps .. "mini.test", opts = opts.spec[2].opts } }
opts.rocks = { enabled = false }
opts.install = { missing = false }
vim.env.LAZY_OFFLINE = "1"
minit.setup(opts)
minit.minitest.run()
