-- Standalone installer. From a reviewed checkout set LAZY_PATH to its
-- absolute path, then run dofile(vim.env.LAZY_PATH .. "/bootstrap.lua").
-- Without an existing checkout this installs the fork's main branch.
local M = {}

function M.setup()
  local uv = vim.uv or vim.loop
  if vim.env.LAZY_STDPATH then
    local root = vim.fn.fnamemodify(vim.env.LAZY_STDPATH, ":p"):gsub("[\\/]$", "")
    for _, name in ipairs({ "config", "data", "state", "cache" }) do
      vim.env[("XDG_%s_HOME"):format(name:upper())] = root .. "/" .. name
    end
  end

  if vim.env.LAZY_PATH and not uv.fs_stat(vim.env.LAZY_PATH) then
    vim.env.LAZY_PATH = nil
  end

  local lazypath = vim.env.LAZY_PATH or vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
  if not vim.env.LAZY_PATH and not uv.fs_stat(lazypath) then
    vim.api.nvim_echo({
      {
        "Cloning lazy.nvim\n\n",
        "DiagnosticInfo",
      },
    }, true, {})
    local lazyrepo = "https://github.com/abhi-k9/lazy.nvim.git"
    -- This standalone installer can run as Git's editor, before any Lazy
    -- module is available. jobstart supports isolated children on Nvim 0.8.
    local env = vim.fn.environ()
    for _, key in ipairs({
      "GIT_DIR",
      "GIT_WORK_TREE",
      "GIT_INDEX_FILE",
      "GIT_COMMON_DIR",
      "GIT_OBJECT_DIRECTORY",
      "GIT_ALTERNATE_OBJECT_DIRECTORIES",
      "GIT_PREFIX",
      "GIT_IMPLICIT_WORK_TREE",
      "GIT_GRAFT_FILE",
      "GIT_SHALLOW_FILE",
      "GIT_REPLACE_REF_BASE",
      "GIT_QUARANTINE_PATH",
      "GIT_NAMESPACE",
    }) do
      env[key] = nil
    end
    local out = {}
    local job = vim.fn.jobstart({
      "git",
      "clone",
      "--filter=blob:none",
      "--origin=origin",
      "--branch=main",
      lazyrepo,
      lazypath,
    }, {
      env = env,
      clear_env = true,
      stderr_buffered = true,
      on_stderr = function(_, lines)
        out = lines
      end,
    })
    assert(job > 0 and vim.fn.jobwait({ job })[1] == 0, "Failed to clone lazy.nvim: " .. table.concat(out, "\n"))
  end
  -- This standalone entry point cannot require Lazy yet. Encode one
  -- literal runtime directory just as lazy.core.util.rtp_entry does.
  if vim.fn.has("win32") == 1 then
    lazypath = lazypath:gsub("%[", "[[]"):gsub("%$", "[$]"):gsub(",", "\\,")
  else
    lazypath = vim.fn.escape(lazypath, ",[*?{$")
  end
  -- Neovim 0.12 splits escaped commas in the existing option on :prepend().
  local entries = vim.fn.split(vim.go.rtp, [[\\\@<!,]], true)
  table.insert(entries, 1, lazypath)
  vim.opt.rtp = entries
end
M.setup()

return M
