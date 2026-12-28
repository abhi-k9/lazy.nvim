local Process = require("lazy.manage.process")

local created

local function handles()
  vim.wait(50)
  collectgarbage("collect")
  collectgarbage("collect")
  local result = {}
  local function inspect(handle)
    local kind = handle:get_type()
    if not handle:is_closing() and (kind == "timer" or kind == "process" or kind == "pipe") then
      local key = kind .. (handle:is_active() and " active" or " stopped")
      result[handle] = key
    end
  end
  if created then
    assert(next(created), "no process handles recorded")
    for handle in pairs(created) do
      inspect(handle)
    end
  else
    vim.uv.walk(inspect)
  end
  return result
end

describe("process ownership", function()
  -- On 0.10 even an empty editor can segfault while walking native
  -- handles. Observe the same three kinds at their Lua constructors.
  if vim.fn.has("nvim-0.11") == 0 then
    local originals = {}
    local function record(handle, ...)
      if handle then
        created[handle] = true
      end
      return handle, ...
    end
    before_each(function()
      created = {}
      for _, name in ipairs({ "new_timer", "new_pipe", "spawn" }) do
        local original = vim.uv[name]
        originals[name] = original
        vim.uv[name] = function(...)
          return record(original(...))
        end
      end
    end)
    after_each(function()
      for name, original in pairs(originals) do
        vim.uv[name] = original
      end
      created = nil
    end)
  end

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
