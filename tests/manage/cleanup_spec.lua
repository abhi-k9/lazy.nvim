local Ownership = require("lazy.core.ownership")
local Util = require("lazy.core.util")

describe("checkout ownership", function()
  it("keeps drive roots and UNC shares distinct and rejects Windows path aliases", function()
    local windows = Util.is_win
    Util.is_win = true
    local drive = Util.norm([[D:\]])
    local share = Ownership.key(Util.norm([[\\Host\Share\MiXeD]]))
    local invalid = vim.tbl_filter(Ownership.valid_name, { "C:other", "..\\other", "a/b", ".", "..", "foo.", "foo " })
    Util.is_win = windows
    assert.equal("D:/", drive)
    assert.equal("//host/share/mixed", share)
    assert.same({}, invalid)
  end)

  for _, operation in ipairs({ "clean", "sync", "races" }) do
    it("preserves local Git work during " .. operation, function()
      local result = vim
        .system({ vim.v.progpath, "-u", "NONE", "-i", "NONE", "-l", "tests/fixtures/cleanup.lua", operation }, {
          env = { GIT_ALLOW_PROTOCOL = "file", GIT_TERMINAL_PROMPT = "0" },
          text = true,
        })
        :wait(60000)
      assert.equal(0, result.signal, result.stderr)
      assert.equal(0, result.code, result.stdout .. result.stderr)
      assert(result.stdout:find("verified"), result.stderr)
    end)
  end
end)
