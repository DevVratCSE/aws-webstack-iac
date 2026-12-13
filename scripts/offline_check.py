#!/usr/bin/env python3
"""Offline sanity checks that need neither terraform nor ansible installed.

What it checks:
  1. Every *.tf / *.hcl / *.tfvars.example file parses as HCL2.
  2. Every YAML file parses (workflows, Ansible, Molecule, linter configs).
  3. Terraform wiring, per root/module directory:
       - each `var.X` is declared, each `local.X` is defined;
       - every variable and output has a description;
       - each module call passes only variables the module declares and
         every variable without a default;
       - each `module.M.O` reference names an output that module M exports;
       - templatefile() variables cover every ${...} placeholder in the template;
       - keys in *.tfvars.example are declared variables.
  4. Ansible: every `server_hardening_*` / `web_*` variable used in a role is
     defined in its defaults (or registered); the SSH port agrees across
     Terraform, group_vars, Molecule and the dynamic inventory.

It is a static approximation: `terraform validate` and `ansible-lint` remain
the source of truth once those tools are installed.

Usage:  python scripts/offline_check.py   (exit code 1 on any error)
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

try:
    import hcl2
    import yaml
except ImportError as exc:  # pragma: no cover
    sys.exit(f"missing dependency ({exc}); run: make venv")

ROOT = Path(__file__).resolve().parent.parent
TF_DIR = ROOT / "terraform"
ANSIBLE_DIR = ROOT / "ansible"

errors: list[str] = []
notes: list[str] = []


def err(msg: str) -> None:
    errors.append(msg)


def rel(p: Path) -> str:
    return str(p.relative_to(ROOT))


# ---------------------------------------------------------------------------
# 1 + 2: parsing
# ---------------------------------------------------------------------------

SKIP_PARTS = {".terraform", ".venv", "collections", ".cache", ".ansible"}


def wanted(p: Path) -> bool:
    return not (SKIP_PARTS & set(p.relative_to(ROOT).parts))


def scalar(value):
    """Some hcl2 builds (e.g. the fork Checkov installs) wrap attribute values in lists."""
    while isinstance(value, list) and len(value) == 1:
        value = value[0]
    return value


def parse_hcl(path: Path) -> dict:
    with path.open() as fh:
        return hcl2.load(fh)


def check_parsing() -> dict[Path, dict]:
    parsed: dict[Path, dict] = {}
    hcl_files = sorted(
        p
        for p in list(ROOT.rglob("*.tf"))
        + list(ROOT.rglob("*.tfvars.example"))
        + list(ROOT.rglob("*.hcl.example"))
        + [ROOT / ".tflint.hcl"]
        if wanted(p)
    )
    for path in hcl_files:
        try:
            parsed[path] = parse_hcl(path)
        except Exception as exc:  # noqa: BLE001 - report every parser failure
            err(f"HCL parse error in {rel(path)}: {exc}")
    notes.append(f"parsed {len(hcl_files)} HCL files")

    yaml_files = sorted(
        p
        for p in list(ROOT.rglob("*.yml")) + list(ROOT.rglob("*.yaml")) + [ANSIBLE_DIR / ".ansible-lint"]
        if wanted(p)
    )
    for path in yaml_files:
        try:
            with path.open() as fh:
                list(yaml.safe_load_all(fh))
        except yaml.YAMLError as exc:
            err(f"YAML parse error in {rel(path)}: {exc}")
    notes.append(f"parsed {len(yaml_files)} YAML files")
    return parsed


# ---------------------------------------------------------------------------
# 3: Terraform wiring
# ---------------------------------------------------------------------------

META_ARGS = {"source", "version", "count", "for_each", "depends_on", "providers"}
COMMENT_RE = re.compile(r"(^|\s)(#|//).*$", re.MULTILINE)


def strip_comments(text: str) -> str:
    # Good enough for this repo: no '#' or '//' inside strings that matter here.
    return COMMENT_RE.sub("", text)


def blocks(doc: dict, kind: str) -> dict:
    """Flatten python-hcl2 block lists ({kind: [{name: body}, ...]}) into {name: body}."""
    out: dict = {}
    for item in doc.get(kind, []) or []:
        for name, body in item.items():
            out[name.strip('"')] = body
    return out


def dir_inventory(directory: Path, parsed: dict[Path, dict]) -> dict:
    inv = {"variables": {}, "outputs": {}, "locals": set(), "modules": {}, "text": ""}
    for tf in sorted(directory.glob("*.tf")):
        doc = parsed.get(tf, {})
        inv["variables"].update(blocks(doc, "variable"))
        inv["outputs"].update(blocks(doc, "output"))
        inv["modules"].update(blocks(doc, "module"))
        for loc in doc.get("locals", []) or []:
            inv["locals"].update(loc.keys())
        inv["text"] += strip_comments(tf.read_text()) + "\n"
    return inv


def check_terraform(parsed: dict[Path, dict]) -> None:
    dirs = sorted({p.parent for p in parsed if p.suffix == ".tf"})
    inventories = {d: dir_inventory(d, parsed) for d in dirs}

    for d, inv in inventories.items():
        text = inv["text"]
        # var.X declared
        for name in sorted(set(re.findall(r"\bvar\.([A-Za-z_][\w-]*)", text))):
            if name not in inv["variables"]:
                err(f"{rel(d)}: var.{name} is used but not declared")
        # unused variables (warning-level, reported as error to keep the tree tidy)
        for name in inv["variables"]:
            if not re.search(rf"\bvar\.{re.escape(name)}\b", text):
                err(f"{rel(d)}: variable '{name}' is declared but never used")
        # local.X defined
        for name in sorted(set(re.findall(r"\blocal\.([A-Za-z_][\w-]*)", text))):
            if name not in inv["locals"]:
                err(f"{rel(d)}: local.{name} is used but not defined")
        # descriptions
        for kind in ("variables", "outputs"):
            for name, body in inv[kind].items():
                if not scalar(body.get("description")):
                    err(f"{rel(d)}: {kind[:-1]} '{name}' has no description")

        # module calls
        for mod_name, body in inv["modules"].items():
            source = str(scalar(body.get("source", ""))).strip('"')
            target = (d / source).resolve()
            if target not in inventories:
                err(f"{rel(d)}: module '{mod_name}' source {source} not found")
                continue
            mod = inventories[target]
            passed = {k for k in body if k not in META_ARGS and not k.startswith("__")}
            for arg in sorted(passed - set(mod["variables"])):
                err(f"{rel(d)}: module '{mod_name}' passes unknown variable '{arg}'")
            for var_name, vbody in mod["variables"].items():
                if "default" not in vbody and var_name not in passed:
                    err(f"{rel(d)}: module '{mod_name}' is missing required variable '{var_name}'")

        # module.M.O references
        for mod_name, out_name in sorted(set(re.findall(r"\bmodule\.([\w-]+)(?:\[[^\]]*\])?\.([\w-]+)", text))):
            if mod_name not in inv["modules"]:
                err(f"{rel(d)}: reference to undeclared module '{mod_name}'")
                continue
            source = str(scalar(inv["modules"][mod_name].get("source", ""))).strip('"')
            target = (d / source).resolve()
            if target in inventories and out_name not in inventories[target]["outputs"]:
                err(f"{rel(d)}: module.{mod_name}.{out_name} is not an output of {source}")

        # templatefile() placeholders
        for tpl, args in re.findall(r'templatefile\(\s*"\$\{path\.module\}/([^"]+)"\s*,\s*\{(.*?)\}\s*\)', text, re.S):
            tpl_path = d / tpl
            if not tpl_path.exists():
                err(f"{rel(d)}: template {tpl} not found")
                continue
            given = set(re.findall(r"^\s*([A-Za-z_]\w*)\s*=", args, re.M))
            used = set(re.findall(r"(?<!\$)\$\{\s*([A-Za-z_]\w*)", tpl_path.read_text()))
            for missing in sorted(used - given):
                err(f"{rel(tpl_path)}: placeholder ${{{missing}}} not passed by templatefile()")
            for extra in sorted(given - used):
                err(f"{rel(d)}: templatefile() passes '{extra}' which {tpl} never uses")

    # tfvars examples
    for example in ROOT.rglob("terraform.tfvars.example"):
        inv = inventories.get(example.parent.resolve()) or inventories.get(example.parent)
        if inv is None:
            continue
        for key in parsed.get(example, {}):
            if not key.startswith("__") and key not in inv["variables"]:
                err(f"{rel(example)}: '{key}' is not a variable of {rel(example.parent)}")

    notes.append(f"checked wiring of {len(dirs)} Terraform directories")


# ---------------------------------------------------------------------------
# 4: Ansible
# ---------------------------------------------------------------------------

def load_yaml(path: Path):
    with path.open() as fh:
        return yaml.safe_load(fh)


def check_ansible() -> None:
    for role_dir in sorted((ANSIBLE_DIR / "roles").iterdir()):
        prefix = role_dir.name + "_"
        defaults = load_yaml(role_dir / "defaults" / "main.yml") or {}
        defined = set(defaults)
        text = ""
        for f in sorted(role_dir.rglob("*")):
            if f.is_file() and f.suffix in {".yml", ".j2"}:
                content = f.read_text()
                text += content
                defined.update(re.findall(r"^\s*register:\s*(\w+)", content, re.M))
        for name in sorted(set(re.findall(rf"\b({re.escape(prefix)}\w+)", text))):
            if name not in defined:
                err(f"ansible role {role_dir.name}: '{name}' is used but not defined in defaults or registered")
        for name in defaults:
            if not name.startswith(prefix):
                err(f"ansible role {role_dir.name}: default '{name}' lacks the '{prefix}' prefix")
            elif text.count(name) < 2:  # defined once in defaults, never used
                err(f"ansible role {role_dir.name}: default '{name}' is never used")

    # SSH port must agree everywhere.
    ports: dict[str, str] = {}
    tf_vars = (TF_DIR / "envs" / "dev" / "variables.tf").read_text()
    m = re.search(r'variable "ssh_port" \{.*?default\s*=\s*(\d+)', tf_vars, re.S)
    ports["terraform envs/dev ssh_port"] = m.group(1) if m else "?"
    ports["group_vars/web.yml"] = str(load_yaml(ANSIBLE_DIR / "group_vars" / "web.yml")["server_hardening_ssh_port"])
    ports["role default"] = str(load_yaml(ANSIBLE_DIR / "roles/server_hardening/defaults/main.yml")["server_hardening_ssh_port"])
    mol = load_yaml(ANSIBLE_DIR / "molecule/default/molecule.yml")
    ports["molecule group_vars"] = str(mol["provisioner"]["inventory"]["group_vars"]["web"]["server_hardening_ssh_port"])
    ports["molecule verify"] = str(load_yaml(ANSIBLE_DIR / "molecule/default/verify.yml")[0]["vars"]["expected_ssh_port"])
    ports["aws_ec2 inventory"] = str(load_yaml(ANSIBLE_DIR / "inventory/aws_ec2.yml")["compose"]["ansible_port"])
    static = load_yaml(ANSIBLE_DIR / "inventory/static/hosts.yml")
    ports["static inventory"] = str(static["all"]["children"]["web"]["vars"]["ansible_port"])
    if len(set(ports.values())) != 1:
        err(f"SSH port mismatch: {ports}")
    notes.append(f"SSH port consistent across {len(ports)} places: {sorted(set(ports.values()))}")


def main() -> int:
    parsed = check_parsing()
    check_terraform(parsed)
    check_ansible()
    for n in notes:
        print(f"ok   {n}")
    for e in errors:
        print(f"FAIL {e}")
    print(f"\n{len(errors)} problem(s) found")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
