local Config = require("lazy.core.config")
local Ownership = require("lazy.core.ownership")
local Util = require("lazy.core.util")
local uv = vim.uv
local M = {}

local function snapshot(root, name)
  local path = root .. "/" .. name
  local stat, err, code = uv.fs_lstat(path)
  if not stat and code == "ENOENT" then
    return
  end
  return { path = path, stat = stat, err = err, root = uv.fs_realpath(root) }
end

-- Take identities at discovery, not when a queued task eventually starts.
-- A new checkout or rocks tree at the same name belongs to somebody else.
function M.plan(name)
  assert(Ownership.candidate(name), "Invalid cleanup name: " .. name)
  return {
    plugin = snapshot(Config.options.root, name),
    rocks = snapshot(Config.options.rocks.root, name),
  }
end

local function same_directory(path, entry, modified)
  local before = assert(entry.stat, entry.err)
  local now = assert(uv.fs_lstat(path))
  assert(
    before.type == "directory"
      and now.type == "directory"
      and before.dev == now.dev
      and before.ino == now.ino
      and vim.deep_equal(before.birthtime, now.birthtime)
      and (modified or vim.deep_equal(before.ctime, now.ctime)),
    "Directory changed, inspect " .. path
  )
end

local function check(root, name, entry, modified)
  local path = root .. "/" .. name
  assert(Ownership.valid_name(name) and entry.path == path, "Unexpected directory: " .. path)
  local real = assert(uv.fs_realpath(root))
  assert(real == entry.root, "Root changed: " .. root)
  same_directory(path, entry, modified)
  assert(
    Ownership.key(assert(uv.fs_realpath(path))) == Ownership.key(real .. "/" .. name),
    "Redirected directory: " .. path
  )
  assert(not Ownership.protected(root)(name) and not Ownership.leased(root, name), "Local checkout under " .. path)
  local other = root == Config.options.root and Config.options.rocks.root or Config.options.root
  local sibling = uv.fs_realpath(other)
  if sibling then
    local target = Ownership.key(real .. "/" .. name) .. "/"
    local adjacent = Ownership.key(sibling) .. "/"
    assert(not vim.startswith(adjacent, target) and not vim.startswith(target, adjacent), "Overlapping roots: " .. path)
  end
  return Util.norm(real)
end

-- Only traverse a private directory. scandir types can be absent or stale,
-- and following a directory link (including a junction) would leave the tree.
local function remove(path, device)
  local stat = assert(uv.fs_lstat(path))
  if stat.type ~= "directory" then
    assert(uv.fs_unlink(path))
    return
  end
  assert(
    stat.dev == device and Ownership.key(assert(uv.fs_realpath(path))) == Ownership.key(path),
    "Unsafe directory: " .. path
  )
  local handle = assert(uv.fs_scandir(path))
  while true do
    local name, err = uv.fs_scandir_next(handle)
    if not name then
      assert(not err, err)
      break
    end
    assert(Ownership.valid_name(name), "Invalid child of " .. path)
    remove(path .. "/" .. name, device)
  end
  assert(uv.fs_rmdir(path))
end

-- Claim by rename, then verify what actually moved before the first unlink.
-- Another editor can reuse the old name immediately. A failure or crash
-- leaves the private sibling out of future inventories for manual recovery.
local function discard(root, name, entry, modified)
  local real = check(root, name, entry, modified)
  local private = Util.norm(assert(uv.fs_mkdtemp(real .. "/.lazy-clean-XXXXXX")))
  local moved = private .. "/" .. name
  local ok, err = uv.fs_rename(real .. "/" .. name, moved)
  if not ok then
    uv.fs_rmdir(private)
    error(err)
  end
  same_directory(moved, entry, true)
  assert(not Ownership.leased(real, name), "Local checkout moved to " .. moved)
  remove(moved, entry.stat.dev)
  assert(uv.fs_rmdir(private))
end

-- A clone can yield for a long time. Bind both publication and failed
-- clone cleanup to the private directory created by this task.
function M.stage(plugin)
  local root = Config.options.root
  assert(
    Ownership.candidate(plugin.name) and plugin.dir == root .. "/" .. plugin.name,
    "Invalid clone path: " .. plugin.dir
  )
  assert(not plugin._.is_local and not Ownership.protected(root)(plugin.name), "Local checkout: " .. plugin.dir)
  local path = Util.norm(assert(uv.fs_mkdtemp(plugin.dir .. ".cloning-XXXXXX")))
  local name = path:sub(#root + 2)
  local entry = assert(snapshot(root, name))
  return {
    path = path,
    verify = function()
      check(root, name, entry, true)
      assert(
        root == Config.options.root and not Ownership.protected(root)(plugin.name),
        "Clone destination changed: " .. plugin.dir
      )
    end,
    discard = function()
      discard(root, name, entry, true)
    end,
  }
end

-- Pin the rocks tree before yielding to LuaRocks. A failed build may only
-- clean this directory, never the plugin or a concurrent replacement.
function M.rocks(name)
  local root = Config.options.rocks.root
  assert(Ownership.candidate(name), "Invalid rocks name: " .. name)
  local path = root .. "/" .. name
  vim.fn.mkdir(path, "p")
  local entry = assert(snapshot(root, name))
  check(root, name, entry)
  return path, function()
    discard(root, name, entry, true)
  end
end

M.clean = {
  skip = function(plugin)
    return plugin._.is_local
  end,
  run = function(self, opts)
    opts = opts or {}
    local plugin = self.plugin
    local name = plugin.name
    local root, rocks = Config.options.root, Config.options.rocks.root
    assert(Ownership.candidate(name), "Invalid cleanup name: " .. name)
    local plan = plugin._.cleanup or (opts.selected or {})[name]
    assert(plan and plan.plugin and plugin.dir == root .. "/" .. name, "Unknown cleanup target: " .. plugin.dir)
    local current = Config.plugins[name]
    if plugin._.cleanup then
      assert(not current or current.dir ~= plugin.dir, "Plugin now in use: " .. plugin.dir)
    else
      assert(current and current.dir == plugin.dir and not current._.is_local, "Plugin changed: " .. plugin.dir)
    end
    assert(
      not Config.spec.ignore_installed[name] and not uv.fs_lstat(plugin.dir .. ".cloning"),
      "Reserved: " .. plugin.dir
    )
    if plan.rocks and not (current and current._.is_local) then
      check(root, name, plan.plugin)
      discard(rocks, name, plan.rocks)
    end
    discard(root, name, plan.plugin)
    plugin._.installed = false
  end,
}

return M
