# Maintaining this fork

[abhi-k9/lazy.nvim](https://github.com/abhi-k9/lazy.nvim) tracks
[folke/lazy.nvim](https://github.com/folke/lazy.nvim) for predictable
installation and recovery across Linux, macOS and Windows. The starting
point is upstream v11.17.6, bd97f99410c0297f142a22fed82620876ac78a49.
Keep the Apache 2.0 license, namespace, specifications, commands, directory
layout and lock schema. Keep upstream compatibility where possible.
The native test target is Neovim 0.13 with a Linux nightly check.

## Contributing

Target this repository's main. Use separate commits, reproduce failures
with local repositories and credit upstream work. From the repository root
run `bash scripts/test-deps.sh` once and `nvim -l tests/ci.lua` for the
suite. Append a spec filename for a single group. Use an isolated HOME and
XDG profile. Expect a nonzero case count and zero failures. CI also checks
that a deliberately failing case exits unsuccessfully. Test dependencies
live in .tests/deps and are pinned. The runner uses upstream's MiniTest
reporter without installing plugins or invoking an update.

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
| 3806042, 570e3a9 | Literal runtime directories, script names and help output | runtime_paths_spec must load the intended module and scripts after reload, keep the bundled parser, index the correct README and leave a matching sibling's tags alone. |

## Recovery and limitations

### How a runtime path reaches Neovim

Keep the directory on a spec literal. The loader encodes it only when
writing the comma-separated runtimepath option. Neovim returns decoded
directories when Lazy asks for the complete list. Every insertion must
therefore encode the previous entries again. File operations and Git
still use the original names. The standalone bootstrap runs before the
module loader, so keep its encoding in sync with `lazy.core.util.rtp_entry`.

Neovim 0.13 can expand a path again in `:runtime`, named runtime searches,
`:source` and `:helptags`. Use a plain directory or a stable link to the
profile for complete editor support when its name contains glob syntax
or a defined environment variable. Lazy uses `:luafile` for a Lua script
whose name would expand a variable. It reports an error for Vimscript
and help generation in that case to avoid reading or writing a sibling.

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
separate from bundled parsers. Create custom parser directories before
setup when needed. For #2191, preserve dirty trees and use the recovery
procedure above. Avoid automatic resets. Defer broad Git backend replacement,
retry policies and unrelated UI changes until measurements justify them.
