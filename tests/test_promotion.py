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
        script = REPO / ".github/scripts/route-matrix.sh"
        device = 'nixosConfigurations."asterion".config.system.build.toplevel'
        targets = [device, "ciChecks.aarch64-linux",
                   'nixosConfigurations."atlas".config.system.build.toplevel', "ciVmTests.x86_64-linux"]

        def route(private, ref="refs/heads/main", event="workflow_dispatch", entries=targets):
            env = dict(os.environ, PRIVATE_ASTERION=private, GITHUB_REF=ref, GITHUB_EVENT_NAME=event)
            matrix = {"include": [{"target": t, "mode": "private"} for t in entries]}
            result = subprocess.run(["bash", script], input=json.dumps(matrix), env=env, text=True, capture_output=True)
            if result.returncode:
                self.assertFalse(result.stdout)
                return None
            return {key: json.loads(value)["include"] for key, value in
                    (line.split("=", 1) for line in result.stdout.splitlines())}

        vega = ['darwinConfigurations."vega".system']
        fleet = targets + vega + ["ciChecks.aarch64-darwin"]
        public = route("false", event="pull_request", entries=fleet)
        self.assertEqual(public["vega"], [{"target": t, "mode": "build"} for t in vega])
        ordinary = public["configurations"]
        self.assertEqual([j["target"] for j in ordinary], targets + ["ciChecks.aarch64-darwin"])
        self.assertEqual([j["mode"] for j in ordinary], ["evaluate", "build", "build", "build", "build"])
        self.assertEqual(route("true", entries=fleet), {"configurations": [{"target": device, "mode": "private"}]})
        self.assertIsNone(route("true", ref="refs/heads/testing-nook"))
        self.assertIsNone(route("true", event="push"))
        self.assertIsNone(route("true", entries=[]))
        self.assertIsNone(route("false", entries=targets + [device]))

    def test_vega_requires_the_current_runs_zed_artifact_and_full_validation(self):
        jobs = yaml.safe_load((REPO / ".github/workflows/build-configurations.yml").read_text())["jobs"]
        producer = jobs["zed-deps"]
        app = jobs["zed-app"]
        vega = jobs["vega"]
        self.assertNotIn("secrets.", json.dumps(producer))
        self.assertEqual(app["environment"], "public-build")
        self.assertNotIn("FLAKE_INPUTS_TOKEN", json.dumps(app))
        self.assertEqual(app["needs"], ["matrix", "zed-deps"])
        self.assertEqual(vega["needs"], ["matrix", "zed-app"])
        pull, validate, export, save, publish = vega["steps"][-5:]
        self.assertEqual(export["id"], "export-aurora")
        self.assertEqual(save["if"], "steps.export-aurora.outcome == 'success'")
        self.assertEqual(validate, jobs["build"]["steps"][-1])
        self.assertNotIn("if", validate)
        self.assertNotIn("continue-on-error", validate)
        self.assertIn("&& 'attic-publish' || 'public-build'", vega["environment"])
        for condition in (vega["environment"], publish["if"]):
            for guard in ("vars.ATTIC_PUBLIC_KEY != ''", "github.event_name == 'push'",
                          "github.ref == 'refs/heads/main'", "github.ref_protected", "inputs.revision == ''",
                          """matrix.target == 'darwinConfigurations."vega".system'"""):
                self.assertIn(guard, condition)
        self.assertIn("success()", publish["if"])
        self.assertEqual(publish["env"]["ATTIC_TOKEN"], "${{ secrets.ATTIC_PUSH_TOKEN }}")
        self.assertEqual(pull["env"]["ATTIC_TOKEN"], "${{ secrets.ATTIC_READ_TOKEN }}")
        self.assertEqual(json.dumps(jobs).count("secrets.ATTIC_PUSH_TOKEN"), 1)
        self.assertIn(".#packages.aarch64-darwin.aurora-viewer.outPath", pull["run"])
        self.assertIn('attic.sh pull "$path"', pull["run"])
        app_pull = next(step for step in app["steps"] if "attic.sh pull" in step.get("run", ""))
        self.assertEqual(app_pull["env"]["ATTIC_TOKEN"], pull["env"]["ATTIC_TOKEN"])
        self.assertEqual(app_pull["env"]["EXPECTED"], "${{ steps.app.outputs.expected }}")
        self.assertIn("for package in zed-editor aurora-viewer; do", publish["run"])
        self.assertIn(".#packages.aarch64-darwin.$package.outPath", publish["run"])
        self.assertIn('attic.sh push "$path"', publish["run"])
        guard = vega["steps"][0]
        for result, artifact in [("success", "123"), ("success", ""), ("success", "1,2"),
                                 ("failure", "123"), ("cancelled", "123"), ("skipped", "123")]:
            env = dict(os.environ, RESULT=result, ARTIFACT=artifact)
            run = subprocess.run(["bash", "-c", guard["run"]], env=env)
            self.assertEqual(run.returncode == 0, (result, artifact) == ("success", "123"))
        for job, parent in ((app, "zed-deps"), (vega, "zed-app")):
            first = job["steps"][0]
            self.assertEqual(first["run"], guard["run"])
            self.assertEqual(first["env"]["RESULT"], "${{ needs." + parent + ".result }}")
            self.assertEqual(first["env"]["ARTIFACT"], "${{ needs." + parent + ".outputs.artifact }}")
            download = next(step for step in job["steps"] if step.get("uses", "").startswith("actions/download-artifact@"))
            self.assertEqual(download["with"]["artifact-ids"], first["env"]["ARTIFACT"])
            self.assertEqual(download["with"]["digest-mismatch"], "error")
            self.assertNotIn("run-id", download["with"])
        self.assertNotIn("if", download)
        verify = next(step for step in vega["steps"] if "app-cache.sh import" in step.get("run", ""))
        self.assertIn(".#packages.aarch64-darwin.zed-editor.outPath", verify["run"])
        self.assertNotIn("if", verify)
        self.assertNotIn("continue-on-error", verify)
        self.assertLess(vega["steps"].index(verify), vega["steps"].index(validate))

    def test_only_public_zed_dependencies_and_applications_are_cached(self):
        jobs = yaml.safe_load((REPO / ".github/workflows/build-configurations.yml").read_text())["jobs"]
        caches = [(job, step) for job, spec in jobs.items() for step in spec["steps"]
                  if step.get("uses", "").startswith("actions/cache")]
        self.assertEqual([job for job, _ in caches], ["zed-deps", "zed-deps", "zed-app", "zed-app", "vega", "vega"])
        zed, save_zed, app, save_app, aurora, save_aurora = [step for _, step in caches]
        for restore, save, name, path in ((zed, save_zed, "zed", "zed.export"),
                                          (app, save_app, "app", "zed-app"),
                                          (aurora, save_aurora, "aurora", "aurora")):
            self.assertEqual(restore["with"], save["with"])
            self.assertEqual(set(restore["with"]), {"key", "path"})
            self.assertIn("${{ steps." + name + ".outputs.expected }}", restore["with"]["key"])
            self.assertEqual(restore["with"]["path"].splitlines(),
                             ["${{ runner.temp }}/" + path + suffix for suffix in ("", ".sha256")])
        steps = {step.get("id"): step for step in jobs["vega"]["steps"]}
        self.assertEqual(steps["aurora"]["if"], "vars.ATTIC_PUBLIC_KEY == ''")
        self.assertIn(".#packages.aarch64-darwin.aurora-viewer.outPath", steps["aurora"]["run"])
        self.assertIn("""matrix.target == 'darwinConfigurations."vega".system'""", steps["export-aurora"]["if"])
        self.assertEqual(app["if"], "vars.ATTIC_PUBLIC_KEY == ''")
        upload = next(step for step in jobs["zed-app"]["steps"] if step.get("id") == "upload")
        self.assertEqual(upload["with"]["path"], app["with"]["path"])
        for writer in (save_zed, save_app, steps["export-aurora"]):
            self.assertIn("github.event_name == 'push' && github.ref == 'refs/heads/main' && inputs.revision == ''",
                          writer["if"])
            self.assertIn("github.event_name == 'pull_request' && github.event.pull_request.head.repo.full_name == github.repository",
                          writer["if"])

    def test_application_import_requires_intact_export_and_exact_store_path(self):
        script = REPO / ".github/scripts/app-cache.sh"
        shell = "/bin/bash" if Path("/bin/bash").exists() else "bash"
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for name, body in (("nix", 'cat "$3/app.export" "$3/refs"'), ("nix-store", """
case "$1" in
  --query) echo /nix/store/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-libiconv ;;
  --export) echo "$2" ;;
  --realise) exit "$REF_STATUS" ;;
  --import) touch imported; echo "$OUTPUT" ;;
  *) exit 1 ;;
esac
""")):
                cmd = root / name
                cmd.write_text(f"#!/usr/bin/env bash\n{body}\n")
                cmd.chmod(0o755)
            viewer = "/nix/store/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb-aurora-viewer-1"
            env = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}", RUNNER_TEMP=tmp,
                       EXPECTED=viewer, OUTPUT=viewer, REF_STATUS="0")

            def run(mode, **changes):
                (root / "imported").unlink(missing_ok=True)
                result = subprocess.run([shell, script, mode], cwd=tmp, env=env | changes, capture_output=True)
                return result.returncode, (root / "imported").exists()

            self.assertEqual(run("export", EXPECTED=viewer.replace("aurora-viewer", "home")), (1, False))
            self.assertEqual(run("export"), (0, False))
            self.assertEqual(run("restore"), (0, True))
            self.assertEqual(run("restore", OUTPUT=viewer + "\n/other"), (1, True))
            self.assertEqual(run("restore", REF_STATUS="1"), (0, False))
            self.assertEqual(run("restore", EXPECTED=viewer + "2"), (0, False))
            (root / "aurora/app.export").write_text("corrupt")
            self.assertEqual(run("restore"), (0, False))
            zed = viewer.replace("aurora-viewer", "zed-editor")
            env.update(EXPECTED=zed, OUTPUT=zed)
            self.assertEqual(run("export", EXPECTED=zed.replace("editor", "editor-deps")), (1, False))
            self.assertEqual(run("import"), (1, False))
            self.assertEqual(run("export"), (0, False))
            self.assertEqual(run("import"), (0, True))
            self.assertEqual(run("import", EXPECTED=zed + "2"), (1, False))
            self.assertEqual(run("import", OUTPUT=viewer), (1, True))
            self.assertEqual(run("import", REF_STATUS="1"), (1, False))
            (root / "zed-app/app.export").write_text("corrupt")
            self.assertEqual(run("import"), (1, False))
            self.assertEqual(run("restore"), (0, False))

    def test_zed_cache_reuses_only_an_intact_exact_hit_and_propagates_failures(self):
        job = yaml.safe_load((REPO / ".github/workflows/build-configurations.yml").read_text())["jobs"]["zed-deps"]
        steps = {step.get("id"): step for step in job["steps"]}
        shell = "/bin/bash" if Path("/bin/bash").exists() else "bash"
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            archive = root / "zed.export"
            for name, body in (("nix", """
case "$1" in
  eval) echo /nix/store/expected ;;
  hash) cat "$3" ;;
  build) ln -s "$BUILD_OUTPUT" "$4" ;;
  *) exit 1 ;;
esac
"""), ("nix-store", 'echo fresh; exit "$EXPORT_STATUS"')):
                cmd = root / name
                cmd.write_text(f"#!/usr/bin/env bash\n{body}\n")
                cmd.chmod(0o755)
            output = root / "outputs"
            env = dict(os.environ, **job["env"], PATH=f"{root}:{os.environ['PATH']}", RUNNER_TEMP=tmp,
                       GITHUB_OUTPUT=str(output), BUILD_OUTPUT="/nix/store/expected", EXPORT_STATUS="0")
            subprocess.run([shell, "-c", steps["zed"]["run"]], env=env, check=True)
            self.assertEqual(output.read_text(), "expected=/nix/store/expected\n")
            env["EXPECTED"] = "/nix/store/expected"

            def prepare(hit, **changes):
                (root / "zed-deps").unlink(missing_ok=True)
                return subprocess.run([shell, "-c", steps["prepare-zed"]["run"]],
                                      env=env | {"CACHE_HIT": hit} | changes, capture_output=True)

            self.assertEqual(prepare("false").returncode, 0)
            self.assertEqual(archive.read_text(), "fresh\n")
            self.assertEqual(prepare("true", EXPORT_STATUS="77").returncode, 0)
            archive.write_text("corrupt")
            self.assertEqual(prepare("true").returncode, 0)
            self.assertEqual(archive.read_text(), "fresh\n")
            self.assertNotEqual(prepare("true", EXPECTED="/nix/store/changed").returncode, 0)
            self.assertFalse(archive.exists())
            self.assertEqual(prepare("true").returncode, 0)
            self.assertEqual(prepare("false", EXPORT_STATUS="77").returncode, 77)

    def test_zed_rejects_unexpected_dependency_outputs(self):
        jobs = yaml.safe_load((REPO / ".github/workflows/build-configurations.yml").read_text())["jobs"]
        verify = next(step["run"] for step in jobs["zed-app"]["steps"]
                      if step.get("name") == "Verify the imported path against the pinned derivation")
        # macOS Bash 3.2 can continue after a false [[ ... ]] under set -e.
        shell = "/bin/bash" if Path("/bin/bash").exists() else "bash"
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            archive = root / "zed-deps/zed.export"
            archive.parent.mkdir()
            for name, body in (("nix", 'echo /nix/store/expected'), ("nix-store", "cat")):
                cmd = root / name
                cmd.write_text(f"#!/usr/bin/env bash\n{body}\n")
                cmd.chmod(0o755)
            env = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}", RUNNER_TEMP=tmp)
            for output in ("", "/nix/store/other", "/nix/store/expected\n/nix/store/other", "/nix/store/expected"):
                archive.write_text(output)
                run = subprocess.run([shell, "-c", verify], env=env, capture_output=True)
                self.assertEqual(run.returncode == 0, output == "/nix/store/expected", output)
