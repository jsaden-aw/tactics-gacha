#!/usr/bin/env bash
# Runs the headless test suite. Usage: GODOT=/path/to/godot tools/test.sh
# Fails on any test failure OR any GDScript error printed during the run.
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
out=$("$GODOT" --headless --path . -s res://tests/run_tests.gd 2>&1)
code=$?
echo "$out"
if echo "$out" | grep -q "SCRIPT ERROR\|Parse Error"; then
  echo "GDScript errors detected" >&2
  exit 1
fi
exit $code
