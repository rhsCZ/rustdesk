#!/bin/bash
# Base variant: drop the one line that hands partial-notch wheel events to the new code, which leaves master's behavior.
set -euo pipefail
f=flutter/lib/models/input_model.dart
perl -0pi -e 's/\r?\n      if \(_sendWheelNotchParts\(e\.scrollDelta\)\) return;//' "$f"
test "$(git diff --numstat -- "$f")" = "$(printf '0\t1\t%s' "$f")"
git diff -- "$f"
