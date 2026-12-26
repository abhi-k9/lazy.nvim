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
