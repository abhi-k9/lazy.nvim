local Config = require("lazy.core.config")
local Util = require("lazy.core.util")
local uv = vim.uv
local M = {}
local leases = {}

-- Never use a spec name as a relative path. On Windows, drive prefixes,
-- alternate streams and trailing dots/spaces can alias another entry.
function M.valid_name(name)
  return name ~= ""
    and name ~= "."
    and name ~= ".."
    and not name:find("[/%z]")
    and not (Util.is_win and (name:find("[\\:]") or name:find("[. ]$")))
end

function M.key(path)
  if Util.is_win then
    path = path:gsub("\\", "/"):gsub("^//%?/UNC/", "//"):gsub("^//%?/", "")
  end
  if Util.is_win or jit.os == "OSX" then
    return vim.fn.tolower(path)
  end
  return path
end

-- Private staging and recovery directories may belong to another editor.
function M.candidate(name)
  local key = M.key(name)
  return M.valid_name(name)
    and key ~= "readme"
    and not key:match("%.cloning%-%w%w%w%w%w%w$")
    and not key:match("^%.lazy%-clean%-")
    and not key:match("^%.lazy%-local%-")
    and not key:match("^lazy%.nvim%.tmp%-%d+%-")
end

-- Editors sharing a root need not share a spec (e.g. project .lazy.lua).
-- Publish a private, empty sibling for each occupied slot. Never write into
-- a checkout. Only the creating editor releases its lease on normal exit.
-- An interrupted editor leaves a visible guard for manual inspection.
function M.prefix(name)
  return ".lazy-local-" .. vim.fn.sha256(M.key(name)) .. "-"
end

function M.reserve(root, name)
  local template = root .. "/" .. M.prefix(name) .. "XXXXXX"
  if leases[template] then
    return
  end
  local fd, path = uv.fs_mkstemp(template)
  if not fd then
    Util.warn("Could not reserve " .. root .. "/" .. name .. " in other editors: " .. path)
    return
  end
  local original = uv.fs_fstat(fd)
  uv.fs_close(fd)
  leases[template] = path
  vim.api.nvim_create_autocmd("VimLeavePre", {
    once = true,
    callback = function()
      local stat = uv.fs_lstat(path)
      if
        original
        and stat
        and stat.dev == original.dev
        and stat.ino == original.ino
        and stat.size == 0
        and vim.deep_equal(stat.ctime, original.ctime)
      then
        uv.fs_unlink(path)
      end
    end,
  })
end

function M.leased(root, name)
  local pattern = M.prefix(name)
  local handle = assert(uv.fs_scandir(root))
  while true do
    local file, err = uv.fs_scandir_next(handle)
    if not file then
      assert(not err, err)
      return false
    end
    if vim.startswith(file, pattern) then
      return true
    end
  end
end

-- Protect both the entry used to reach a checkout and its physical home.
-- Resolve prefixes too: a missing leaf or an intervening link must not
-- expose the containing directory. No probes on a managed-only startup.
function M.protected(root)
  local dirs = Config.spec.local_dirs
  if not next(dirs) then
    return function()
      return false
    end
  end
  local names, seen = {}, {}
  local all = false
  local function reserve(base, path, leaf)
    base, path = M.key(base) .. "/", M.key(path) .. "/"
    if leaf and vim.startswith(base, path) then
      all = true
    elseif vim.startswith(path, base) then
      local name = path:sub(#base + 1):match("^[^/]+")
      if name then
        names[name] = true
      end
    end
  end
  local real, _, problem = uv.fs_realpath(root)
  if not real and problem ~= "ENOENT" then
    all = true
  end
  for dir in pairs(dirs) do
    reserve(root, dir, true)
    local path = dir
    while real and path and path ~= "" and (path == dir or not seen[path]) do
      seen[path] = true
      if Util.is_win and (path:match("^%a:$") or path:match("^//[^/]+$")) then
        break
      end
      local resolved, _, code = uv.fs_realpath(path)
      if resolved then
        reserve(real, resolved, path == dir)
      elseif code ~= "ENOENT" and code ~= "ENOTDIR" then
        all = true -- e.g. permission denied or a link cycle
      end
      path = path:match("^(.*)/[^/]+$")
    end
  end
  return function(name)
    return all or names[M.key(name)] == true
  end
end

return M
