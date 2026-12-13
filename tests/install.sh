#!/usr/bin/env bash
# Run with bash tests/install.sh from the toolkit checkout.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
installer="$root/scripts/repo-overhaul/install.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

install() {
  printf '%s\n' "$2" "$3" "$4" | bash "$installer" "$1" >/dev/null
}

node="$tmp/node project"
mkdir "$node"
echo '{}' > "$node/package.json"
install "$node" 'Client & Tools' 'R&D' MIT
grep -Fx '# Client & Tools' "$node/README.md"
grep -Fx '# Contributing to Client & Tools' "$node/CONTRIBUTING.md"
grep -F ' R&D' "$node/LICENSE"
cmp "$root/templates/repo-overhaul/.github/workflows/ci-node.yml" "$node/.github/workflows/ci.yml"

# Re-running must preserve edits to existing files.
echo 'Local edit' >> "$node/README.md"
cp "$node/README.md" "$tmp/before"
install "$node" 'Other' 'Other' Apache-2.0
cmp "$tmp/before" "$node/README.md"

python="$tmp/python"
mkdir "$python"
touch "$python/pyproject.toml"
name='Client | Tools\1 & Co'
author='A\B | R&D'
install "$python" "$name" "$author" Apache-2.0
grep -Fx "# $name" "$python/README.md"
grep -F " $author" "$python/LICENSE"
cmp "$root/templates/repo-overhaul/.github/workflows/ci-python.yml" "$python/.github/workflows/ci.yml"

custom="$tmp/custom"
mkdir "$custom"
license='Custom | A&B\1'
install "$custom" 'Project' 'Author' "$license"
grep -F "[$license](./LICENSE)" "$custom/README.md"
[[ ! -e "$custom/LICENSE" ]]
