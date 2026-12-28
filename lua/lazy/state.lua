local Config = require("lazy.core.config")
local Util = require("lazy.util")

---@type LazyState
local M = {}

---@class LazyState
---@field checker { last_check: number }
local data

local function object(value)
  if type(value) == "table" and not Util.is_list(value) then
    return value
  end
  return {}
end

function M.read()
  -- A missing or partially written cache must not retain the previous
  -- profile's timestamp. Preserve unknown fields on valid JSON objects.
  local ok, saved = pcall(function()
    return vim.json.decode(Util.read_file(Config.options.state))
  end)
  data = object(ok and saved)
  data.checker = object(data.checker)
  local last = data.checker.last_check
  if type(last) ~= "number" or last < 0 or last > os.time() or last % 1 ~= 0 then
    data.checker.last_check = 0
  end
end

function M.write()
  vim.fn.mkdir(vim.fn.fnamemodify(Config.options.state, ":p:h"), "p")
  Util.write_file(Config.options.state, vim.json.encode(data))
end

function M.__index(_, key)
  if not data then
    M.read()
  end
  return data[key]
end

function M.__setindex(_, key, value)
  if not data then
    M.read()
  end
  ---@diagnostic disable-next-line: no-unknown
  data[key] = value
end

return setmetatable(M, M)
