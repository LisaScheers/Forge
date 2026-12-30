import os
from pathlib import Path
import subprocess
import tempfile
import unittest

import yaml


REPO = Path(__file__).resolve().parents[1]


class PromotionTest(unittest.TestCase):
    def test_only_approved_successful_current_main_can_advance(self):
        script = REPO / ".github/scripts/promote.sh"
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

    def test_workflow_secret_forwarding_and_revision_trust(self):
        promote = yaml.safe_load((REPO / ".github/workflows/promote.yml").read_text())
        build = yaml.safe_load((REPO / ".github/workflows/build-configurations.yml").read_text())
        update = yaml.safe_load((REPO / ".github/workflows/update-flake-lock.yml").read_text())

        # Promotion forwards ASTERION_CALIBRATION_BASE64 explicitly by name, never secrets: inherit.
        validate_secrets = promote["jobs"]["validate"]["secrets"]
        self.assertIsInstance(validate_secrets, dict)
        self.assertEqual(
            validate_secrets,
            {
                "ASTERION_CALIBRATION_BASE64": "${{ secrets.ASTERION_CALIBRATION_BASE64 }}",
                "FLAKE_INPUTS_TOKEN": "${{ secrets.FLAKE_INPUTS_TOKEN }}",
            },
        )
        self.assertNotIn("FORGE_PROMOTION_TOKEN", validate_secrets)

        # Scheduled lock updates must never pass ASTERION_CALIBRATION_BASE64 or inherit secrets.
        update_secrets = update["jobs"]["build"]["secrets"]
        self.assertIsInstance(update_secrets, dict)
        self.assertEqual(update_secrets, {"FLAKE_INPUTS_TOKEN": "${{ secrets.FLAKE_INPUTS_TOKEN }}"})

        # An alternate revision under a trusted ref must neither select asterion-build nor import calibration.
        build_job = build["jobs"]["build"]
        self.assertIn("(inputs.revision == '' || inputs.revision == github.sha)", build_job["environment"])
        calibration_step = next(
            step for step in build_job["steps"]
            if "Asterion calibration" in step.get("name", "")
        )
        self.assertEqual(calibration_step["env"]["REVISION"], "${{ inputs.revision }}")
        self.assertIn('"$REVISION" != "$GITHUB_SHA"', calibration_step["run"])
        self.assertIn("${ARCHIVE:?private calibration is required}", calibration_step["run"])
