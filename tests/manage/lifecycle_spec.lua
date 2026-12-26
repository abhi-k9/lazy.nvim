local Process = require("lazy.manage.process")

local function handles()
  vim.wait(50)
  collectgarbage("collect")
  collectgarbage("collect")
  local result = {}
  vim.uv.walk(function(handle)
    local kind = handle:get_type()
    if not handle:is_closing() and (kind == "timer" or kind == "process" or kind == "pipe") then
      local key = kind .. (handle:is_active() and " active" or " stopped")
      result[handle] = key
    end
  end)
  return result
end

describe("process ownership", function()
  it("releases handles after concurrency, failure and cancellation", function()
    Process.exec({ "git", "--version" }, { timeout = 5000 })
    local before = handles()
    local batch = {}
    for _ = 1, 12 do
      table.insert(batch, Process.spawn({ "git", "--version" }, { timeout = 5000 }))
    end
    for _, proc in ipairs(batch) do
      proc:wait()
      assert.equal(0, proc.code)
    end
    for _ = 1, 3 do
      local _, code = Process.exec({ "lazy-no-such-command-test" }, { timeout = 5000 })
      assert.is_not.same(0, code)
    end
    local cmd = { vim.v.progpath, "--clean", "--headless", "+sleep 10" }
    local slow = Process.spawn(cmd, { timeout = 50 })
    slow:wait()
    assert(slow.timedout)
    local proc = Process.spawn(cmd)
    assert(vim.wait(3000, function()
      return proc.handle ~= nil
    end))
    proc:kill()
    proc:kill()
    proc:wait()
    assert(proc.signal ~= 0 or proc.code ~= 0)
    -- Existing Neovim or suite timers can expire while the children run.
    -- Check identity so their disappearance cannot hide a new leak either.
    for handle, kind in pairs(handles()) do
      assert(before[handle], "retained " .. kind .. " " .. tostring(handle))
    end
    assert.is_nil(next(Process.running))
  end)

  it("drains both streams before reporting completion", function()
    local cmd = {
      vim.v.progpath,
      "--headless",
      "--clean",
      "-c",
      "lua io.write(string.rep('a', 180000)); io.stderr:write(string.rep('b', 180000))",
      "+qa!",
    }
    local proc = Process.spawn(cmd)
    proc:wait()
    assert.equal(0, proc.code)
    assert.equal(180000, select(2, proc.data:gsub("a", "")))
    assert.equal(180000, select(2, proc.data:gsub("b", "")))
  end)
end)
