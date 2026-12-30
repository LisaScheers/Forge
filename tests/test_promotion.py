import os
from pathlib import Path
import subprocess
import tempfile
import unittest


class PromotionTest(unittest.TestCase):
    def test_only_approved_successful_current_main_can_advance(self):
        script = Path(__file__).resolve().parents[1] / ".github/scripts/promote.sh"
        with tempfile.TemporaryDirectory() as tmp:
            gh = Path(tmp) / "gh"
            gh.write_text("""#!/usr/bin/env bash
if [[ $2 == --method ]]; then
  echo "$*" > write
else
  echo "$MAIN"
fi
""")
            gh.chmod(0o755)
            sha = "a" * 40
            env = dict(os.environ, PATH=f"{tmp}:{os.environ['PATH']}", GH_TOKEN="fixture",
                       BOOTSTRAP="false", REVISION=sha, GITHUB_SHA=sha, MAIN=sha, GITHUB_REF="refs/heads/main",
                       GITHUB_REPOSITORY="fixture/forge", VALIDATION="success")
            for key, value in (("GH_TOKEN", ""), ("VALIDATION", "failure"), ("VALIDATION", "skipped"),
                               ("VALIDATION", "cancelled"), ("BOOTSTRAP", "other"),
                               ("GITHUB_REF", "refs/heads/testing-nook"), ("MAIN", "b" * 40),
                               ("REVISION", "c" * 40)):
                with self.subTest(key=key):
                    result = subprocess.run(["bash", script], cwd=tmp, env=env | {key: value}, capture_output=True)
                    self.assertNotEqual(result.returncode, 0)
                    self.assertFalse((Path(tmp) / "write").exists())
            subprocess.run(["bash", script], cwd=tmp, env=env, check=True)
            self.assertEqual((Path(tmp) / "write").read_text().strip(),
                             f"api --method PATCH repos/fixture/forge/git/refs/heads/forge-release -f sha={sha} -F force=false")
            subprocess.run(["bash", script], cwd=tmp, env=env | {"BOOTSTRAP": "true"}, check=True)
            self.assertEqual((Path(tmp) / "write").read_text().strip(),
                             f"api --method POST repos/fixture/forge/git/refs -f ref=refs/heads/forge-release -f sha={sha}")
