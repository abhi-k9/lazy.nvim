# Maintaining this fork

[abhi-k9/lazy.nvim](https://github.com/abhi-k9/lazy.nvim) tracks
[folke/lazy.nvim](https://github.com/folke/lazy.nvim) for predictable
installation and recovery across Linux, macOS and Windows. The starting
point is upstream v11.17.6, bd97f99410c0297f142a22fed82620876ac78a49.
Keep the Apache 2.0 license, namespace, specifications, commands, directory
layout and lock schema. Keep upstream compatibility where possible.
CI runs Neovim 0.13 on all three platforms and checks 0.12.7 and nightly on Linux.

## Contributing

Target this repository's main. Reproduce the problem in a disposable
profile before changing code. Keep fixes in separate commits, use local
Git repositories for tests and credit upstream contributors.

### Run a test

From the repository root, use Neovim 0.13, Git and Bash (Git Bash on
Windows). Fetch the three pinned test dependencies into `.tests/deps`
with the first command. The remaining commands work offline.

```sh
bash scripts/test-deps.sh
nvim -l tests/ci.lua tests/core/runtime_paths_spec.lua
nvim -l tests/ci.lua
```

[The runner](tests/ci.lua) uses the upstream MiniTest reporter. Look for a
nonzero case count and zero failures. CI also runs a deliberately failing
test to verify the exit status. Use an isolated HOME and XDG profile so
children cannot read personal settings. Recheck formatting with
`stylua --check lua tests bootstrap.lua`.

### Follow a plugin from setup to reload

| Question | Start here | Regression test |
| --- | --- | --- |
| Where does the initial runtime path come from? | [Config.setup](lua/lazy/core/config.lua) builds it from the profile, manager, runtime and bundled parser library. | [Bundled parsers](tests/core/init_spec.lua) |
| When does the plugin directory become searchable? | [Loader.add_to_rtp](lua/lazy/core/loader.lua) inserts it before loading dependencies. Startup sources the plugin scripts and then the overrides under `after/`. | [Literal paths and reloads](tests/core/runtime_paths_spec.lua) |
| Which options apply? | [The public inspection functions](lua/lazy/init.lua) read the current spec. Use [the peek option](doc/lazy-fork.txt) for a passive check. | [Inspection](tests/core/inspection_spec.lua) |
| What can cleanup remove? | [Spec resolution](lua/lazy/core/meta.lua) records local directories. [Ownership](lua/lazy/core/ownership.lua) reserves their containers. [Cleanup](lua/lazy/manage/task/fs.lua) checks each removal. | [Real checkouts and races](tests/manage/cleanup_spec.lua) |
| What happens if a task fails? | [The runner](lua/lazy/manage/runner.lua) tracks task errors. [Lock handling](lua/lazy/manage/lock.lua) protects the previous file. | [Task failures](tests/manage/failure_spec.lua) |

## Monthly review and release

1. Fetch origin and upstream (folke/lazy.nvim). Review
   `git log --left-right origin/main...upstream/main`, open PRs and recent
   closures, including stale reports. Compare upstream fixes to the table
   below. Run each affected fixture against both tips.
2. Merge compatible history on a review branch. Preserve authors and tests.
   Retire redundant patches only after verifying equivalent guarantees.
   Review workflow changes before pushing. This fork has read-only tests,
   no inherited secrets, Pages deployment, automatic commits or releases.
3. Update this inventory, run the native matrix and check real locked plugins
   in nvim-config. After merge, pin the exact main SHA in a separate config PR.
   Verify a clean install, upgrade, restore, restart and new offline kit.
4. For rollback restore the previous config and matching lock together.
   Preserve modified checkouts, use the last verified manager revision and
   restart before restoring plugins. Revert faulty commits through review.
   Return to upstream when all material differences pass these same checks.

### Checking generated files

Compare the version in `.github/.release-please-manifest.json` with
`M.version` in `lua/lazy/core/config.lua` and the upstream changelog.
The release number belongs to upstream. Track this fork by its main SHA.

[The rockspec generator](lua/lazy/build.lua) reads
`build/manifest.lua` from the [Lua 5.1 index](https://luarocks.org/manifest-5.1).
The root `manifest` is a historical snapshot. To check the shipped
[community list](lua/lazy/community/_generated.lua), look up each name
and version in the index and compare the corresponding rockspec's
`source.url`. GitHub sources become `owner/repo`. Other URLs remain
intact. Check the data without running downloaded Lua. A fresh build can
select newer versions. Review any such refresh separately.

## Upstream baseline

From 306a055, b63db70 preserves the bundled parser directory (superseding
#2190), bd107a6 incorporates #2202 for passive deactivation, 991c174
refreshes mappings, a2235a2 prunes optional package cycles and b3b6ab9
waits for MiniTest. ffec1b3 and 668e4b3 update deployment and generated
help. bd97f99 releases 11.17.6. Upstream release tags remain upstream's.

## Downstream inventory

Issue numbers refer to [upstream](https://github.com/folke/lazy.nvim).
The status below describes bd97f99. Retest before removing each change.
The last column names both the regression suite and the behavior required
of an upstream replacement.

| Commits | Problem and upstream status | Reason to retain and removal test |
| --- | --- | --- |
| 080bff4, 81c098a | Repository-specific publishing and Linux assumptions | Retain fork CI while independent. Verify failure propagation and bundled Vim grammar on all hosts. |
| ad68cda, 020cbe3 | Open #2171 by ansonhoyt, related #2179 | lifecycle_spec must drain long output, close every new timer and pipe, and tolerate repeated cancellation. |
| b8d1fce | #2195 and open #2198 by TobinPalmer | failure_spec must stop later tasks even with silent or streamed output, run callbacks once and support retries. |
| 31bcbe0 | #2192 and open #2201 by TobinPalmer | async_spec must exit both real editors with unfinished work observable. |
| 8a033e5 | Open #2183 by remy90 | plugin_spec must limit persistent cache read failures to one rebuild. Optional cycle detection alone cannot do this. |
| 5346655, ff41c8e | Open #2199 and #2200 by TobinPalmer | task_spec and render_spec must tolerate cleared update ranges and input before the first draw. |
| 2daab3a, 1ac9880, 16f211c | Open #2182 by ethan-wickstrom and #2185 by Charles Strahan | capabilities_spec must leave read-only docs alone and select the Windows batch launcher. Windows health is simulated. |
| acdfedf | Open #2186 by Iordanis Petkakis | plugin_spec must keep enabled siblings after pruning disabled and optional scopes. Resolve outer declarations before nested overrides. |
| 099ade6, aadd888 | Open #2203 by Seungsu Lee | packspec_spec must accept both manifest shapes without silently dropping a named constraint. Declare ambiguous quoted refs explicitly. No native manager or manifest hooks run. |
| 0946240 | Open #2179 by dtor | reftable_spec must resolve attached and detached heads, tags and branches. Keep file reads for ordinary checkouts. Reftable needs Git. |
| e8b8e51, 23663ee, 7ed99b0 | Open #2127 proposes changing defaults | lock_spec and install_spec must preserve good bytes, pulled pins and explicit updates. Keep the default for other users. |
| 4fe6387 | Downstream inspection API | inspection_spec must resolve inherited options and inspect cached values without unintended evaluation. Retain until equivalent public APIs exist. |
| 788725b, b2b5b97 | Partial clones and destructive origin repair, related #2191 | install_spec must preserve unexpected origins and avoid publishing a failed checkout. After repair only the resolved task error should clear. |
| 12a34d4 | #2187, open #2188 and #2189 | Keep this fork's identity until switching back. Verify explicit origin, main and an isolated Git editor index. |
| a992f05 | Related #2191, upstream resets tracked doc/tags and permits ignored collisions | edits_spec must keep a shipped index, local help edits, staged changes and ignored files across a conflicting checkout. |
| 3806042, 570e3a9, fde976b | Literal runtime directories, script names and help output | runtime_paths_spec must load the intended module and scripts after reload, preserve globs and future directories, keep the bundled parser, index the correct README and leave a matching sibling's tags alone. |
| 47a76eb | [#2030](https://github.com/folke/lazy.nvim/pull/2030) by arjunmahishi identifies in-root development checkouts | cleanup_spec must preserve the worktree, index and untracked files through clean, sync and failed operations while removing an unused checkout. |
| ed84837 | [#2080](https://github.com/folke/lazy.nvim/pull/2080) by dnnr identifies the skipped log task | [pinned_spec](tests/manage/pinned_spec.lua) must separate incoming pinned history from actionable updates across manual, cached and automatic checks. Keep HEAD and lock bytes unchanged on success, failure and superseded checks. |

## Checking a pinned revision

See [the checker options and state fields](doc/lazy-fork.txt). Keep the
reporting comparison in `Git.check_target` separate from `Git.get_target`,
which drives checkout. The check step owns a plugin's result from before
fetch until the runner finishes. Clearing it invalidates delayed log output.
Cached checks can yield during tag and history lookups, so they also verify
ownership before publishing. A failed fetch must leave the prior advisory
cleared even when a tracking ref remains on disk.

The checker stores its last attempt in `state.json` under the Lazy state
directory. Missing, malformed or future timestamps make the next check
due. Reading this cache never rewrites the plugin lock. To reproduce
recovery after an interrupted write, run
`nvim -l tests/ci.lua tests/manage/state_spec.lua`.

Run `nvim -l tests/ci.lua tests/manage/pinned_spec.lua` against an upstream
candidate. The [fixture](tests/fixtures/pinned.lua) uses local Git transport,
moves a remote out of reach and verifies both reporting channels. Recheck
the Outdated section before the generic log filters when changing the UI.

## Recovery and limitations

### How a runtime path reaches Neovim

1. Keep the directory on a spec literal for Git and filesystem calls.
   [The standalone bootstrap](bootstrap.lua) needs its own encoder because
   it runs before any Lazy modules are on the path. The child editor in
   [the runtime fixture](tests/fixtures/runtime_paths.lua) tests both forms.
2. Use [`rtp_entry`](lua/lazy/core/util.lua) when inserting a new directory.
   To edit the current option, `rtp_entries` preserves comma escapes, glob
   patterns and directories that have yet to be created. Rebuilding it from
   search results would lose those entries.
3. Use `nvim_get_runtime_file("", true)` when walking actual directories.
   Neovim caches the matches. Create a new parser destination before setup
   if it must work immediately, even before the next runtime path change.

Neovim 0.12 splits escaped commas when appending through `vim.opt.rtp`.
Setup writes the full list once, keeping the config's `after/` directory.
Before 0.13, `:helptags` can also interpret the directory as a pattern.
For these names only, Lazy runs `:helptags .` in a clean child editor
with the help directory as its working directory. The same process
manager handles timeouts and shutdown as for other install tasks.
Check for the intended tag and an untouched sibling index with
`nvim -l tests/ci.lua tests/core/runtime_paths_spec.lua`.

Neovim 0.13 can expand a path again in `:runtime`, named runtime searches,
`:source` and `:helptags`. Use a plain directory or a stable link to the
profile for complete editor support when its name contains glob syntax
or a defined environment variable. Lazy uses `:luafile` for a Lua script
whose name would expand a variable. It reports an error for Vimscript
and help generation in that case to avoid reading or writing a sibling.

### Who owns a checkout?

1. An explicit `dir` or selected development path belongs to the user,
   including when the spec is later disabled or pruned. A missing local
   directory stays missing. A dev fallback selects a managed checkout.
   Relative paths use the setup directory across reloads.
2. Inventory matches direct children of the installation root. A local
   path reserves its top-level container and the resolved target of a link.
   Local ownership wins when paths overlap. A managed plugin with
   `cond = false` keeps its slot and dependencies. Disabled and optional-only
   managed plugins remain eligible for cleanup. Marking dev plugins local
   without reserving their paths, as in #2030, leaves them on the unused list.
3. Only unused candidates need directory snapshots during discovery.
   Explicit UI deletion takes its own snapshot before the pre-event.
   Check identity, location and reservations again at removal. Move the
   directory to a private sibling and verify its identity before descending.
   Never follow links or junctions in that tree. Failed builds and staged
   clones must also retain the identity they acquired before yielding.

Run `nvim -l tests/ci.lua tests/manage/cleanup_spec.lua`. The child editors
use local Git transport, real links or junctions and a controlled handoff
between two editors. Test case-sensitive and insensitive volumes when
changing path comparison. On Windows and macOS a case-only collision is
conservatively reserved. Use separate plugin and rocks roots.

Before cleanup inspect unused checkouts, including ignored and untracked
files. A dirty managed tree is still eligible. Generated files are common
and a clean status cannot rule out unpublished commits. Keep personal
work outside managed roots when a declaration might be absent. Editors
running older versions cannot honor guards. Path-based libuv operations
assume trusted roots and no external writer tampering with private trees.

### Recovering a lock transaction

If Lazy reports a replaced transaction, stop all editors using that lock.
Compare the JSON at the configured path (or its symlink target) with the
sibling ending in `.lock`. Preserve both before moving a stale sibling
aside. Restart so the next operation reads the current pins. The
[transaction tests](tests/manage/lock_spec.lua) exchange the sibling
after close and verify that neither publication nor error cleanup takes
ownership of the replacement. External tools must still respect the lock.

### Installation and recovery

Install from `https://github.com/abhi-k9/lazy.nvim.git` with remote
`origin` and branch `main`. For production, check out a reviewed merge SHA
before adding the directory to runtimepath. The original installation
examples in upstream help refer to upstream. See `:help lazy-fork.txt`
for options, error checks and lock recovery.

Close all writers before moving a failed checkout. Check
`git status --short`, `git remote -v` and `git rev-parse HEAD` inside it.
Preserve it outside the plugin root, including untracked files, before
retrying installation. Review an unexpected remote manually. No automatic
origin replacement takes place. Move obsolete .cloning markers or private
.cloning-* directories aside only after checking their contents. A failed
build can leave a valid checkout without binaries. Fix its prerequisite
and rerun `:Lazy build NAME`. Restart after changing Lazy itself.

For #2016, keep an explicit self spec and user overrides. Inferring
ownership from arbitrary remotes can change the manager unexpectedly.
On a dirty plugin, inspect both git diff and git diff --cached. Preserve
ignored files if Git reports an incoming path conflict. When a plugin
ships a tracked doc/tags, use its index and review any changes manually.

Stale reports linked from #2157 remain review candidates. #2150 concerns
very deep spec chains, #1981 and #2111 concern module paths, #2136 concerns
escape-key aliases and #2121 concerns FileType replay. No general change
to event or key ownership is justified by these reports alone. #2153 is
separate from bundled parsers. For #2191, preserve dirty trees and use the recovery
procedure above. Avoid automatic resets. Defer broad Git backend replacement,
retry policies and unrelated UI changes until measurements justify them.
