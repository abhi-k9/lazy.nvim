local Util = require("lazy.core.util")

describe("init", function()
  it("has correct environment for tests", function()
    for _, name in ipairs({ "config", "data", "cache", "state" }) do
      local path = Util.norm(vim.fn.stdpath(name) --[[@as string]])
      assert(path:find(".tests/" .. name, 1, true), path .. " not in .tests")
    end
  end)
end)

describe("bundled parsers", function()
  it("keeps the library next to the original runtime", function()
    local parsers = vim.api.nvim_get_runtime_file("parser/vim.*", true)
    assert(#parsers > 0, vim.o.runtimepath)
    vim.treesitter.language.add("vim")
    assert(vim.treesitter.language.inspect("vim"))
  end)
end)
