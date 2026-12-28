local Config = require("lazy.core.config")
local State = require("lazy.state")

describe("checker state", function()
  local previous, path
  before_each(function()
    previous, path = Config.options.state, vim.fn.tempname()
    Config.options.state = path
  end)
  after_each(function()
    vim.fn.delete(path)
    Config.options.state = previous
    State.read()
  end)

  it("does not reuse stale timestamps after damaged or missing state", function()
    vim.fn.writefile({ '{"checker":{"last_check":123}}' }, path)
    State.read()
    assert.equal(123, State.checker.last_check)
    for _, invalid in ipairs({
      "{",
      "42",
      "null",
      "[1]",
      '{"checker":true}',
      '{"checker":{"last_check":"bad"}}',
      vim.json.encode({ checker = { last_check = os.time() + 86400 } }),
    }) do
      vim.fn.writefile({ invalid }, path)
      State.read()
      assert.equal(0, State.checker.last_check)
    end
    State.checker.last_check = 123
    vim.fn.delete(path)
    State.read()
    assert.equal(0, State.checker.last_check)
  end)

  it("retains unrelated fields when repairing checker state", function()
    vim.fn.writefile({ '{"other":2,"checker":{"custom":1,"last_check":null}}' }, path)
    State.read()
    assert.equal(0, State.checker.last_check)
    State.write()
    local saved = vim.json.decode(vim.fn.readfile(path)[1])
    assert.equal(2, saved.other)
    assert.equal(1, saved.checker.custom)
  end)
end)
