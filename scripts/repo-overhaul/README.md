# scripts/repo-overhaul

The shell installers scaffold files from templates without invoking Claude
Code. Use the copy utility to install the [Claude Code toolkit](../../.claude/agents/repo-overhaul/).

## Files

| File | Platform | Purpose |
|---|---|---|
| `install.sh` | macOS / Linux / WSL / Git Bash | Detect stack, prompt for metadata, copy templates with placeholder substitution. |
| `install.ps1` | Windows PowerShell 5.1+ / pwsh 7+ | Same as `install.sh`. |
| `detect-stack.sh` | Bash | Identify Node, Python, Rust, Go, Ruby, mixed or unknown projects. |
| `copy-toolkit.cjs` | Node.js 18+ | Copy toolkit files into the target directory, preserving existing files. |

## Quickstart

From the repo you want to overhaul:

```bash
# macOS / Linux / WSL
bash /path/to/repo-overhaul/scripts/repo-overhaul/install.sh

# Windows
pwsh C:\path\to\repo-overhaul\scripts\repo-overhaul\install.ps1
```

For unattended installs, append `--defaults` in Bash or `-Defaults` in PowerShell.
These use the directory name, Git author (or `unknown`) and MIT.

The script will:

1. Detect your stack (Node / Python / Rust / Go).
2. Prompt for project name, author, and license (defaults to MIT).
3. Copy every applicable template from
   [`templates/repo-overhaul/`](../../templates/repo-overhaul/) with placeholders
   filled in.
4. Skip any file that already exists (idempotent — safe to re-run).
5. Print a punch-list of manual follow-ups (CODEOWNERS, secrets, etc.).

## What gets created

```
<repo-root>/
├── LICENSE
├── README.md                 ← only if missing
├── CONTRIBUTING.md
├── CODE_OF_CONDUCT.md
├── SECURITY.md
├── CHANGELOG.md
├── .editorconfig
├── .gitattributes
├── .nvmrc                    ← node stack only
├── .prettierrc.json          ← node stack only
└── .github/
    ├── ISSUE_TEMPLATE/
    │   ├── bug_report.yml
    │   ├── feature_request.yml
    │   └── config.yml
    ├── PULL_REQUEST_TEMPLATE.md
    ├── dependabot.yml          ← Node and Python
    ├── FUNDING.yml
    ├── CODEOWNERS
    └── workflows/
        ├── ci.yml              ← Node, Python with pip or Python with uv
        └── release-please.yml  ← Node only
```

## Going deeper (sub-agents)

For tasks that need code-aware reasoning — rewriting a complex README, picking
the right linter for a mixed project, generating accurate badges — invoke the
matching sub-agent from Claude Code:

```
/agent repo-auditor                ← score current state
/agent readme-rewriter             ← generate README based on repo content
/agent linter-setup                ← pick Biome vs ESLint+Prettier vs Ruff
/agent ci-architect                ← matrix workflow tailored to stack
/agent changelog-bootstrapper      ← Release Please vs Changesets
```

See [`.claude/agents/repo-overhaul/README.md`](../../.claude/agents/repo-overhaul/README.md)
for the full list.

## Tests and coverage

Run from the toolkit root with Bash, Git, Node.js 18+ and PowerShell 7
(`pwsh`). The smoke suite skips PowerShell when absent. The coverage check
requires it. The tests use temporary directories and synthetic Git settings.

```bash
bash tests/install.sh
npx --yes c8@10.1.3 --all --100 --include='**/*.cjs' --reports-dir "$(mktemp -d)" bash tests/install.sh

# In a Python 3.12 virtual environment
python -m pip install tree-sitter==0.27.0 tree-sitter-bash==0.25.1
python tests/coverage.py
```

c8 measures both JavaScript files. The shell check instruments temporary
copies using the Bash and PowerShell syntax trees. It counts logical statement
start lines, both outcomes of conditions and short-circuit operands, default
value paths and case/switch arms. A missed line or outcome fails the check.
These checks exercise local scaffolding. They do not run GitHub Actions or
Claude Code.
