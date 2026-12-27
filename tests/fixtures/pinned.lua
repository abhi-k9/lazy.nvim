-- Use local transport even for the background fetch. Each plugin gets its own
-- clone so attached, detached and unavailable branches can coexist.
local root = vim.fs.normalize(vim.fn.tempname())
for _, name in ipairs({ "CONFIG", "STATE", "DATA", "CACHE" }) do
  vim.env["XDG_" .. name .. "_HOME"] = root .. "/" .. name
end
vim.go.loadplugins = true
vim.opt.rtp:prepend(vim.uv.cwd())
local plugins, remote, lock = root .. "/plugins", root .. "/source", root .. "/lazy-lock.json"
vim.fn.mkdir(plugins, "p")
local function git(dir, ...)
  local r = vim.system({ "git", "-C", dir, ... }, { text = true }):wait()
  assert(r.code == 0, r.stderr)
  return vim.trim(r.stdout)
end
local function commit(label)
  git(remote, "-c", "user.name=Test", "-c", "user.email=test@example.org", "commit", "--allow-empty", "-m", label)
  return git(remote, "rev-parse", "HEAD")
end
git(root, "init", "-b", "main", remote)
local old = commit("first")
git(remote, "tag", "v1.0.0")
git(remote, "branch", "stable")
local specs = {
  frozen = { pin = true },
  fixed = { commit = old },
  both = { commit = old, pin = true },
  release = { tag = "v1.0.0", pin = true },
  tag = { tag = "v1.0.0" },
  stable = { pin = true, branch = "stable" },
  version = { version = "^1.0.0" },
  constrained = { version = "^1.0.0", pin = true },
  ordinary = {},
  development = { dev = true },
  personal = { dir = root .. "/personal" },
}
local spec = {}
for name, opts in pairs(specs) do
  opts.name, opts.url = name, root .. "/" .. name .. ".git"
  table.insert(spec, opts)
  local dir = opts.dir or (opts.dev and root or plugins) .. "/" .. name
  git(root, "clone", remote, dir)
  git(dir, "remote", "set-url", "origin", opts.url)
  if name ~= "ordinary" then
    git(dir, "checkout", "--detach", old)
  end
end
local next_release = commit("release")
git(remote, "tag", "v1.1.0")
local tip = commit("incoming")
git(remote, "tag", "v2.0.0")
for _, opts in pairs(specs) do
  git(root, "clone", "--bare", remote, opts.url)
end
local bytes = vim.json.encode({ frozen = { branch = "main", commit = tip } })
vim.fn.writefile({ bytes }, lock, "b")
local lazy = require("lazy")
lazy.setup({
  spec = spec,
  root = plugins,
  dev = { path = root },
  lockfile = lock,
  local_spec = false,
  pkg = { enabled = false },
  rocks = { enabled = false },
  change_detection = { enabled = false },
  install = { missing = false, write_lockfile = false },
  checker = { enabled = false, check_pinned = true },
  headless = { colors = false, log = false, task = false, process = false },
})
local Checker = require("lazy.manage.checker")
local Config = require("lazy.core.config")
local Manage = require("lazy.manage")
local p = Config.plugins
local function check(names, failure)
  local run = lazy.check({ plugins = names, wait = true, show = false })
  assert(run:has_errors() == (failure or false), vim.inspect(names))
end
local function state(name, expected)
  local s = p[name]._
  local actual = s.updates and "update" or s.outdated and "outdated" or "none"
  assert(expected == actual and not (s.updates and s.outdated), name .. " expected " .. expected .. ", got " .. actual)
end
local pins = { "frozen", "fixed", "both", "release", "tag", "constrained" }
local names = vim.tbl_keys(specs)
assert(p.personal._.is_local and p.development._.is_local)
Checker.fast_check()
state("frozen", "none") -- the remote-tracking branch has not been fetched
check(names)
state("stable", "none")
state("ordinary", "update")
state("version", "update")
assert(p.version._.updates.to.commit == next_release)
state("development", "none")
state("personal", "none")
local function pinned()
  for _, name in ipairs(pins) do
    state(name, "outdated")
    local public = lazy.plugin_state(name)
    assert(public.outdated and not public.has_updates)
    assert(not vim.tbl_contains(Checker.updated, name))
  end
  assert(lazy.plugin_state("ordinary").has_updates)
  assert(vim.tbl_contains(Checker.updated, "ordinary"))
