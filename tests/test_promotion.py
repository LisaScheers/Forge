import json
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

    def test_only_the_owner_can_approve_the_validated_run(self):
        jobs = yaml.safe_load((REPO / ".github/workflows/promote.yml").read_text())["jobs"]
        validate = jobs["validate"]
        self.assertIn("inputs.revision == github.sha", validate["if"])
        self.assertIn("github.actor == github.repository_owner", validate["if"])
        promote = jobs["promote"]
        self.assertEqual(promote["needs"], "validate")
        self.assertIn("needs.validate.result == 'success'", promote["if"])
        self.assertIn("github.run_attempt == 1", promote["if"])
        self.assertEqual(promote["environment"], "forge-release")
        _, approval, writer, publish = promote["steps"]
        self.assertEqual(approval["env"]["GH_TOKEN"], "${{ github.token }}")
        self.assertEqual(writer["with"]["permission-contents"], "write")
        self.assertEqual(writer["with"]["private-key"], "${{ secrets.FORGE_APP_PRIVATE_KEY }}")
        self.assertEqual(publish["env"]["GH_TOKEN"], "${{ steps.writer.outputs.token }}")
        with tempfile.TemporaryDirectory() as tmp:
            gh = Path(tmp) / "gh"
            gh.write_text("""#!/usr/bin/env bash
[[ "$*" == "api repos/owner/forge/actions/runs/77/approvals" ]] || exit 1
echo "$REVIEWS"
""")
            gh.chmod(0o755)
            review = {"user": {"login": "owner"}, "state": "approved", "environments": [{"name": "forge-release"}]}
            for reviews in ([], [review], [review, review], [review | {"state": "rejected"}],
                            [review | {"user": {"login": "other"}}], [review | {"environments": [{"name": "public-build"}]}]):
                env = dict(os.environ, PATH=f"{tmp}:{os.environ['PATH']}", REVIEWS=json.dumps(reviews),
                           GITHUB_REPOSITORY="owner/forge", GITHUB_RUN_ID="77", GITHUB_REPOSITORY_OWNER="owner")
                result = subprocess.run(["bash", "-c", approval["run"]], env=env, capture_output=True)
                self.assertEqual(result.returncode == 0, reviews == [review], reviews)

    def test_private_input_is_unavailable_to_promotion_and_scheduled_builds(self):
        def workflow(name):
            return yaml.safe_load((REPO / f".github/workflows/{name}.yml").read_text())["jobs"]

        for job in (workflow("promote")["validate"], workflow("update-flake-lock")["build"]):
            self.assertEqual(job["secrets"], {"FLAKE_INPUTS_TOKEN": "${{ secrets.FLAKE_INPUTS_TOKEN }}"})
        job = workflow("build-configurations")["build"]
        for guard in ("matrix.mode == 'private'", "github.event_name == 'workflow_dispatch'",
                      "inputs.private_asterion == true", "inputs.revision == ''", "github.ref == 'refs/heads/main'"):
            self.assertIn(guard, job["environment"])
        step = next(step for step in job["steps"] if "Asterion calibration" in step.get("name", ""))
        self.assertEqual(step["if"], "matrix.mode == 'private'")
        self.assertIn('$(git rev-parse HEAD)" == "$GITHUB_SHA"', step["run"])
        self.assertIn("${ARCHIVE:?private calibration is required}", step["run"])

    def test_public_and_private_matrix(self):
        script = REPO / ".github/scripts/route-asterion.sh"
        device = 'nixosConfigurations."asterion".config.system.build.toplevel'
        targets = [device, 'homeConfigurations."lisa@asterion".activationPackage',
                   'nixosConfigurations."atlas".config.system.build.toplevel', "ciVmTests.x86_64-linux"]

        def route(private, ref="refs/heads/main", event="workflow_dispatch", entries=targets):
            env = dict(os.environ, PRIVATE_ASTERION=private, GITHUB_REF=ref, GITHUB_EVENT_NAME=event)
            matrix = {"include": [{"target": t, "mode": "private"} for t in entries]}
            result = subprocess.run(["bash", script], input=json.dumps(matrix), env=env, text=True, capture_output=True)
            if result.returncode:
                self.assertFalse(result.stdout)
                return None
            return json.loads(result.stdout.removeprefix("configurations="))["include"]

        ordinary = route("false", event="pull_request")
        self.assertEqual([j["target"] for j in ordinary], targets)
        self.assertEqual([j["mode"] for j in ordinary], ["evaluate", "build", "build", "build"])
        self.assertEqual(route("true"), [{"target": device, "mode": "private"}])
        self.assertIsNone(route("true", ref="refs/heads/testing-nook"))
        self.assertIsNone(route("true", event="push"))
        self.assertIsNone(route("true", entries=[]))
        self.assertIsNone(route("false", entries=targets + [device]))
