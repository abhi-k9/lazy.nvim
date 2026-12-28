local Config = require("lazy.core.config")
local Git = require("lazy.manage.git")
local Lock = require("lazy.manage.lock")
local uv = vim.uv

describe("lockfile transactions", function()
  local original, plugins, spec, info, path, root
  local first = '{"disabled":{"branch":"main","commit":"abcdef0"}}'
  local function contents()
    return table.concat(vim.fn.readfile(path, "b"), "\n")
  end
  before_each(function()
    original, plugins, spec, info = Config.options.lockfile, Config.plugins, Config.spec, Git.info
    root = vim.fn.tempname() .. " [α]"
    vim.fn.mkdir(root, "p")
    path = root .. "/lazy-lock.json"
    vim.fn.writefile({ first }, path, "b")
    Config.options.lockfile = path
    Config.plugins = { fixture = { name = "fixture", dir = root, _ = { installed = true } } }
    Config.spec = { disabled = { disabled = true }, ignore_installed = {} }
    Git.info = function()
      return { branch = "feature/x", commit = string.rep("b", 40) }
    end
    Lock._loaded = false
  end)
  after_each(function()
    Config.options.lockfile, Config.plugins, Config.spec, Git.info = original, plugins, spec, info
    Lock._loaded = false
    vim.fn.delete(root, "rf")
  end)

  for _, step in ipairs({ "fs_write", "fs_rename", "fs_fsync" }) do
    it("preserves disk and memory after " .. step .. " failure", function()
      local real = uv[step]
      uv[step] = function()
        return nil, "injected"
      end
      local ok, err = pcall(Lock.update)
      uv[step] = real
      assert(not ok and tostring(err):find("injected"), tostring(err))
      assert.equal(first, contents())
      assert.is_nil(Lock.get({ name = "fixture" }))
      assert.is_nil(uv.fs_stat(path .. ".lock"))
      Lock.update()
      assert(vim.json.decode(contents()).disabled)
    end)
  end

  it("refuses malformed input and missing Git data", function()
    for _, bad in ipairs({ "[1]", "{invalid", "null", '{"bad":1}', "" }) do
      vim.fn.writefile({ bad }, path, "b")
      assert.has_error(Lock.update)
      assert.equal(bad, contents())
    end
    vim.fn.writefile({ first }, path, "b")
    Git.info = function()
      return { branch = "main" }
    end
    assert.has_error(Lock.update)
    assert.equal(first, contents())
  end)

  it("preserves a competing writer and detects stale snapshots", function()
    Lock.load()
    vim.fn.writefile({ "other" }, path .. ".lock")
    assert.has_error(Lock.update)
    assert.equal("other", vim.fn.readfile(path .. ".lock")[1])
    vim.fn.delete(path .. ".lock")
    vim.fn.writefile({ "{}" }, path, "b")
    assert.has_error(Lock.update)
    assert.equal("{}", contents())
    assert.is_nil(uv.fs_stat(path .. ".lock"))
  end)

  for _, fail in ipairs({ false, true }) do
    it("leaves a replaced transaction file alone on " .. (fail and "failure" or "publish"), function()
      local tmp = path .. ".lock"
      local close = uv.fs_close
      uv.fs_close = function(fd)
        local ok, err = close(fd)
        uv.fs_close = close
        assert(uv.fs_rename(tmp, tmp .. ".moved"))
        vim.fn.writefile({ "other writer" }, tmp)
        if fail then
          return nil, "injected close failure"
        end
        return ok, err
      end
      local ok = pcall(Lock.update)
      uv.fs_close = close
      assert.is_false(ok)
      assert.equal(first, contents())
      assert.equal("other writer", vim.fn.readfile(tmp)[1])
      assert.is_nil(Lock.get({ name = "fixture" }))
    end)
  end

  it("keeps symlinks and permissions on replacement", function()
    if require("lazy.util").is_win then
      return
    end
    Config.options.lockfile = root .. "/link"
    assert(uv.fs_symlink(path, Config.options.lockfile))
    assert(uv.fs_chmod(path, 292))
    local ok = pcall(Lock.update)
    assert(uv.fs_chmod(path, 384))
    assert.is_false(ok)
    assert.equal(first, contents())
    Lock.update()
    assert.equal("link", uv.fs_lstat(Config.options.lockfile).type)
    assert.equal(384, uv.fs_stat(path).mode % 512)
    assert.equal("feature/x", vim.json.decode(contents()).fixture.branch)
  end)
end)
