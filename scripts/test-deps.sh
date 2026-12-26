#!/usr/bin/env bash
set -eu
fetch_test_dependency() {
  local path=".tests/deps/${1#*/}"
  if [[ ! -d "$path/.git" ]]; then
    git init -q "$path"
    git -C "$path" fetch -q --no-tags --depth=1 "https://github.com/$1.git" "$2"
    git -C "$path" checkout -q --detach "$2"
  fi
  test "$(git -C "$path" rev-parse HEAD)" = "$2"
}
fetch_test_dependency nvim-mini/mini.test e0ef84ad615f8348f451ee29b1d220cb93f6946c
fetch_test_dependency lunarmodules/luassert a1c4902b0528d90f04214e2f334a01c2fb747bce
fetch_test_dependency lunarmodules/say 06484f676e170e822a4b3ff936f8ab15b7541178
