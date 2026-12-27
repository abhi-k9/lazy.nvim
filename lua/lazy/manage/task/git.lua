local Async = require("lazy.async")
local Config = require("lazy.core.config")
local Git = require("lazy.manage.git")
local Lock = require("lazy.manage.lock")

local throttle = {}
throttle.running = 0
throttle.waiting = {} ---@type Async[]
throttle.timer = vim.uv.new_timer()

function throttle.next()
  throttle.running = 0
  while #throttle.waiting > 0 and throttle.running < Config.options.git.throttle.rate do
    ---@type Async
    local task = table.remove(throttle.waiting, 1)
    task:resume()
    throttle.running = throttle.running + 1
  end
  if throttle.running == 0 then
    throttle.timer:stop()
  end
end

function throttle.wait()
  if not Config.options.git.throttle.enabled then
    return
  end
  if not throttle.timer:is_active() then
    throttle.timer:start(0, Config.options.git.throttle.duration, vim.schedule_wrap(throttle.next))
  end
  local running = Async.running()
  if throttle.running < Config.options.git.throttle.rate then
    throttle.running = throttle.running + 1
  else
    table.insert(throttle.waiting, running)
    coroutine.yield("waiting")
    running:suspend()
    coroutine.yield("")
  end
end

---@param plugin LazyPlugin
local function cooldown(plugin)
  if not plugin._.last_check then
    return false
  end
  local delta = (vim.uv.now() - plugin._.last_check) / 1000
  return delta < Config.options.git.cooldown
end

---@type table<string, LazyTaskDef>
local M = {}

M.log = {
  ---@param opts {updated?:boolean, check?: boolean}
  skip = function(plugin, opts)
    if opts.check and plugin.pin and (plugin._.is_local or not Config.options.checker.check_pinned) then
      return true
    end
    if
      opts.updated and not (plugin._.updated and plugin._.updated.from and plugin._.updated.from ~= plugin._.updated.to)
    then
      return true
    end
    local stat = vim.uv.fs_stat(plugin.dir .. "/.git")
    return not (stat and stat.type == "directory")
  end,
  ---@async
  ---@param opts {args?: string[], updated?:boolean, check?:boolean}
  run = function(self, opts)
    local args = {
      "log",
      "--pretty=format:%h %s (%cr)",
      "--abbrev-commit",
      "--decorate",
      "--date=short",
      "--color=never",
      "--no-show-signature",
    }

    local info, target, advisory

    if opts.updated then
      local updated = self.plugin._.updated
      if not (updated and updated.from and updated.from ~= updated.to) then
        return
      end
      table.insert(args, updated.from .. ".." .. (updated.to or "HEAD"))
    elseif opts.check then
      if self.plugin._.check ~= opts then
        return
      end
      info = assert(Git.info(self.plugin.dir))
      target, advisory = Git.check_target(self.plugin, info)
      if not target or Git.eq(info, target) then
        return
      end
      assert(target.commit, "Cannot resolve Git target for " .. self.plugin.name)
      table.insert(args, info.commit .. ".." .. target.commit)
    else
      vim.list_extend(args, opts.args or Config.options.git.log)
    end

    self:spawn("git", {
      args = args,
      cwd = self.plugin.dir,
      env = opts.check and { GIT_NO_LAZY_FETCH = "1" } or nil,
      on_exit = function(ok, output)
        local state = self.plugin._
        if not ok or not opts.check or state.check ~= opts then
          return
        end
        -- Process output is available here even when headless streaming
        -- bypasses the task log. An ahead-only HEAD has no incoming history.
        local incoming = vim.trim(output) ~= ""
        if advisory then
          if incoming and Config.options.checker.check_pinned then
            state.outdated = true
            self:log("New upstream commits (pinned, review only)", vim.log.levels.INFO)
          end
        elseif not state.is_local or incoming then
          state.updates = { from = info, to = target }
        end
      end,
    })
  end,
}

