// Run from the source checkout. Never replace configuration in the target.
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '../..');
const target = fs.realpathSync(process.argv[2] || '.');

function copy(relative) {
  const src = path.join(root, relative);
  const dst = path.join(target, relative);
  const existing = fs.lstatSync(dst, {throwIfNoEntry: false});
  if (fs.lstatSync(src).isDirectory()) {
    if (existing && !existing.isDirectory()) throw Error('Expected directory: ' + dst);
    if (!existing) fs.mkdirSync(dst);
    for (const file of fs.readdirSync(src)) copy(path.join(relative, file));
  } else if (existing) {
    console.log('Preserved', dst, '— compare manually with', src);
  } else {
    fs.copyFileSync(src, dst, fs.constants.COPYFILE_EXCL);
  }
}

// Install the tracked toolkit paths only. Exclude per-user settings.
for (const dir of ['.claude', '.claude/agents', '.claude/hooks', '.claude/commands', 'docs', 'scripts', 'templates']) {
  const dst = path.join(target, dir);
  const existing = fs.lstatSync(dst, {throwIfNoEntry: false});
  if (!existing) fs.mkdirSync(dst);
  else if (!existing.isDirectory()) throw Error('Expected directory: ' + dst);
}
for (const file of ['.claude/agents/repo-overhaul', '.claude/hooks/protect-trash.cjs',
  '.claude/commands/overhaul-repo.md', '.claude/settings.json', 'templates/repo-overhaul',
  'scripts/repo-overhaul', 'docs/research']) copy(file);
