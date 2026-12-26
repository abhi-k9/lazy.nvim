-- Real commands, including the inventory built during startup and the
-- install/reload between clean and update. Never use a personal checkout.
local uv = vim.uv
local mode = arg[1]
local base = arg[2] or vim.fn.tempname()
for _, name in ipairs({ "CONFIG", "STATE", "DATA", "CACHE" }) do
  vim.env["XDG_" .. name .. "_HOME"] = base .. "/" .. mode .. "/" .. name
end
vim.env.LAZY_LITERAL = "expanded"
vim.go.loadplugins = true
vim.opt.rtp:prepend(uv.cwd())
local Util = require("lazy.core.util")
local lazy = require("lazy")
base = Util.norm(base)
local root = base .. "/plugins"
local rocks = base .. "/rocks"
local lock = base .. "/lock.json"

local function write(path, text)
  assert(vim.fn.writefile({ text }, path, "b") == 0)
end
local function read(path)
  return table.concat(vim.fn.readfile(path, "b"), "\n")
end
local function git(dir, ...)
  local r = vim.system({ "git", "-C", dir, ... }, { text = true }):wait()
  assert(r.code == 0 and r.signal == 0, r.stderr)
  return r.stdout
end
local function mkdir(path)
  vim.fn.mkdir(path, "p")
  return path
end
local function link(target, path)
  assert(uv.fs_symlink(target, path, { dir = true, junction = Util.is_win ~= nil }))
end

