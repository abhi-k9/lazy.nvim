local Loader = require("lazy.core.loader")
local Util = require("lazy.core.util")

describe("literal runtime paths", function()
  it("keeps empty entries and escapes when splitting an option for editing", function()
    assert.same({ "", "path", "", "more/*", "" }, Util.rtp_entries(",path,,more/*,"))
    assert.same({ "", [[one\,two]], "", "more/*", "" }, Util.rtp_entries([[,one\,two,,more/*,]]))
  end)

  it("sources a filename without interpreting it as an Ex command", function()
    local dir = vim.fn.tempname() .. " α #% [ab]"
    if vim.fn.has("win32") == 0 then
      dir = dir .. " | more"
    end
    vim.fn.mkdir(dir, "p")
    local script = dir .. "/plugin.vim"
    vim.fn.writefile({ "let g:literal_script = 1" }, script)
    Loader.source(script)
    assert.equal(1, vim.g.literal_script)
    vim.g.literal_script = nil
  end)

  it("keeps imports, modules and before/after scripts literal across reloads", function()
    local result = vim
      .system({
        vim.v.progpath,
        "-u",
        "NONE",
        "-i",
        "NONE",
        "-l",
        "tests/fixtures/runtime_paths.lua",
      }, { text = true })
      :wait(15000)
    assert.equal(0, result.signal, result.stderr)
    assert.equal(0, result.code, result.stdout .. result.stderr)
    assert(result.stdout:find("runtime paths verified"), result.stderr)
  end)
end)
