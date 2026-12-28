local Config = require("lazy.core.config")
local Git = require("lazy.manage.git")
local uv = vim.uv
local M = {}

---@alias LazyLockfile table<string, {commit:string, branch:string}>
---@type LazyLockfile
M.lock = {}
M._loaded = false
local source, snapshot

local function target()
  local path = Config.options.lockfile
  local stat, err, code = uv.fs_lstat(path)
  if not stat then
    assert(code == "ENOENT", err)
    return path
  end
  -- Replace the target, never the user's symlink. Refuse dangling links.
  return stat.type == "link" and assert(uv.fs_realpath(path)) or path
end

local function read(path)
  local stat, err, code = uv.fs_stat(path)
  if not stat then
    assert(code == "ENOENT", err)
    return nil
  end
  assert(stat.type == "file", "Expected a regular lockfile: " .. path)
  local file = assert(io.open(path, "rb"))
  local data, read_err = file:read("*a")
  assert(file:close())
  return assert(data, read_err), stat
end

local function validate(name, pin)
  assert(
    type(name) == "string"
      and type(pin) == "table"
      and type(pin.branch) == "string"
      and pin.branch ~= ""
      and type(pin.commit) == "string"
      and #pin.commit >= 7
      and #pin.commit <= 64
      and pin.commit:match("^%x+$"),
    "Invalid lock entry for " .. tostring(name)
  )
end

function M.load(refresh)
  local path = target()
  if M._loaded and not refresh and path == source then
    return
  end
  local data = read(path)
  local lock = {}
  if data then
    local ok, parsed = pcall(vim.json.decode, data)
    assert(ok and type(parsed) == "table" and data:match("^%s*{"), "Invalid lockfile: " .. path)
    for name, pin in pairs(parsed) do
      validate(name, pin)
    end
    lock = parsed
  end
  source, snapshot, M.lock, M._loaded = path, data, lock, true
end

local function serialize(lock)
  local names = vim.tbl_keys(lock)
  table.sort(names)
  local lines = {}
  for _, name in ipairs(names) do
    local pin = lock[name]
    validate(name, pin)
    local encode = vim.json.encode
    lines[#lines + 1] = ([[  %s: { "branch": %s, "commit": %s }]]):format(
      encode(name),
      encode(pin.branch),
      encode(pin.commit)
    )
  end
  return "{\n" .. table.concat(lines, ",\n") .. "\n}\n"
end

local function replace(path, data)
  vim.fn.mkdir(vim.fn.fnamemodify(path, ":p:h"), "p")
  -- Exclusive creation also serializes cooperating writers. A crash leaves
  -- a visible sibling for inspection. Never remove another writer's file.
  local tmp = path .. ".lock"
  local fd = assert(uv.fs_open(tmp, "wx", 420))
  -- A stale-lock recovery can move this file and let another editor
  -- acquire its name while our descriptor is still open.
  local original = uv.fs_fstat(fd)
  local function owns_temp()
    local now = uv.fs_lstat(tmp)
    return original
      and now
      and now.type == "file"
      and now.dev == original.dev
      and now.ino == original.ino
      and vim.deep_equal(now.birthtime, original.birthtime)
  end
  local ok, err = pcall(function()
    assert(original, "Cannot identify lockfile transaction: " .. tmp)
    local current, stat = read(path)
    assert(current == snapshot and target() == path, "Lockfile changed on disk: " .. path)
    if stat then
      assert(uv.fs_access(path, "W"), "Read-only lockfile: " .. path)
      assert(uv.fs_fchmod(fd, stat.mode % 512))
    end
    local written, write_err = uv.fs_write(fd, data, 0)
    assert(written == #data, write_err or "Short lockfile write")
    assert(uv.fs_fsync(fd))
    local closing = fd
    fd = nil
    assert(uv.fs_close(closing))
    assert(target() == path and read(path) == current, "Lockfile changed during write: " .. path)
    assert(owns_temp(), "Lockfile transaction replaced: " .. tmp)
    assert(uv.fs_rename(tmp, path))
  end)
  if fd then
    uv.fs_close(fd)
  end
  if not ok then
    if owns_temp() then
      uv.fs_unlink(tmp)
    end
    error(err, 0)
  end
end

function M.update()
  M.load()
  local next_lock = {}
  for name, pin in pairs(M.lock) do
    if Config.spec.disabled[name] or Config.spec.ignore_installed[name] then
      next_lock[name] = pin
    end
  end
  for _, plugin in pairs(Config.plugins) do
    if not plugin._.is_local and plugin._.installed then
      local info = assert(Git.info(plugin.dir), "Missing Git information: " .. plugin.name)
      next_lock[plugin.name] = { branch = info.branch or Git.get_branch(plugin), commit = info.commit }
    end
  end
  -- Finish inspection and serialization before touching either disk or cache.
  local data = serialize(next_lock)
  if data ~= snapshot then
    replace(source, data)
  else
    assert(read(source) == snapshot, "Lockfile changed on disk: " .. source)
  end
  M.lock, snapshot = next_lock, data
end

---@param plugin LazyPlugin
---@return {commit:string, branch:string}?
function M.get(plugin)
  M.load()
  return M.lock[plugin.name]
end

return M
