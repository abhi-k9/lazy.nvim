local Config = require("lazy.core.config")
local Git = require("lazy.manage.git")
local Manage = require("lazy.manage")
local Plugin = require("lazy.core.plugin")
local State = require("lazy.state")
local Util = require("lazy.util")

local M = {}

M.running = false
M.updated = {}
M.reported = {}

function M.start()
  M.fast_check()
  if M.schedule() > 0 and not M.has_errors() then
    Manage.log({
      clear = false,
      show = false,
      check = true,
      concurrency = Config.options.checker.concurrency,
    })
  end
end

function M.schedule()
  State.read() -- update state
  local next_check = State.checker.last_check + Config.options.checker.frequency - os.time()
  next_check = math.max(next_check, 0)
  vim.defer_fn(M.check, next_check * 1000)
  return next_check
end

-- Only the opt-in advisory case needs to walk local history. Different
-- hashes alone could mean HEAD is ahead of the remote.
local function cached_result(plugin)
  if
    not plugin._.installed
    or Plugin.has_errors(plugin)
    or (plugin.pin and not Config.options.checker.check_pinned)
  then
    return
  end
  local info = Git.info(plugin.dir)
  if not (info and info.commit) then
    return
  end
  local target, advisory = Git.check_target(plugin, info)
  if not target or not target.commit or Git.eq(info, target) then
    return
  end
  if not advisory then
    return { from = info, to = target }
  end
  if Git.count(plugin.dir, info.commit, target.commit) > 0 then
    return nil, true
  end
end

---@param opts? {report:boolean} report defaults to true
function M.fast_check(opts)
  opts = opts or {}
  for _, plugin in pairs(Config.plugins) do
    local state = plugin._
    -- Never replace a running fetch/log with cached refs. Even a local
    -- lookup can yield to a newer check while resolving tags or history.
    if not state.check and not state.is_local then
      local owner = {}
      state.check = owner
      local ok, updates, outdated = pcall(cached_result, plugin)
      if state.check == owner then
        state.check = nil
        state.updates = ok and updates or nil
        state.outdated = ok and outdated or nil
      end
    end
  end
  M.report(opts.report ~= false)
end

function M.has_errors()
  for _, plugin in pairs(Config.plugins) do
    if Plugin.has_errors(plugin) then
      return true
    end
  end
  return false
end

function M.check()
  State.checker.last_check = os.time()
  State.write() -- update state
  if M.has_errors() then
    M.schedule()
  else
    Manage.check({
      clear = false,
      show = false,
      concurrency = Config.options.checker.concurrency,
    }):wait(function()
      M.report(true)
      M.schedule()
    end)
  end
end

---@param notify? boolean
function M.report(notify)
  local lines = {}
  local announce = notify and Config.options.checker.notify and not Config.headless()
  M.updated = {}
  for _, plugin in pairs(Config.plugins) do
    -- Statusline counts remain actionable. A pinned result is informational.
    if plugin._.updates then
      table.insert(M.updated, plugin.name)
    end
    if announce and (plugin._.updates or plugin._.outdated) and not vim.tbl_contains(M.reported, plugin.name) then
      local suffix = plugin._.outdated and " (pinned, review only)" or ""
      table.insert(lines, "- **" .. plugin.name .. "**" .. suffix)
      table.insert(M.reported, plugin.name)
    end
  end
  if #lines > 0 then
    table.insert(lines, 1, "# Plugin Updates")
    Util.info(lines)
  end
end

return M
