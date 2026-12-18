import tempfile
import unittest
from pathlib import Path

import yaml

from build_skill import build_skill


class BuildSkillTests(unittest.TestCase):
    def test_single_file_skill_generates_structure_and_keeps_skill_md(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            source = root / "nix-dependencies.md"
            content = (
                "---\n"
                "name: nix-dependencies\n"
                "description: First sentence. Second sentence.\n"
                "---\n\n"
                "# Nix dependencies\n"
            )
            source.write_text(content, encoding="utf-8")
            out = root / "out"

            build_skill("nix-dependencies", source, out)

            self.assertEqual((out / "SKILL.md").read_text(encoding="utf-8"), content)
            openai = yaml.safe_load((out / "agents" / "openai.yaml").read_text(encoding="utf-8"))
            self.assertEqual(
                openai,
                {
                    "interface": {
                        "display_name": "Nix Dependencies",
                        "short_description": "First sentence.",
                    }
                },
            )

    def test_omitted_name_is_injected_and_manual_policy_carried_over(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            source = root / "quick-check.md"
            source.write_text(
                "---\n"
                "description: Run a quick check.\n"
                "disable-model-invocation: true\n"
                "metadata:\n"
                "  display_name: Quick Check Tool\n"
                "  short_description: Short UI label\n"
                "  default_prompt: Use $quick-check now.\n"
                "---\n\n"
                "Body.\n",
                encoding="utf-8",
            )
            out = root / "out"

            build_skill("quick-check", source, out)

            rendered = (out / "SKILL.md").read_text(encoding="utf-8")
            self.assertTrue(rendered.startswith("---\nname: quick-check\ndescription: Run a quick check.\n"))
            openai = yaml.safe_load((out / "agents" / "openai.yaml").read_text(encoding="utf-8"))
            self.assertEqual(
                openai,
                {
                    "interface": {
                        "display_name": "Quick Check Tool",
                        "short_description": "Short UI label",
                        "default_prompt": "Use $quick-check now.",
                    },
                    "policy": {"allow_implicit_invocation": False},
                },
            )

    def test_directory_skill_preserves_references_and_generates_missing_openai_yaml(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            source = root / "my-tool"
            (source / "references").mkdir(parents=True)
            (source / "SKILL.md").write_text("---\nname: my-tool\ndescription: Use my tool.\n---\nBody.\n", encoding="utf-8")
            (source / "references" / "extra.md").write_text("Extra\n", encoding="utf-8")
            out = root / "out"

            build_skill("my-tool", source, out)

            self.assertEqual((out / "references" / "extra.md").read_text(encoding="utf-8"), "Extra\n")
            openai = yaml.safe_load((out / "agents" / "openai.yaml").read_text(encoding="utf-8"))
            self.assertEqual(openai["interface"]["display_name"], "My Tool")

    def test_mismatched_frontmatter_name_fails(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            source = root / "foo.md"
            source.write_text("---\nname: bar\ndescription: Mismatch.\n---\n", encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "must equal 'foo'"):
                build_skill("foo", source, root / "out")


if __name__ == "__main__":
    unittest.main()
