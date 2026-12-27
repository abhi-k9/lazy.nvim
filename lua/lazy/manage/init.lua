local Config = require("lazy.core.config")
local Plugin = require("lazy.core.plugin")
local Runner = require("lazy.manage.runner")

local M = {}

---@class ManagerOpts
---@field wait? boolean
---@field clear? boolean
---@field show? boolean
---@field mode? string
---@field plugins? (LazyPlugin|string)[]
---@field concurrency? number
---@field lockfile? boolean
---@field write_lockfile? boolean

---@param ropts RunnerOpts
---@param opts? ManagerOpts
---@param check? table The check step shared by this runner's Git tasks.
function M.run(ropts, opts, check)
  opts = opts or {}

  local mode = opts.mode
  if mode == "install" or mode == "update" or mode == "restore" or mode == "clean" then
    -- One fresh snapshot per operation, including a restore after a pull.
    require("lazy.manage.lock").load(true)
  end
  local event = mode and ("Lazy" .. mode:sub(1, 1):upper() .. mode:sub(2))

  if event then
    vim.api.nvim_exec_autocmds("User", { pattern = event .. "Pre", modeline = false })
  end

  if opts.plugins then
    ---@param plugin string|LazyPlugin
    opts.plugins = vim.tbl_map(function(plugin)
      return type(plugin) == "string" and Config.plugins[plugin] or plugin
    end, vim.tbl_values(opts.plugins))
    ropts.plugins = opts.plugins
  end

  ropts.concurrency = ropts.concurrency or opts.concurrency or Config.options.concurrency

  if opts.clear then
    M.clear(opts.plugins)
  end

  if opts.show ~= false then
    vim.schedule(function()
      require("lazy.view").show(opts.mode)
    end)
  end

  ---@type Runner
  local runner = Runner.new(ropts)
  if check then
    -- Claim results before fetch, even for background checks with clear=false.
    -- A later check or clear supersedes this run while its processes drain.
    for _, plugin in pairs(runner._plugins) do
      plugin._.check = check
      plugin._.updates, plugin._.outdated = nil, nil
    end
    require("lazy.manage.checker").report(false)
  end
  runner:start()

  vim.api.nvim_exec_autocmds("User", { pattern = "LazyRender", modeline = false })

  -- wait for post-install to finish
  runner:wait(function()
    vim.api.nvim_exec_autocmds("User", { pattern = "LazyRender", modeline = false })
    Plugin.update_state()
    local checker = require("lazy.manage.checker")
    if check then
      -- Recomputing from cached refs here would resurrect failed fetches.
      for _, plugin in pairs(runner._plugins) do
        if plugin._.check == check then
          plugin._.check = nil
        end
      end
      checker.report(false)
    else
      checker.fast_check({ report = false })
    end
    if event then
      vim.api.nvim_exec_autocmds("User", { pattern = event, modeline = false })
    end
  end)

  if opts.wait then
    runner:wait()
  end
  return runner
end

---@generic O: ManagerOpts
---@param opts? O
---@param defaults? ManagerOpts
---@return O
function M.opts(opts, defaults)
  return vim.tbl_deep_extend("force", { clear = true }, defaults or {}, opts or {})
end

---@param opts? ManagerOpts
function M.install(opts)
  opts = M.opts(opts, { mode = "install" })
  return M.run({
    pipeline = {
      "plugin.exists",
      { "git.clone", lockfile = opts.lockfile },
      { "git.checkout", lockfile = opts.lockfile, installing = true },
      "plugin.docs",
      {
        "wait",
        ---@param runner Runner
        sync = function(runner)
          require("lazy.pkg").update()
          Plugin.load()
          runner:update()
        end,
      },
      "plugin.build",
    },
    plugins = function(plugin)
      return not (plugin._.installed and not plugin._.build)
    end,
  }, opts):wait(function(runner)
    if opts.write_lockfile ~= false and not runner:has_errors() then
      require("lazy.manage.lock").update()
    end
    require("lazy.help").update()
  end)
end

