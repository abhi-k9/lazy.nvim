local Config = require("lazy.core.config")
local Lazy = require("lazy")
local Plugin = require("lazy.core.plugin")

describe("public inspection", function()
  it("resolves inherited options only on request", function()
    local calls = 0
    local plugin = Plugin.Spec.new({
      { "test/probe", opts = { keep = true } },
      {
        "test/probe",
        opts = function(_, opts)
          calls = calls + 1
          opts.answer = 42
        end,
      },
    }, { pkg = false }).plugins.probe
    assert.is_nil(Lazy.plugin_opts(plugin, { peek = true }))
    assert.is_nil(plugin._.cache)
    assert.is_false(Lazy.plugin_state(plugin).loaded)
    assert.equal(0, calls)
    assert.same({ keep = true, answer = 42 }, Lazy.plugin_opts(plugin))
    local peek = Lazy.plugin_opts(plugin, { peek = true })
    peek.answer = 1
    assert.equal(42, Lazy.plugin_opts(plugin).answer)
    assert.equal(1, calls)
    assert.is_nil(package.loaded.probe)
  end)

  it("tracks live specs without retaining returned state", function()
    assert.is_nil(Lazy.plugin_state("missing-probe"))
    assert.is_nil(Lazy.plugin_opts("missing-probe"))
    local name = "lazy.nvim"
    local p = Config.plugins[name]
    local state = Lazy.plugin_state(name)
    assert(state.loaded and state.installed)
    state.loaded = false
    assert(Lazy.plugin_state(name).loaded)
    Config.plugins[name] = { _ = { installed = false } }
    local replacement = Lazy.plugin_state(name)
    Config.plugins[name] = p
    assert.is_false(replacement.installed)
    assert.is_false(replacement.loaded)
  end)
end)

describe("manager identity", function()
  it("defaults to this fork and its main branch", function()
    local manager = Config.plugins["lazy.nvim"]
    assert.equal("https://github.com/abhi-k9/lazy.nvim.git", manager.url)
    assert.equal("main", manager.branch)
    assert.equal(Config.me, manager.dir)
    assert(Lazy.plugin_state(manager).loaded)
  end)
end)
