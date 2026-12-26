local Async = require("lazy.async")
local Config = require("lazy.core.config")

---@diagnostic disable-next-line: no-unknown
local uv = vim.uv

---@class ProcessOpts
---@field args string[]
---@field cwd? string
---@field on_line? fun(line:string)
---@field on_exit? fun(ok:boolean, output:string)
---@field on_data? fun(data:string, is_stderr?:boolean)
---@field timeout? number
---@field env? table<string,string>

local M = {}

---@type table<uv_process_t, LazyProcess>
M.running = setmetatable({}, { __mode = "k" })

---@class LazyProcess: Async
---@field handle? uv_process_t
---@field pid? number
---@field cmd string
---@field opts ProcessOpts
---@field timeout? uv_timer_t
---@field escalation? uv_timer_t
---@field cancelled? boolean
---@field read_error? string
---@field timedout? boolean
---@field data string
---@field check? uv_check_t
---@field code? number
---@field signal? number
local Process = setmetatable({}, { __index = Async.Async })

---@param cmd string|string[]
---@param opts? ProcessOpts
function Process.new(cmd, opts)
  local self = setmetatable({}, { __index = Process })
  ---@async
  Process.init(self, function()
    self:_run()
  end)
  opts = opts or {}
  opts.args = opts.args or {}
  if type(cmd) == "table" then
    self.cmd = cmd[1]
    vim.list_extend(opts.args, vim.list_slice(cmd, 2))
  else
    self.cmd = cmd
  end
  opts.timeout = opts.timeout or (Config.options.git and Config.options.git.timeout * 1000)
  -- make sure the cwd is valid
  if not opts.cwd and type(uv.cwd()) ~= "string" then
    opts.cwd = uv.os_homedir()
  end
  opts.on_line = opts.on_line and vim.schedule_wrap(opts.on_line) or nil
  opts.on_data = opts.on_data and vim.schedule_wrap(opts.on_data) or nil
  self.data = ""
  self.opts = opts
  self.code = 1
  self.signal = 0
  return self
end

local function close(handle)
  if handle and not handle:is_closing() then
    handle:close()
  end
end

---@async
function Process:_run()
  local stdout = assert(uv.new_pipe())
  local stderr = assert(uv.new_pipe())
  -- Exit and the two EOFs can arrive in any order. Never discard the last
  -- writes or resume the task twice. Keep the guard until all three finish.
  local exited, finished = false, false
  local function finish()
    if exited and stdout:is_closing() and stderr:is_closing() and not finished then
      finished = true
      close(self.timeout)
      M.running[self.handle] = nil
      self:resume()
    end
  end
  local function read(pipe, is_stderr)
    pipe:read_start(function(err, data)
      if err or not data then
        close(pipe)
        if err then
          self.read_error = err
        end
        finish()
      else
        self:on_data(nil, data, is_stderr)
      end
    end)
  end
  local ok, handle, err = pcall(uv.spawn, self.cmd, {
    stdio = { nil, stdout, stderr },
    args = self.opts.args,
    cwd = self.opts.cwd,
    env = self:env(),
  }, function(code, signal)
    self.code, self.signal = code, signal
    exited = true
    close(self.escalation)
    close(self.handle)
    finish()
  end)
  if ok and handle then
    self.handle = handle
    M.running[handle] = self
    read(stdout, false)
    read(stderr, true)
    if self.opts.timeout then
      self.timeout = assert(uv.new_timer())
      self.timeout:start(self.opts.timeout, 0, function()
        self.timedout = true
        self:kill()
        -- Descendants may still hold a copy of the parent's pipe.
        close(stdout)
        close(stderr)
        finish()
      end)
    end
    self:suspend()
  else
    close(stdout)
    close(stderr)
    self.data = "Failed to spawn process " .. self.cmd .. ": " .. tostring(ok and err or handle)
  end
  self:on_exit()
end

function Process:success()
  return self.code == 0 and self.signal == 0 and not self.cancelled and not self.timedout and not self.read_error
end

