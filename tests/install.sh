#!/usr/bin/env bash
# Run with bash tests/install.sh from the toolkit checkout.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
installer="$root/scripts/repo-overhaul/install.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Use only fixtures for author lookup, including the no-author fallback.
export GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1
unset GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS
printf '[user]\n  name = Test Author\n' > "$GIT_CONFIG_GLOBAL"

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

# Non-interactive installs must not depend on stdin or a particular working directory.
mkdir "$tmp/current"
(cd "$tmp/current" && bash "$installer" --defaults </dev/null >/dev/null)
grep -Fx '# current' "$tmp/current/README.md"
grep -F ' Test Author' "$tmp/current/LICENSE"
export GIT_CONFIG_GLOBAL=/dev/null
detect="$root/scripts/repo-overhaul/detect-stack.sh"
[[ "$(cd "$tmp/current" && bash "$detect")" == unknown ]]
mkdir "$tmp/blank"
(cd "$tmp/blank" && printf '\n\n\n' | bash "$installer" >/dev/null)
grep -Fx '# blank' "$tmp/blank/README.md"
grep -F ' unknown' "$tmp/blank/LICENSE"

# Damaged toolkit installs must fail before creating any project files.
incomplete="$tmp/incomplete/scripts/repo-overhaul"
mkdir -p "$incomplete" "$tmp/untouched"
cp "$installer" "$incomplete/"
if bash "$incomplete/install.sh" --defaults "$tmp/untouched" 2>"$tmp/error"; then exit 1; fi
grep -F 'Templates directory not found' "$tmp/error"
[[ -z "$(ls -A "$tmp/untouched")" ]]

# Simulate losing access while resolving either directory of the toolkit.
# An unreadable directory alone doesn't work as a fixture when CI runs as root.
cat > "$tmp/cd-failure" <<'EOF'
cd() {
  if [[ "$1" == "$unavailable" ]]; then
    echo 'fixture: directory unavailable' >&2
    return 1
  fi
  builtin cd "$@"
}
EOF
for dir in "$root/scripts/repo-overhaul" "$root/scripts/repo-overhaul/../.."; do
  if BASH_ENV="$tmp/cd-failure" unavailable="$dir" bash "$installer" --defaults "$tmp/untouched" 2>"$tmp/error"; then exit 1; fi
  grep -F 'fixture: directory unavailable' "$tmp/error"
  [[ -z "$(ls -A "$tmp/untouched")" ]]
done

# A dangling project symlink must survive, including its missing target.
mkdir "$tmp/linked"
ln -s elsewhere "$tmp/linked/CONTRIBUTING.md"
bash "$installer" --defaults "$tmp/linked" >/dev/null
[[ -L "$tmp/linked/CONTRIBUTING.md" && ! -e "$tmp/linked/elsewhere" ]]

mkdir "$tmp/locked"
touch "$tmp/locked"/{pyproject.toml,requirements.txt,uv.lock}
bash "$installer" --defaults "$tmp/locked" >/dev/null
cmp "$root/templates/repo-overhaul/.github/workflows/ci-python.yml" "$tmp/locked/.github/workflows/ci.yml"

pipdir="$tmp/pip"
mkdir "$pipdir"
touch "$pipdir/requirements.txt"
bash "$installer" --defaults "$pipdir" </dev/null >/dev/null
grep -Fx "# pip" "$pipdir/README.md"
grep -F 'package-ecosystem: pip' "$pipdir/.github/dependabot.yml"
grep -F 'python -m pip install -r requirements.txt' "$pipdir/.github/workflows/ci.yml"
[[ ! -e "$pipdir/.github/workflows/release-please.yml" ]]
[[ "$(bash "$detect" "$pipdir")" == python ]]
touch "$pipdir/pyproject.toml"
[[ "$(bash "$detect" "$pipdir")" == python ]]
touch "$pipdir/package.json"
[[ "$(bash "$detect" "$pipdir")" == 'mixed:node python' ]]
[[ "$(bash "$detect" "$custom")" == unknown ]]
for fixture in Cargo.toml:rust go.mod:go Gemfile:ruby setup.py:python; do
  file="${fixture%:*}"
  mkdir "$tmp/$file"
  touch "$tmp/$file/$file"
  bash "$installer" --defaults "$tmp/$file" >/dev/null
  [[ "$(bash "$detect" "$tmp/$file")" == "${fixture#*:}" ]]
  [[ ! -e "$tmp/$file/.github/workflows/ci.yml" ]]
done
mkdir -p "$tmp/.trash/nested"
for excluded in "$tmp/.trash" "$tmp/.trash/nested"; do
  touch "$excluded/package.json"
  if bash "$installer" --defaults "$excluded" 2>"$tmp/error"; then exit 1; fi
  grep -F 'Refusing to scaffold' "$tmp/error"
  [[ "$(bash "$detect" "$excluded")" == unknown && ! -e "$excluded/README.md" ]]
done

