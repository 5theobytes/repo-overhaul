#!/usr/bin/env bash
# detect-stack.sh — print the detected project stack name and exit.
#
# Outputs one of: node, python, rust, go, mixed, unknown.
# Used by other scripts; can also be called standalone:
#   bash scripts/repo-overhaul/detect-stack.sh

set -euo pipefail

cd "${1:-$(pwd)}"

# Refuse to run inside the quarantine (SPEC §5 excluded path).
case "$(pwd)" in
  */.trash|*/.trash/*)
    echo "unknown" ; exit 0 ;;
esac

declare -a stacks=()
[[ -f package.json     ]] && stacks+=("node")
if [[ -f pyproject.toml || -f requirements.txt || -f setup.py ]]; then
  stacks+=("python")
fi
[[ -f Cargo.toml       ]] && stacks+=("rust")
[[ -f go.mod           ]] && stacks+=("go")
[[ -f Gemfile          ]] && stacks+=("ruby")

if [[ -z "${stacks[*]:-}" ]]; then
  echo unknown
elif [[ ${#stacks[@]} -eq 1 ]]; then
  echo "${stacks[0]}"
else
  echo "mixed:${stacks[*]}"
fi