---@param opts? ManagerOpts
function M.update(opts)
  opts = M.opts(opts, { mode = "update" })
  return M.run({
    pipeline = {
      "plugin.exists",
      "git.origin",
      "git.branch",
      "git.fetch",
      "git.status",
      { "git.checkout", lockfile = opts.lockfile },
      "plugin.docs",
      {
        "wait",
        ---@param runner Runner
        sync = function(runner)
          require("lazy.pkg").update()
          Plugin.load()
          runner:update()
        end,
      },
      "plugin.build",
      { "git.log", updated = true },
    },
    plugins = function(plugin)
      return plugin.url and plugin._.installed
    end,
  }, opts):wait(function(runner)
    if opts.write_lockfile ~= false and not runner:has_errors() then
      require("lazy.manage.lock").update()
    end
    require("lazy.help").update()
  end)
end
--
---@param opts? ManagerOpts
function M.restore(opts)
  opts = M.opts(opts, { mode = "restore", lockfile = true })
  return M.update(opts)
end

---@param opts? ManagerOpts
function M.check(opts)
  opts = M.opts(opts, { mode = "check" })
  local check = { "git.log", check = true }
  return M.run({
    pipeline = {
      "plugin.exists",
      { "git.origin", check = true },
      "git.fetch",
      "git.status",
      "wait",
      check,
    },
    plugins = function(plugin)
      return plugin.url and plugin._.installed
    end,
  }, opts, check)
end

---@param opts? ManagerOpts | {check?:boolean}
function M.log(opts)
  opts = M.opts(opts, { mode = "log" })
  local log = { "git.log", check = opts.check }
  return M.run({
    pipeline = {
      { "git.origin", check = true },
      log,
    },
    plugins = function(plugin)
      return plugin.url and plugin._.installed
    end,
  }, opts, log.check and log or nil)
end

---@param opts? ManagerOpts
function M.build(opts)
  opts = M.opts(opts, { mode = "build" })
  return M.run({
    pipeline = { { "plugin.build", force = true } },
    plugins = function()
      return false
    end,
  }, opts)
end

---@param opts? ManagerOpts
function M.sync(opts)
  opts = M.opts(opts)
  if opts.clear then
    M.clear()
    opts.clear = false
  end
  if opts.show ~= false then
    vim.schedule(function()
      require("lazy.view").show("sync")
    end)
    opts.show = false
  end

  vim.api.nvim_exec_autocmds("User", { pattern = "LazySyncPre", modeline = false })

  local clean_opts = vim.deepcopy(opts)
  clean_opts.plugins = nil
  local clean = M.clean(clean_opts)
  clean:wait(function()
    -- Do not publish a new lock or install into a failed cleanup.
    if clean:has_errors() then
      vim.api.nvim_exec_autocmds("User", { pattern = "LazySync", modeline = false })
      return
    end
    M.install(opts):wait(function()
      M.update(opts):wait(function()
        vim.api.nvim_exec_autocmds("User", { pattern = "LazySync", modeline = false })
      end)
    end)
  end)
end

---@param opts? ManagerOpts
function M.clean(opts)
  opts = M.opts(opts, { mode = "clean" })
  -- Explicit deletion of a managed plugin (x in the UI) has no inventory
  -- entry. Snapshot it before LazyCleanPre can change the destination.
  local selected = {}
  for _, item in pairs(opts.plugins or {}) do
    local plugin = type(item) == "string" and Config.plugins[item] or item
    if type(plugin) == "table" and not plugin._.is_local and not plugin._.cleanup then
      selected[plugin.name] = require("lazy.manage.task.fs").plan(plugin.name)
    end
  end
  return M.run({
    pipeline = { { "fs.clean", selected = selected } },
    plugins = Config.to_clean,
  }, opts):wait(function(runner)
    if opts.write_lockfile ~= false and not runner:has_errors() then
      require("lazy.manage.lock").update()
    end
  end)
end

---@param plugins? LazyPlugin[]
function M.clear(plugins)
  for _, plugin in pairs(plugins or Config.plugins) do
    plugin._.check = nil
    plugin._.outdated = nil
    plugin._.updates = nil
    plugin._.updated = nil
    plugin._.cloned = nil
    plugin._.dirty = nil
    -- clear finished tasks
    if plugin._.tasks then
      ---@param task LazyTask
      plugin._.tasks = vim.tbl_filter(function(task)
        return task:running() or task:has_errors()
      end, plugin._.tasks)
    end
  end
  require("lazy.manage.checker").report(false)
  vim.api.nvim_exec_autocmds("User", { pattern = "LazyRender", modeline = false })
end

return M