end
pinned()
local function section(plugin)
  for _, item in ipairs(require("lazy.view.sections")) do
    if item.filter(plugin) then
      return item.title
    end
  end
end
assert(section(p.frozen) == "Outdated")
assert(section(p.ordinary) == "Updates")
local function unchanged()
  for name in pairs(specs) do
    assert(git(p[name].dir, "rev-parse", "HEAD") == old, name)
  end
  assert(table.concat(vim.fn.readfile(lock, "b"), "\n") == bytes)
end
unchanged()
Config.options.checker.check_pinned = false
Checker.fast_check()
for _, name in ipairs(pins) do
  state(name, "none")
end
check(names)
for _, name in ipairs(pins) do
  state(name, "none")
end
state("ordinary", "update")
Config.options.checker.check_pinned = true

-- Cached checks work offline. Move the remote away and ensure a failed fetch
-- clears the advisory even though its tracking ref is still present.
local origin = p.frozen.url
assert(vim.uv.fs_rename(origin, origin .. ".away"))
Checker.fast_check()
pinned()
local bg = Manage.log({ check = true, clear = false, show = false, plugins = { "frozen" }, wait = true })
assert(not bg:has_errors())
state("frozen", "outdated")
check({ "frozen" }, true)
state("frozen", "none")
Checker.fast_check()
state("frozen", "none")
assert(vim.uv.fs_rename(origin .. ".away", origin))
Config.options.headless.process, Config.options.headless.log = true, true
vim.cmd("Lazy! check frozen")
Config.options.headless.process, Config.options.headless.log = false, false
state("frozen", "outdated")
assert(not Checker.has_errors())

-- Test the actual automatic path without leaving a periodic timer behind.
local scheduled = false
Checker.schedule = function()
  scheduled = true
  return 0
end
Checker.check()
assert(vim.wait(20000, function()
  return scheduled
end))
pinned()
local Util = require("lazy.util")
local headless, info = Config.headless, Util.info
local announcement
Config.headless = function()
  return false
end
Util.info = function(lines)
  announcement = table.concat(lines, "\n")
end
Checker.report(true)
Config.headless, Util.info = headless, info
assert(announcement:find("**frozen** (pinned, review only)", 1, true))

-- A superseded check cannot replace a newer result or undo a clear.
local function start()
  return Manage.log({ check = true, clear = false, show = false, plugins = { "frozen" } })
end
Manage.clear({ p.ordinary })
assert(not vim.tbl_contains(Checker.updated, "ordinary"))
local first = start()
Manage.clear({ p.frozen })
first:wait()
state("frozen", "none")
-- Clear the plugin after the real Git process exits but before it publishes.
local Task = require("lazy.manage.task")
local spawn = Task.spawn
local reached = false
function Task:spawn(cmd, opts)
  if self.name == "log" and self.plugin == p.frozen then
    local publish = opts.on_exit
    opts.on_exit = function(...)
      reached = true
      Manage.clear({ p.frozen })
      publish(...)
    end
  end
  return spawn(self, cmd, opts)
end
start():wait()
Task.spawn = spawn
assert(reached)
state("frozen", "none")
local second = start()
p.frozen.branch = "absent"
check({ "frozen" })
second:wait()
state("frozen", "none")
Checker.fast_check()
state("frozen", "none")
p.frozen.branch = nil
unchanged()

-- Move these fixture checkouts explicitly. A fixed spec that differs from
-- HEAD is installable, but a pin at or ahead of the tip has no incoming log.
git(p.frozen.dir, "checkout", "--detach", tip)
git(p.fixed.dir, "checkout", "--detach", tip)
git(p.constrained.dir, "checkout", "--detach", next_release)
check({ "frozen", "fixed", "constrained" })
state("frozen", "none")
state("fixed", "update")
state("constrained", "none")
assert(p.fixed._.updates.to.commit == old)
git(p.frozen.dir, "update-ref", "refs/remotes/origin/main", old)
Checker.fast_check()
state("frozen", "none")
state("constrained", "none")
assert(table.concat(vim.fn.readfile(lock, "b"), "\n") == bytes)
io.write("verified")
