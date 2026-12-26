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
io.stdout:write("verified")