local checks = {}
local function checkout(dir, dirty)
  mkdir(dir)
  git(dir, "init", "-b", "main")
  write(dir .. "/tracked", "original")
  git(dir, "add", "tracked")
  git(dir, "-c", "user.name=Test", "-c", "user.email=test@example.org", "commit", "-m", "initial")
  if dirty then
    write(dir .. "/tracked", "staged")
    git(dir, "add", "tracked")
    write(dir .. "/tracked", "working")
    write(dir .. "/private", "untracked")
    local index = git(dir, "ls-files", "--stage")
    local status = git(dir, "status", "--porcelain")
    local head = git(dir, "rev-parse", "HEAD")
    checks[#checks + 1] = function()
      assert(uv.fs_stat(dir), "deleted " .. dir)
      assert(read(dir .. "/tracked") == "working" and read(dir .. "/private") == "untracked")
      assert(git(dir, "rev-parse", "HEAD") == head and git(dir, "ls-files", "--stage") == index)
      assert(git(dir, "show", ":tracked") == "staged" and git(dir, "status", "--porcelain") == status)
    end
  end
  return dir
end

local function setup(spec)
  lazy.setup({
    root = root,
    lockfile = lock,
    spec = spec,
    defaults = { lazy = true },
    dev = {
      fallback = true,
      path = function(plugin)
        return root .. "/dev/" .. plugin.name
      end,
    },
    install = { missing = true, write_lockfile = false },
    rocks = { root = rocks, enabled = false },
    pkg = { enabled = false },
    local_spec = false,
    headless = { log = false, task = false, process = false },
    change_detection = { enabled = false },
  })
end

if mode == "owner" then
  setup({ { name = "mine", dir = root .. "/shared" } })
  write(base .. "/ready", "ready")
  assert(vim.wait(30000, function()
    return uv.fs_stat(base .. "/done") ~= nil
  end))
  return
end

local Config = require("lazy.core.config")
local Plugin = require("lazy.core.plugin")
local function clean(plugins, failed)
  local runner = lazy.clean({ plugins = plugins, wait = true, show = false })
  assert(not runner:is_running() and runner:has_errors() == failed, "unexpected cleanup result")
end

if mode == "races" then
  local shared = checkout(root .. "/shared", true)
  local old = mkdir(root .. "/old")
  local saved = checkout(base .. "/saved", true)
  local rock = mkdir(rocks .. "/old")
  write(rock .. "/keep", "rocks")
  setup({})
  write(lock, "{}")
  local owner =
    vim.system({ vim.v.progpath, "-u", "NONE", "-i", "NONE", "-l", "tests/fixtures/cleanup.lua", "owner", base })
  assert(vim.wait(15000, function()
    return uv.fs_stat(base .. "/ready") ~= nil
  end))
  assert(uv.fs_rename(old, base .. "/previous"))
  link(saved, old)
  clean(nil, true)
  assert(read(lock) == "{}" and read(rock .. "/keep") == "rocks" and uv.fs_stat(shared))
  write(base .. "/done", "done")
  local result = owner:wait(15000)
  assert(result.signal == 0 and result.code == 0, result.stderr)

  local Fs = require("lazy.manage.task.fs")
  local Ownership = require("lazy.core.ownership")
  assert(not Ownership.leased(root, "shared"))
  assert(not pcall(Fs.rocks, "../saved"))
  local path, cleanup = Fs.rocks("build")
  write(path .. "/artifact", "discard")
  cleanup()
  assert(not uv.fs_stat(path))
  local replaced, abort = Fs.rocks("replaced")
  assert(uv.fs_rename(replaced, base .. "/previous-rocks"))
  checkout(replaced, true)
  assert(not pcall(abort))
  local stage = Fs.stage({ dir = root .. "/staged", name = "staged", _ = {} })
  assert(uv.fs_rename(stage.path, base .. "/previous-stage"))
  link(saved, stage.path)
  assert(not pcall(stage.verify) and not pcall(stage.discard))
  assert(uv.fs_lstat(stage.path).type == "link")

  -- The previous editor released its guard. Replacing an ordinary
  -- directory with another ordinary directory must also invalidate a plan.
  local swapped = mkdir(root .. "/swapped")
  local missing = mkdir(root .. "/future")
  Config.options.spec = { { dir = shared }, { dir = missing .. "/missing", name = "missing" } }
  Plugin.load()
  assert(Config.plugins.missing._.is_local and not Config.plugins.missing._.installed)
  local install = lazy.install({ wait = true, show = false })
  assert(install:has_errors() and not uv.fs_stat(root .. "/missing"))
  assert(uv.fs_rename(swapped, base .. "/original"))
  checkout(swapped, true)
  clean(nil, true)
  assert(read(lock) == "{}" and uv.fs_stat(missing))

  -- Error propagation and interrupted cleanup. Only the private tree
  -- remains, even if a new installation reuses the name mid-clean.
  local doomed = mkdir(root .. "/doomed")
  write(doomed .. "/stop", "recover")
  Config.options.spec = { { dir = shared }, { dir = swapped } }
  Plugin.load()
  local unlink = uv.fs_unlink
  local recovery
  uv.fs_unlink = function(path)
    if path:sub(-5) == "/stop" then
      recovery = path
      mkdir(doomed)
      write(doomed .. "/new", "winner")
      return nil, "injected unlink failure"
    end
    return unlink(path)
  end
  clean(nil, true)
  uv.fs_unlink = unlink
  assert(read(recovery) == "recover" and read(lock) == "{}")
  Config.options.spec = { { dir = shared }, { dir = swapped }, { dir = doomed } }
  Plugin.load()
  clean(nil, false)
  assert(read(doomed .. "/new") == "winner" and read(recovery) == "recover")
else
  local same = checkout(root .. "/same", true)
  local other = checkout(root .. "/other", true)
  local nested = checkout(root .. "/parent/nested", true)
  local explicit = checkout(root .. "/explicit", true)
  local literal = "space [ab] α # % $LAZY_LITERAL"
  checkout(root .. "/" .. literal, true)
  checkout(root .. "/dev/function", true)
  checkout(root .. "/inactive/child", true)
  checkout(root .. "/optional", true)
  checkout(root .. "/conditional", true)
  checkout(root .. "/conditional-dep", true)
  mkdir(root .. "/managed-condition")
  mkdir(root .. "/optional-managed")
  checkout(root .. "/alias-target", true)
  link(root .. "/alias-target", base .. "/alias")
  link(other, mkdir(root .. "/container") .. "/link")
  local remote = checkout(base .. "/source")
  local unused = checkout(root .. "/unused")
  local outside = checkout(base .. "/external", true)
  link(outside, unused .. "/link")
  mkdir(rocks .. "/unused")
  mkdir(root .. "/pending.cloning-abc123")
  mkdir(root .. "/lazy.nvim.tmp-123-456")
  mkdir(root .. "/partial")
  write(root .. "/partial.cloning", "")
  mkdir(root .. "/disabled")
  mkdir(root .. "/spare")
  assert(uv.chdir(base))
  setup({
    { name = "same", dir = same, dev = true },
    { name = "renamed", dir = other, dev = true },
    { name = "nested", dir = nested, dev = true },
    { name = "plain", dir = explicit },
    { name = "shared", dir = explicit .. "/." },
    { name = "literal", dir = "plugins/spare/../" .. literal },
    { "test/function", dev = true },
    { name = "fallback", url = remote, dev = true },
    { name = "inactive", dir = root .. "/inactive/child", enabled = false },
    { name = "optional", dir = root .. "/optional", optional = true },
    { name = "conditional", dir = root .. "/conditional", cond = false },
    { "test/disabled", enabled = false },
    { "test/optional-managed", optional = true },
    { "test/managed-condition", cond = false, dependencies = { "test/conditional-dep" } },
    { name = "alias", dir = base .. "/alias" },
    { name = "via-link", dir = root .. "/container/link" },
  })
  assert(uv.chdir(root))
  vim.cmd("Lazy! " .. mode)
  assert(not uv.fs_stat(unused) and not uv.fs_stat(rocks .. "/unused") and not uv.fs_stat(root .. "/disabled"))
  assert(uv.fs_stat(root .. "/pending.cloning-abc123") and uv.fs_stat(root .. "/partial"))
  assert(uv.fs_stat(root .. "/lazy.nvim.tmp-123-456") and uv.fs_stat(root .. "/container/link"))
  assert(
    uv.fs_stat(root .. "/spare")
      and uv.fs_stat(root .. "/managed-condition")
      and not uv.fs_stat(root .. "/optional-managed")
  )
  for name, plugin in pairs(Config.plugins) do
    if name ~= "fallback" then
      assert(plugin._.installed and plugin._.is_local, name)
    end
  end
  assert(not Config.plugins.fallback._.is_local and Config.plugins.fallback._.installed)
  local pins = vim.json.decode(read(lock))
  assert(vim.tbl_count(pins) == 1 and pins.fallback.commit == vim.trim(git(remote, "rev-parse", "HEAD")))
  clean({ "same", "plain", "function" }, false)
  clean({ "fallback" }, false)
  assert(not uv.fs_stat(root .. "/fallback"))
end

for _, verify in ipairs(checks) do
  verify()
end
io.write("verified")
