describe("pinned update checks", function()
  it("separates incoming history from installable updates without changing a lock or checkout", function()
    local result = vim
      .system({ vim.v.progpath, "-u", "NONE", "-i", "NONE", "-l", "tests/fixtures/pinned.lua" }, {
        env = { GIT_ALLOW_PROTOCOL = "file", GIT_TERMINAL_PROMPT = "0" },
        text = true,
      })
      :wait(120000)
    assert.equal(0, result.code, result.stdout .. result.stderr)
    assert(result.stdout:find("pinned, review only", 1, true), result.stdout)
    assert(result.stdout:find("verified"), result.stderr)
  end)
end)
