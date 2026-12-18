"""Build a client-ready skill directory from a single <name>.md file or a skill directory.

Outputs:
  <out>/SKILL.md            (with `name: <name>` injected when omitted)
  <out>/agents/openai.yaml  (synthesized from frontmatter when absent)
"""

import os
import re
import shutil
import stat
import sys
from pathlib import Path

import yaml

NAME = re.compile(r"^[a-z0-9][a-z0-9-]*$")
FRONTMATTER = re.compile(r"\A---\n(.*?)^---$\n?(.*)", re.S | re.M)


def title_from_name(name: str) -> str:
    return " ".join(part.capitalize() for part in name.split("-"))


def first_sentence(description: str) -> str:
    normalized = " ".join(description.split())
    return re.split(r"(?<=[.!?])\s", normalized, maxsplit=1)[0]


def make_writable(root: Path) -> None:
    for dirpath, dirnames, filenames in os.walk(root):
        path = Path(dirpath)
        path.chmod(path.stat().st_mode | stat.S_IWUSR)
        for filename in filenames:
            file_path = path / filename
            if not file_path.is_symlink():
                file_path.chmod(file_path.stat().st_mode | stat.S_IWUSR)


def parse_frontmatter(text: str, source: Path) -> tuple[dict, str, str]:
    normalized = text.replace("\r\n", "\n")
    match = FRONTMATTER.match(normalized)
    if not match:
        raise ValueError(f"{source}: missing YAML frontmatter")
    try:
        meta = yaml.safe_load(match[1])
    except yaml.YAMLError as error:
        raise ValueError(f"{source}: invalid YAML frontmatter: {error}") from error
    if not isinstance(meta, dict):
        raise ValueError(f"{source}: YAML frontmatter must be a mapping")
    return meta, match[1], match[2]


def render_openai_yaml(name: str, meta: dict) -> str:
    metadata = meta.get("metadata") if isinstance(meta.get("metadata"), dict) else {}
    description = meta["description"]
    interface = {
        "display_name": str(metadata.get("display_name") or title_from_name(name)),
        "short_description": str(metadata.get("short_description") or first_sentence(description)),
    }
    if metadata.get("default_prompt"):
        interface["default_prompt"] = str(metadata["default_prompt"])
    document: dict = {"interface": interface}
    if meta.get("disable-model-invocation") is True:
        document["policy"] = {"allow_implicit_invocation": False}
    return yaml.safe_dump(document, sort_keys=False, allow_unicode=True, width=4096)


def build_skill(name: str, source: Path, out: Path) -> None:
    if not NAME.match(name):
        raise ValueError(f"{source}: skill name {name!r} must match {NAME.pattern}")

    if source.is_dir():
        skill_md = source / "SKILL.md"
        if not skill_md.is_file():
            raise ValueError(f"{source}: missing SKILL.md")
    elif source.is_file():
        skill_md = source
    else:
        raise ValueError(f"{source}: expected a markdown file or skill directory")

    text = skill_md.read_text(encoding="utf-8")
    meta, frontmatter, body = parse_frontmatter(text, skill_md)

    declared_name = meta.get("name")
    if declared_name is not None and declared_name != name:
        raise ValueError(f"{skill_md}: frontmatter name {declared_name!r} must equal {name!r}")

    description = meta.get("description")
    if not isinstance(description, str) or not description.strip():
        raise ValueError(f"{skill_md}: missing description")

    if source.is_dir():
        shutil.copytree(source, out, symlinks=True)
        make_writable(out)
    else:
        out.mkdir(parents=True, exist_ok=True)

    rendered_md = text if declared_name is not None else f"---\nname: {name}\n{frontmatter}---\n{body}"
    (out / "SKILL.md").write_text(rendered_md, encoding="utf-8")

    openai_path = out / "agents" / "openai.yaml"
    if not openai_path.exists():
        openai_path.parent.mkdir(parents=True, exist_ok=True)
        openai_path.write_text(render_openai_yaml(name, meta), encoding="utf-8")


def main(argv: list[str]) -> int:
    if len(argv) != 4:
        print("usage: build_skill.py NAME SOURCE OUT", file=sys.stderr)
        return 2
    try:
        build_skill(argv[1], Path(argv[2]), Path(argv[3]))
    except ValueError as error:
        print(error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