function Process:on_exit()
  -- Match complete records, including the final unterminated line, in one
  -- pass. Searching for a missing CR at every byte was quadratic on long lines.
  if self.data:find("\r", 1, true) then
    self.data = (self.data .. "\n")
      :gsub("[^\r\n]*[\r\n]", function(line)
        return line:sub(-1) == "\r" and "" or line
      end)
      :sub(1, -2)
  end
  if self.read_error then
    self.data = self.data .. "\n" .. self.read_error
  end
  if self.timedout then
    self.data = self.data .. "\n" .. "Process was killed because it reached the timeout"
  elseif self.signal ~= 0 then
    self.data = self.data
      .. "\n"
      .. "Process was killed with SIG"
      .. (M.signals[self.signal] or tostring(self.signal)):upper()
  end
  if self.opts.on_exit then
    self.opts.on_exit(self:success(), self.data)
  end
end

function Process:env()
  ---@type table<string, string>
  local env = vim.tbl_extend("force", {
    GIT_SSH_COMMAND = "ssh -oBatchMode=yes",
  }, uv.os_environ(), self.opts.env or {})
  for _, key in ipairs({
    "GIT_DIR",
    "GIT_WORK_TREE",
    "GIT_INDEX_FILE",
    "GIT_COMMON_DIR",
    "GIT_OBJECT_DIRECTORY",
    "GIT_ALTERNATE_OBJECT_DIRECTORIES",
    "GIT_IMPLICIT_WORK_TREE",
    "GIT_PREFIX",
    "GIT_GRAFT_FILE",
    "GIT_SHALLOW_FILE",
    "GIT_REPLACE_REF_BASE",
    "GIT_QUARANTINE_PATH",
    "GIT_NAMESPACE",
  }) do
    env[key] = nil
  end
  env.GIT_TERMINAL_PROMPT = "0"

  ---@type string[]
  local env_flat = {}
  for k, v in pairs(env) do
    env_flat[#env_flat + 1] = k .. "=" .. v
  end
  return env_flat
end

---@param signals uv.aliases.signals|uv.aliases.signals[]|nil
function Process:kill(signals)
  if not self.handle or self.handle:is_closing() or self.escalation then
    return
  end
  signals = signals or { "sigterm", "sigkill" }
  signals = type(signals) == "table" and signals or { signals }
  self.cancelled = true
  local index = 1
  local function send()
    if self.handle:is_closing() or not signals[index] then
      close(self.escalation)
      return
    end
    self.handle:kill(signals[index])
    index = index + 1
    if not signals[index] then
      close(self.escalation)
    end
  end
  if #signals > 1 then
    self.escalation = assert(uv.new_timer())
    self.escalation:start(1000, 1000, send)
  end
  send()
end

---@param err? string
---@param data? string
---@param is_stderr? boolean
function Process:on_data(err, data, is_stderr)
  assert(not err, err)
  if not data then
    return
  end

  if self.opts.on_data then
    self.opts.on_data(data, is_stderr)
  end
  self.data = self.data .. data:gsub("\r\n", "\n")
  if self.opts.on_line then
    local tail = self.data:reverse():match("^%s*([^\r\n]*)")
    self.opts.on_line(vim.trim(tail:reverse()))
  end
end

M.signals = {
  "hup",
  "int",
  "quit",
  "ill",
  "trap",
  "abrt",
  "bus",
  "fpe",
  "kill",
  "usr1",
  "segv",
  "usr2",
  "pipe",
  "alrm",
  "term",
  "chld",
  "cont",
  "stop",
  "tstp",
  "ttin",
  "ttou",
  "urg",
  "xcpu",
  "xfsz",
  "vtalrm",
  "prof",
  "winch",
  "io",
  "pwr",
  "emt",
  "sys",
  "info",
}

---@param cmd string|string[]
---@param opts? ProcessOpts
function M.spawn(cmd, opts)
  return Process.new(cmd, opts)
end

function M.abort()
  for _, proc in pairs(M.running) do
    proc:kill()
  end
end

---@async
---@param cmd string|string[]
---@param opts? ProcessOpts
function M.exec(cmd, opts)
  opts = opts or {}
  local proc = M.spawn(cmd, opts)
  proc:wait()
  return vim.split(proc.data, "\n"), proc:success() and 0 or (proc.code ~= 0 and proc.code or 1)
end

-- The executor will no longer drain suspended waiters during shutdown.
vim.api.nvim_create_autocmd("VimLeavePre", {
  once = true,
  callback = function()
    for handle, proc in pairs(M.running) do
      if not handle:is_closing() then
        proc.cancelled = true
        handle:kill("sigkill")
      end
    end
  end,
})

return M
