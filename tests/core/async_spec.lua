local Async = require("lazy.async")

describe("async waits", function()
  it("returns immediately for an already completed task in a coroutine", function()
    local work = Async.new(function() end):wait()
    local done = false
    local waiter = Async.new(function()
      work:wait()
      done = true
    end)
    assert(vim.wait(1000, function()
      return not waiter:running()
    end))
    assert(done)
  end)

  it("stops polling when exit starts during the wait", function()
    local util = require("lazy.core.util")
    local original = util.exiting
    local exiting = false
    util.exiting = function()
      return exiting
    end
    local work = Async.new(function()
      Async.running():suspend()
    end)
    vim.defer_fn(function()
      exiting = true
    end, 20)
    work:wait()
    util.exiting = original
    assert(work:running())
    work:resume()
    work:wait()
  end)

  for _, command in ipairs({ "qa", "qa!" }) do
    it("does not deadlock in VimLeavePre on " .. command, function()
      local script = vim.fn.tempname() .. ".lua"
      vim.fn.writefile(
        vim.split(
          [[
        vim.opt.rtp:prepend(".")
        local async = require("lazy.async")
        local proc = require("lazy.manage.process").spawn({
          vim.v.progpath, "--headless", "--clean", "+sleep 15", "+qa!"
        }, { timeout = 20000 })
        local waiter = async.new(function() proc:wait() end)
        assert(vim.wait(2000, function() return proc.handle ~= nil end))
        vim.api.nvim_create_autocmd("VimLeavePre", { callback = function()
          assert(waiter:wait():running())
          assert(not proc:success())
          io.stdout:write("unfinished")
        end })
        vim.cmd(arg[1])
      ]],
          "\n"
        ),
        script
      )
      local result = vim.system({ vim.v.progpath, "--headless", "-u", "NONE", "-l", script, command }):wait(6000)
      vim.fn.delete(script)
      assert.equal(0, result.code, result.stderr)
      assert(result.stdout:find("unfinished"), result.stderr)
    end)
  end
end)
