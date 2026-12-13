"""Measure the toolkit's shell scripts on disposable, instrumented copies."""
from pathlib import Path
from tempfile import TemporaryDirectory
import os
import shutil
import subprocess

from tree_sitter import Language, Parser
import tree_sitter_bash


ROOT = Path(__file__).resolve().parents[1]


def instrument_bash(source: Path, target: Path) -> set[str]:
    """Use syntax nodes, not observed execution, to enumerate possible hits."""
    parser = Parser(Language(tree_sitter_bash.language()))
    program = source.read_bytes()
    tree = parser.parse(program)
    if tree.root_node.has_error:
        raise ValueError(f"Cannot parse {source}")
    expected = set()

    def hit(node, outcome=""):
        line, column = node.start_point
        key = f"B{line + 1}.{column + 1}.{outcome}" if outcome else f"L{line + 1}"
        expected.add(key)
        return f"__record_hit {key}"

    def decision(node, command):
        # Keep the tested command in an if context as in the original, so a
        # false outcome is safe under errexit. Forward success or failure.
        return (f"{{ if {command}; then {hit(node, 'yes')}; true; "
                f"else {hit(node, 'no')}; false; fi; }}")

    def condition(node):
        if node.type == "binary_expression" and node.children[1].type in ("&&", "||"):
            left, op, right = node.children
            return f"{{ {condition(left)} {op.type} {condition(right)}; }}"
        return decision(node, f"[[ {render(node)} ]]")

    def render(node):
        kind = node.type
        if kind in ("for_statement", "while_statement", "c_style_for_statement"):
            raise ValueError("Extend the coverage probes before adding loops")
        if kind == "test_command":
            return f"{{ {hit(node)}; {condition(node.named_children[0])}; }}"
        if kind == "expansion" and any(c.type == ":-" for c in node.children):
            # Both parameter expansion paths matter even on a single line.
            name, fallback = node.text.decode()[2:-1].split(":-", 1)
            return ("${" + name + ":+$(" + hit(node, "set") + ")}"
                    "${" + name + ":-$(" + hit(node, "default") + ")" + fallback + "}")
        # Preserve original punctuation, quotes, redirections and whitespace.
        buf, offset = [], node.start_byte
        for child in node.children:
            buf.append(program[offset:child.start_byte].decode())
            if child.type == "esac" and not any(
                item.text.startswith(b"*)") for item in node.named_children if item.type == "case_item"
            ):
                buf.append(f"*) {hit(node, 'unmatched')} ;; ")
            code = render(child)
            if kind == "list" and child == node.children[0] and child.type not in ("list", "test_command"):
                code = decision(child, code)
            buf.append(code)
            if kind == "case_item" and child.type == ")":
                buf.append(f" {hit(node, 'arm')}; ")
            offset = child.end_byte
        buf.append(program[offset:node.end_byte].decode())
        text = "".join(buf)
        if kind == "negated_command":
            return decision(node, text)
        if kind == "variable_assignment" and node.parent.type == "declaration_command":
            return text
        if kind in ("command", "variable_assignment", "declaration_command", "case_statement"):
            return f"{{ {hit(node)}; {text}; }}"
        return text

    helper = f"""__record_hit() {{ printf '%s\\n' "$1" >> "$COVERAGE_DIR/{source.name}.hits"; }}\n"""
    target.write_text(helper + render(tree.root_node), encoding="utf8")
    subprocess.run(["bash", "-n", target], check=True)
    return expected


def measure():
    with TemporaryDirectory() as directory:
        work = Path(directory)
        for folder in ("scripts", "templates", ".claude", "docs/research"):
            shutil.copytree(ROOT / folder, work / folder, ignore=shutil.ignore_patterns("*.local.json"))
        (work / "tests").mkdir()
        shutil.copyfile(ROOT / "tests/install.sh", work / "tests/install.sh")
        expected = {}
        for path in sorted((ROOT / "scripts/repo-overhaul").glob("*.sh")):
            expected[path.name] = instrument_bash(path, work / path.relative_to(ROOT))
        ps = Path("scripts/repo-overhaul/install.ps1")
        result = subprocess.run(
            ["pwsh", "-NoProfile", "-NonInteractive", "-File", ROOT / "tests/coverage.ps1",
             ROOT / ps, work / ps], text=True, check=True, stdout=subprocess.PIPE,
        )
        expected[ps.name] = set(result.stdout.splitlines())
        subprocess.run(["bash", work / "tests/install.sh"], check=True, cwd=work,
                       env={**os.environ, "COVERAGE_DIR": str(work)})
        passed = True
        for name, possible in expected.items():
            actual = set((work / f"{name}.hits").read_text().splitlines())
            for prefix, label in (("L", "lines"), ("B", "branch outcomes")):
                keys = {key for key in possible if key.startswith(prefix)}
                if not keys:
                    raise ValueError(f"No {label} discovered for {name}")
                total, covered = len(keys), len(actual & keys)
                print(f"{name}: {label}: {covered}/{total} ({covered/total:.1%})")
                if missing := keys - actual:
                    print("Missed:", *sorted(missing))
                    passed = False
        return passed


if __name__ == "__main__":
    raise SystemExit(0 if measure() else 1)
