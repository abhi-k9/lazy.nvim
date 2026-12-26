local Config = require("lazy.core.config")
local Plugin = require("lazy.core.plugin")
local Runner = require("lazy.manage.runner")
local Task = require("lazy.manage.task")

describe("command failure", function()
  local original = Config.options.headless.process
  after_each(function()
    Config.options.headless.process = original
    package.loaded["lazy.manage.task.failure"] = nil
  end)
  for _, stream in ipairs({ true, false }) do
    it("stops the pipeline and allows a retry, stream=" .. tostring(stream), function()
      Config.options.headless.process = stream
      local plugin = { name = "probe", _ = {} }
      local ran, count, success = false, 0, false
      package.loaded["lazy.manage.task.failure"] = {
        first = {
          run = function(task)
            task:spawn(vim.v.progpath, {
              args = { "--headless", "--clean", success and "+qa!" or "+cq 7" },
              on_exit = function(ok)
                count = count + 1
                assert.equal(success, ok)
              end,
            })
          end,
        },
        next = {
          run = function()
            ran = true
          end,
        },
      }
      local function run()
        local runner = Runner.new({ plugins = { plugin }, pipeline = { "failure.first", "failure.next" } })
        runner:start()
        runner:wait()
        assert.equal(not success, runner:has_errors())
        assert.equal(not success, Plugin.has_errors(plugin))
        assert.equal(success, ran)
        assert.is_false(plugin._.working)
      end
      run()
      success = true
      run()
      assert.equal(2, count)
    end)
  end
  it("reports spawn errors even with streaming enabled", function()
    Config.options.headless.process = true
    local task = Task.new({ name = "probe", _ = {} }, "missing", function(t)
      t:spawn("lazy-missing-test-executable")
    end)
    task:wait()
    assert(task:has_errors() and task:output():find("Failed to spawn"))
  end)
end)
