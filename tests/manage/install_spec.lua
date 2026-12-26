describe("automatic install", function()
  it("uses a pulled lock without repinning old siblings and reports failed builds", function()
    local script = vim.fn.tempname() .. ".lua"
    vim.fn.writefile(vim.fn.readfile("tests/fixtures/install.lua"), script)
    local result = vim
      .system({ vim.v.progpath, "-u", "NONE", "-i", "NONE", "-l", script }, {
        env = { GIT_ALLOW_PROTOCOL = "file", GIT_TERMINAL_PROMPT = "0" },
        text = true,
      })
      :wait(30000)
    vim.fn.delete(script)
    assert.equal(0, result.code, result.stdout .. result.stderr)
    assert(result.stdout:find("verified"), result.stderr)
  end)
end)