M.clone = {
  skip = function(plugin)
    return plugin._.installed or plugin._.is_local
  end,
  ---@async
  run = function(self, opts)
    throttle.wait()
    local args = {
      "clone",
      self.plugin.url,
    }

    if Config.options.git.filter then
      args[#args + 1] = "--filter=blob:none"
    end

    if self.plugin.submodules ~= false then
      args[#args + 1] = "--recurse-submodules"
    end

    args[#args + 1] = "--origin=origin"

    -- If git config --global core.autocrlf is true on a Unix/Linux system, then the git clone
    -- process will lead to files with CRLF endings. Vi / vim / neovim cannot handle this.
    -- Force git to clone with core.autocrlf=false.
    args[#args + 1] = "-c"
    args[#args + 1] = "core.autocrlf=false"

    args[#args + 1] = "--progress"

    if self.plugin.branch then
      vim.list_extend(args, { "-b", self.plugin.branch })
    end

    local dir = self.plugin.dir
    if vim.uv.fs_lstat(dir) or vim.uv.fs_lstat(dir .. ".cloning") then
      return self:error("Inspect and move the incomplete checkout and any .cloning marker aside: " .. dir)
    end
    -- Keep interrupted clones out of the inventory. Checkout the requested
    -- revision in the private directory before making it visible to readers.
    local staging = require("lazy.manage.task.fs").stage(self.plugin)
    local stage = staging.path
    table.insert(args, stage)
    local ok, err = pcall(function()
      if not self:spawn("git", { args = args }) then
        return
      end
      local staged = vim.tbl_extend("force", self.plugin, { dir = stage, _ = { cloned = true } })
      setmetatable(staged, getmetatable(self.plugin))
      M.checkout.run(self, opts, staged)
      if self:has_errors() then
        return
      end
      local info = assert(Git.info(stage))
      assert(info.commit, "Missing commit in " .. stage)
      staging.verify()
      if vim.uv.fs_lstat(dir) then
        -- A concurrent publisher wins only if it installed the same checkout.
        local winner = Git.info(dir)
        assert(
          winner and winner.commit == info.commit and Git.get_origin(dir) == self.plugin.url,
          "Destination changed during installation: " .. dir
        )
      else
        assert(vim.uv.fs_rename(stage, dir))
        stage = nil
      end
      self.plugin._.cloned = true
      self.plugin._.installed = true
      self.plugin._.dirty = true
    end)
    if stage then
      staging.discard()
    end
    if not ok then
      error(err, 0)
    end
  end,
}

-- setup origin branches if needed
-- fetch will retrieve the data
M.branch = {
  skip = function(plugin)
    if not plugin._.installed or plugin._.is_local then
      return true
    end
    local branch = assert(Git.get_branch(plugin))
    return Git.get_commit(plugin.dir, branch, true)
  end,
  ---@async
  run = function(self)
    local args = {
      "remote",
      "set-branches",
      "--add",
      "origin",
      assert(Git.get_branch(self.plugin)),
    }

    self:spawn("git", {
      args = args,
      cwd = self.plugin.dir,
    })
  end,
}

-- A URL mismatch is not permission to delete a local checkout.
M.origin = {
  skip = function(plugin)
    if not plugin._.installed or plugin._.is_local then
      return true
    end
    -- Rerun a rejected check after repair. Task.new then replaces that
    -- failure without discarding unrelated errors (e.g. a failed build).
    for _, task in ipairs(plugin._.tasks or {}) do
      if task.name == "origin" and task:has_errors() then
        return false
      end
    end
    return Git.get_origin(plugin.dir) == plugin.url
  end,
  run = function(self)
    local origin = Git.get_origin(self.plugin.dir)
    if origin == self.plugin.url then
      return
    end
    self:error({
      "Unexpected Git origin in " .. self.plugin.dir,
      "  current: " .. (origin or "(missing)"),
      "  expected: " .. self.plugin.url,
      "Preserve local changes and review the remote, or move this checkout aside and reinstall.",
    })
  end,
}

M.status = {
  skip = function(plugin)
    return not plugin._.installed or plugin._.is_local
  end,
  ---@async
  run = function(self)
    self:spawn("git", {
      -- Check both the index and worktree. Git checks untracked collisions
      -- against the actual target during checkout.
      args = { "--no-optional-locks", "status", "--porcelain", "--untracked-files=no" },
      cwd = self.plugin.dir,
      on_exit = function(ok, output)
        if ok then
          local lines = vim.split(output, "\n", { trimempty = true })
          if #lines > 0 then
            local msg = { "You have local changes in `" .. self.plugin.dir .. "`:" }
            for _, line in ipairs(lines) do
              msg[#msg + 1] = "  * " .. line
            end
            msg[#msg + 1] = "Preserve these changes outside the plugin root before retrying."
            self:error(msg)
          end
        end
      end,
    })
  end,
}

-- fetches all needed origin branches
M.fetch = {
  skip = function(plugin)
    return not plugin._.installed or plugin._.is_local or cooldown(plugin)
  end,

  ---@async
  run = function(self)
    throttle.wait()
    local args = {
      "fetch",
      "--recurse-submodules",
      "--tags", -- also fetch remote tags
      "--force", -- overwrite existing tags if needed
      "--progress",
    }

    if self.plugin.submodules == false then
      table.remove(args, 2)
    end

    self:spawn("git", {
      args = args,
      cwd = self.plugin.dir,
      on_exit = function(ok)
        if ok then
          self.plugin._.last_check = vim.uv.now()
        end
      end,
    })
  end,
}

-- checkout to the target commit
-- branches will exists at this point, so so will the commit
M.checkout = {
  skip = function(plugin, opts)
    return not plugin._.installed or plugin._.is_local or (opts.installing and plugin._.cloned)
  end,

  ---@async
  ---@param opts {lockfile?:boolean, installing?:boolean}
  ---@param staged? LazyPlugin
  run = function(self, opts, staged)
    local plugin = staged or self.plugin
    throttle.wait()
    local info = assert(Git.info(plugin.dir))
    local target = assert(Git.get_target(plugin))

    -- if the plugin is pinned and we did not just clone it,
    -- then don't update
    if plugin.pin and not plugin._.cloned then
      target = info
    end

    local lock
    if opts.lockfile then
      -- restore to the lock if it exists
      lock = Lock.get(plugin)
      if lock then
        ---@diagnostic disable-next-line: cast-local-type
        target = lock
      end
    end

    -- don't run checkout if target is already reached.
    -- unless we just cloned, since then we won't have any data yet
    if info.commit and info.commit == target.commit and info.branch == target.branch then
      plugin._.updated = {
        from = info.commit,
        to = info.commit,
      }
      return
    end

    local args = {
      "checkout",
      "--progress",
      "--recurse-submodules",
    }

    if plugin.submodules == false then
      table.remove(args, 3)
    end

    -- The default checkout silently overwrites ignored files introduced
    -- as tracked paths by the incoming revision.
    table.insert(args, "--no-overwrite-ignore")
    if lock then
      table.insert(args, lock.commit)
    elseif target.tag then
      table.insert(args, "tags/" .. target.tag)
    elseif plugin.commit then
      table.insert(args, plugin.commit)
    else
      assert(target.commit, "Cannot resolve Git target for " .. plugin.name)
      table.insert(args, target.commit)
    end

    self:spawn("git", {
      args = args,
      cwd = plugin.dir,
      on_exit = function(ok)
        if ok then
          local new_info = assert(Git.info(plugin.dir))
          if not plugin._.cloned then
            local updated = {
              from = info.commit,
              to = new_info.commit,
            }
            plugin._.updated = updated
            if updated.from ~= updated.to then
              plugin._.dirty = true
            end
          end
        end
      end,
    })
  end,
}
return M
