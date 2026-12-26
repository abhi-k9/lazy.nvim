local Config = require("lazy.core.config")
local Health = require("lazy.health")
local Util = require("lazy.util")
describe("installation capabilities", function()
  it("leaves read-only help directories alone", function()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir .. "/doc", "p")
    local access = vim.uv.fs_access
    vim.uv.fs_access = function(path, mode)
      if path == dir .. "/doc" and mode == "W" then
        return false
      end
      return access(path, mode)
    end
    local skip = require("lazy.manage.task.plugin").docs.skip({ dir = dir, _ = { is_local = true } })
    vim.uv.fs_access = access
    vim.fn.delete(dir, "rf")
    assert.is_true(skip)
  end)
  it("selects the Windows hererocks launcher", function()
    local original, hererocks, windows = Health.have, Config.hererocks, Util.is_win
    local checked = {}
    Health.have = function(path)
      table.insert(checked, path)
      return true
    end
    Config.hererocks = function()
      return true
    end
    Util.is_win = true
    local ok, err = pcall(require("lazy.pkg.rockspec").check)
    Health.have, Config.hererocks, Util.is_win = original, hererocks, windows
    assert(ok, err)
    assert(checked[2]:match("luarocks%.bat$"), checked[2])
  end)
end)
