local Util = require("lazy.util")

---@class PackSpecDependency
---@field src string
---@field version? string

---@class PackSpec
---@field dependencies? table<string, string>|PackSpecDependency[]
---@field lazy? LazyPluginSpec
---
local M = {}

M.pkg_file = "pkg.json"

---@param plugin LazyPlugin
---@return LazyPkg?
function M.get(plugin)
  local file = Util.norm(plugin.dir .. "/" .. M.pkg_file)
  if not Util.file_exists(file) then
    return
  end
  ---@type PackSpec
  local pkg = Util.try(function()
    return vim.json.decode(Util.read_file(file))
  end, "`" .. M.pkg_file .. "` for **" .. plugin.name .. "** has errors:")

  if type(pkg) ~= "table" then
    return
  end

  ---@type LazySpec
  local ret = {}
  if type(pkg.dependencies) == "table" then
    for key, value in pairs(pkg.dependencies) do
      ---@type string?, string?
      local url, version = key, value
      if type(key) == "number" then
        -- `vim.pack` manifest: a list of `{ src, version? }` (see `:h vim.pack-manifest`)
        url, version = nil, nil
        if type(value) == "table" then
          url, version = value.src, value.version
        end
        -- a quoted version names a branch, tag or commit, which can't be told apart here
        if type(version) == "string" and version:match("^'.*'$") then
          Util.warn("Declare " .. tostring(url) .. " explicitly to select " .. version .. " from pkg.json")
          url = nil
        end
      end
      if type(url) == "string" and url ~= "" and (version == nil or type(version) == "string") then
        -- HACK: Add `.git` to github urls
        if url:find("github") and not url:match("%.git$") then
          url = url .. ".git"
        end
        ret[#ret + 1] = { url = url, version = version }
      end
    end
  end
  local p = pkg.lazy
  if type(p) == "table" then
    p.url = p.url or plugin.url
    p.dir = p.dir or plugin.dir
    ret[#ret + 1] = p
  end
  return {
    source = "lazy",
    file = M.pkg_file,
    spec = ret,
  }
end

return M
