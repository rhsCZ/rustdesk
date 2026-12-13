#!/bin/bash
# Base variant: undo the fix, then check both files are master's (db7533126) blobs.
set -eu
git apply -R e2e/macsudo/fix.patch
test "$(git hash-object src/core_main.rs)" = b919b52a498e5fb2b34bf04a27de7124bcd323b1
test "$(git hash-object src/platform/macos.rs)" = 9ba3bd441986ed14f733cf1e77c6c36c1aeb9c15
git diff --stat
