local Git = require("lazy.manage.git")

describe("Git reference storage", function()
  for _, format in ipairs({ "files", "reftable" }) do
    it("reads attached and detached heads, tags and remote branches with " .. format, function()
      local dir = vim.fn.tempname() .. " [test]"
      local function git(...)
        local result = vim.system({ "git", "-C", dir, ... }, { text = true }):wait()
        assert.equal(0, result.code, result.stderr)
        return vim.trim(result.stdout)
      end
      vim.fn.mkdir(dir, "p")
      if format == "reftable" then
        local init = vim.system({ "git", "init", "--ref-format=reftable", "-b", "main", dir }):wait()
        if init.code ~= 0 and init.stderr:find("unknown option", 1, true) then
          return
        end
        assert.equal(0, init.code, init.stderr)
      else
        git("init", "-b", "main")
      end
      git("-c", "user.name=Test", "-c", "user.email=test@example.org", "commit", "-m", "one", "--allow-empty")
      git("tag", "v1.0.0")
      git("update-ref", "refs/remotes/origin/main", "HEAD")
      git("symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/main")
      local head = git("rev-parse", "HEAD")
      assert.same({ branch = "main", commit = head }, Git.info(dir))
      assert.same({ "v1.0.0" }, Git.get_tags(dir))
      git("checkout", "--detach")
      assert.same({ commit = head }, Git.info(dir))
      assert.same({ branch = "main", commit = head }, Git.get_target({ dir = dir, _ = {} }))
      vim.fn.delete(dir, "rf")
    end)
  end
end)
