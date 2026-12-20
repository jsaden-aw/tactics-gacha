#!/usr/bin/env bash
# Runs the headless test suite, then smoke-runs every scene for a few seconds.
# Usage: GODOT=/path/to/godot tools/test.sh
# Fails on any test failure OR any GDScript error printed during the run.
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
out=$("$GODOT" --headless --path . -s res://tests/run_tests.gd 2>&1)
code=$?
echo "$out"
for scene in scenes/*.tscn; do
  # --quit-after counts frames; the battle scene plays AI turns meanwhile.
  s=$("$GODOT" --headless --path . "res://$scene" --quit-after 900 2>&1)
  if echo "$s" | grep -q "SCRIPT ERROR\|Parse Error"; then
    echo "$s" | grep -A2 "SCRIPT ERROR\|Parse Error"
    echo "  FAIL smoke $scene"
    code=1
  else
    echo "  ok   smoke $scene"
  fi
done
if echo "$out" | grep -q "SCRIPT ERROR\|Parse Error"; then
  echo "GDScript errors detected" >&2
  exit 1
fi
exit $code
