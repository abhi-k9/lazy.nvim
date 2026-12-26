-- Exercise real checkouts in a separate editor with only file transport.
local root = vim.fn.tempname()
for _, name in ipairs({ "CONFIG", "STATE", "DATA", "CACHE" }) do
  vim.env["XDG_" .. name .. "_HOME"] = root .. "/" .. name
end
vim.go.loadplugins = true
vim.opt.rtp:prepend(vim.uv.cwd())
local dir = root .. "/plugins"
local remote = root .. "/source"
local file = root .. "/lazy-lock.json"
vim.fn.mkdir(dir, "p")
local function git(...)
  local r = vim.system({ "git", ... }, { text = true }):wait()
  assert(r.code == 0, r.stderr)
  return vim.trim(r.stdout)
end
local function head(path)
  return git("-C", path, "rev-parse", "HEAD")
end
local function commit(label)
  git("-C", remote, "-c", "user.name=Test", "-c", "user.email=test@example.org", "commit", "--allow-empty", "-m", label)
  return head(remote)
end
git("init", "-b", "main", remote)
local old = commit("old")
git("clone", remote, dir .. "/present")
local new = commit("new")
git("clone", "--bare", remote, remote .. ".git")
local data =
  vim.json.encode({ present = { branch = "main", commit = new }, missing = { branch = "main", commit = old } })
vim.fn.writefile({ data }, file, "b")
local lazy = require("lazy")
lazy.setup({
  root = dir,
  lockfile = file,
  local_spec = false,
  pkg = { enabled = false },
  rocks = { enabled = false },
  change_detection = { enabled = false },
  install = { write_lockfile = false },
  headless = { log = false, task = false, process = false },
  spec = {
    { name = "present", url = remote },
    { name = "missing", url = remote .. ".git" },
  },
})
assert(head(dir .. "/present") == old and head(dir .. "/missing") == old)
assert(table.concat(vim.fn.readfile(file, "b"), "\n") == data)
local runner = lazy.restore({ plugins = { "present" }, wait = true, show = false })
assert(not runner:has_errors() and head(dir .. "/present") == new)
assert(head(dir .. "/missing") == old)
local update = lazy.update({ plugins = { "missing" }, wait = true, show = false })
assert(not update:has_errors())
assert(vim.json.decode(table.concat(vim.fn.readfile(file))).missing.commit == new)
local plugin = require("lazy.core.config").plugins.missing
plugin.build = {
  "exit 5",
  function()
    error("continued after failure")
  end,
}
local failed = lazy.build({ plugins = { "missing" }, wait = true, show = false })
assert(failed:has_errors())
assert(require("lazy.manage.checker").has_errors())
assert(not plugin._.tasks[#plugin._.tasks]:output():find("continued after failure"))

-- A mismatched origin used to delete the checkout before testing its replacement.
local saved = plugin.dir .. "/personal"
vim.fn.writefile({ "mine" }, saved)
git("-C", plugin.dir, "remote", "set-url", "origin", root .. "/other")
local mismatch = lazy.update({ plugins = { "missing" }, wait = true, show = false })
assert(mismatch:has_errors())
assert(vim.fn.readfile(saved)[1] == "mine" and head(plugin.dir) == new)

-- A corrected origin usually skips the check. That must not keep an old
-- rejection alive in the plugin, checker or offline inventory.
assert(lazy.plugin_state("missing").has_errors)
git("-C", plugin.dir, "remote", "set-url", "origin", remote .. ".git")
local retry = lazy.update({ plugins = { "missing" }, wait = true, show = false })
assert(not retry:has_errors())
assert(lazy.plugin_state("missing").has_errors, "failed build must still be visible")
plugin = require("lazy.core.config").plugins.missing
plugin.build = function() end
assert(not lazy.build({ plugins = { "missing" }, wait = true, show = false }):has_errors())
assert(not lazy.plugin_state("missing").has_errors, "stale origin error after repair")
assert(not require("lazy.manage.checker").has_errors())

local test = { name = "broken", url = remote, dir = dir .. "/broken", _ = {} }
local Task = require("lazy.manage.task")
local clone = require("lazy.manage.task.git").clone
local function attempt()
  local task = Task.new(test, "clone", clone.run, { lockfile = true })
  task:wait()
  assert(task:has_errors(), task:output())
  assert(not test._.installed)
  assert(#vim.fn.glob(test.dir .. ".cloning-*", false, true) == 0)
end
vim.fn.writefile({ vim.json.encode({ broken = { branch = "main", commit = string.rep("a", 40) } }) }, file)
require("lazy.manage.lock").load(true)
attempt()
assert(not vim.uv.fs_stat(test.dir))
test.url = root .. "/absent"
attempt()
assert(not vim.uv.fs_stat(test.dir))
vim.fn.mkdir(test.dir, "p")
vim.fn.writefile({ "preserve" }, test.dir .. "/original")
attempt()
assert(vim.fn.readfile(test.dir .. "/original")[1] == "preserve")
io.write("verified")