# Instructions for Claude Code must not replace project or user configuration.
copy="$root/scripts/repo-overhaul/copy-toolkit.cjs"
mkdir "$tmp/no-args"
(cd "$tmp/no-args" && node "$copy" >/dev/null)
cmp "$copy" "$tmp/no-args/scripts/repo-overhaul/copy-toolkit.cjs"
mkdir -p "$node/.claude"
echo '{"language":"Thai"}' > "$node/.claude/settings.json"
node "$copy" "$node" >/dev/null
node "$copy" "$node" >/dev/null
grep -Fx '{"language":"Thai"}' "$node/.claude/settings.json"
node "$copy" "$custom" >/dev/null
cmp "$root/.claude/settings.json" "$custom/.claude/settings.json"
mkdir "$tmp/conflict"
touch "$tmp/conflict/docs"
if node "$copy" "$tmp/conflict" > /dev/null 2>"$tmp/error"; then exit 1; fi
grep -F "Expected directory: $tmp/conflict/docs" "$tmp/error"
touch "$custom/docs/marker"
mv "$custom/docs/research" "$tmp/saved"
touch "$custom/docs/research"
if node "$copy" "$custom" > /dev/null 2>"$tmp/error"; then exit 1; fi
grep -F "Expected directory: $custom/docs/research" "$tmp/error"

hook="$root/.claude/hooks/protect-trash.cjs"
for event in '' 'bad JSON' '{"tool_input":{"path":"docs/notes.txt"}}'; do
  printf '%s' "$event" | node "$hook"
done
for event in '{"tool_input":{"edits":[{},{"file_path":".trash/notes"}]}}' '{"tool_name":"Read","tool_input":{"path":".env"}}'; do
  code=0
  printf '%s' "$event" | node "$hook" 2>/dev/null || code=$?
  [[ "$code" == 2 ]]
done

if command -v pwsh >/dev/null; then
  ps="$root/scripts/repo-overhaul/install.ps1"
  cp "$ps" "$incomplete/"
  if pwsh -NoProfile -NonInteractive -File "$incomplete/install.ps1" -Target "$tmp/untouched" -Defaults >"$tmp/error"; then exit 1; fi
  grep -F 'Templates directory not found' "$tmp/error"
  [[ -z "$(ls -A "$tmp/untouched")" ]]
  mkdir "$tmp/ps-defaults" "$tmp/ps-locked"
  (cd "$tmp/ps-defaults" && printf '\n\n\n' | GIT_CONFIG_GLOBAL="$tmp/gitconfig" pwsh -NoProfile -File "$ps" >/dev/null)
  grep -Fx '# ps-defaults' "$tmp/ps-defaults/README.md"
  grep -F ' Test Author' "$tmp/ps-defaults/LICENSE"
  touch "$tmp/ps-locked"/{pyproject.toml,requirements.txt,uv.lock}
  pwsh -NoProfile -NonInteractive -File "$ps" -Target "$tmp/ps-locked" -Defaults >/dev/null
  cmp "$tmp/locked/.github/workflows/ci.yml" "$tmp/ps-locked/.github/workflows/ci.yml"
  for file in package.json requirements.txt setup.py pyproject.toml Cargo.toml go.mod empty; do
    dest="$tmp/ps-$file"
    mkdir "$dest"
    touch "$dest/$file"
    pwsh -NoProfile -NonInteractive -File "$ps" -Target "$dest" -Defaults >/dev/null
    [[ -s "$dest/README.md" ]]
  done
  grep -F 'pip install -r' "$tmp/ps-requirements.txt/.github/workflows/ci.yml"
  grep -F 'uv sync' "$tmp/ps-pyproject.toml/.github/workflows/ci.yml"
  grep -F 'release-type: node' "$tmp/ps-package.json/.github/workflows/release-please.yml"
  grep -F ' unknown' "$tmp/ps-empty/LICENSE"
  [[ ! -e "$tmp/ps-setup.py/.github/workflows/ci.yml" ]]
  for license in Apache-2.0 Custom; do
    mkdir "$tmp/$license"
    printf '%s\n' 'A & B' 'ACME' "$license" | pwsh -NoProfile -File "$ps" -Target "$tmp/$license" >/dev/null
    grep -F '# A & B' "$tmp/$license/README.md"
  done
  grep -F ' ACME' "$tmp/Apache-2.0/LICENSE"
  [[ ! -e "$tmp/Custom/LICENSE" ]]
  pwsh -NoProfile -NonInteractive -File "$ps" -Target "$node" -Defaults >/dev/null
  cmp "$tmp/before" "$node/README.md"
  if pwsh -NoProfile -NonInteractive -File "$ps" -Target "$tmp/.trash" -Defaults >"$tmp/error"; then exit 1; fi
  grep -F 'Refusing to scaffold' "$tmp/error"
  [[ ! -e "$tmp/.trash/README.md" ]]
else
  echo 'Skipped PowerShell smoke tests (pwsh unavailable)' >&2
fi
