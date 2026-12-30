"""Check CI download recovery and failure propagation without real builds."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / ".github/scripts/build-configuration.sh"


class CiBuildTest(unittest.TestCase):
    shell = "bash"

    def run_build(self, message, failures=1, checks="", target="test-target", mode="build"):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            attempts = root / "attempts"
            attempts.write_text("0")
            nix = root / "nix"
            nix.write_text('''#!/usr/bin/env bash
printf '%s\n' "$@" > "$ARGS_FILE"
count=$(<"$ATTEMPTS_FILE")
count=$((count + 1))
echo "$count" > "$ATTEMPTS_FILE"
if (( count <= FAIL_ATTEMPTS )); then
  echo "$FAIL_MESSAGE" >&2
  exit 77
fi
''')
            nix.chmod(0o755)
            sleep = root / "sleep"
            sleep.write_text("#!/usr/bin/env bash\nexit 0\n")
            sleep.chmod(0o755)
            result = subprocess.run(
                [self.shell, str(SCRIPT)], capture_output=True, text=True,
                env={
                    # Never inherit the caller's TARGET or CHECKS.
                    **{key: value for key, value in os.environ.items() if key not in ("TARGET", "CHECKS")},
                    "PATH": str(root) + os.pathsep + os.environ["PATH"],
                    **({"TARGET": target} if target else {}),
                    "ATTEMPTS_FILE": str(attempts),
                    "FAIL_ATTEMPTS": str(failures),
                    "FAIL_MESSAGE": message,
                    "ARGS_FILE": str(root / "args"),
                    "CHECKS": checks,
                    "MODE": mode,
                },
            )
            args = root / "args"
            self.args = args.read_text().splitlines() if args.exists() else []
            return result, int(attempts.read_text())

    def test_checks_build_with_the_target(self):
        result, _ = self.run_build("", failures=0, checks="checks.x86_64-linux.a checks.x86_64-linux.b")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertEqual(self.args[-3:], [".#test-target", ".#checks.x86_64-linux.a", ".#checks.x86_64-linux.b"])

    def test_evaluation_is_only_for_the_offline_system(self):
        target = 'nixosConfigurations."asterion".config.system.build.toplevel'
        result, count = self.run_build("", failures=0, target=target, checks="checks.a checks.b", mode="evaluate")
        self.assertEqual(result.returncode, 0)
        self.assertEqual(count, 3)
        self.assertEqual(self.args, ["eval", "--no-write-lock-file", "--raw", ".#checks.b.drvPath"])
        result, count = self.run_build("", failures=1, target=target, mode="evaluate")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(count, 1)
        result, count = self.run_build("", failures=0, mode="evaluate")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(count, 0)

    def test_no_checks_builds_only_the_target(self):
        result, attempts = self.run_build("", failures=0)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(attempts, 1)
        self.assertEqual(self.args[-1], ".#test-target")

    def test_an_aborted_script_fails_the_job(self):
        result, attempts = self.run_build("", failures=0, target=None)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(attempts, 0)

    def test_transient_download_errors_recover(self):
        for message in (
            "curl: (6) Could not resolve host: example.org",
            "error: unable to download 'https://cache.nixos.org/nar/example.nar.zst': HTTP error 416 ()",
        ):
            with self.subTest(message=message):
                result, attempts = self.run_build(message)
                self.assertEqual(result.returncode, 0, result.stdout)
                self.assertEqual(attempts, 2)

    def test_retries_stop_after_three_attempts(self):
        result, attempts = self.run_build(
            "error: unable to download 'https://cache.nixos.org/nar/example.nar.zst': HTTP error 416 ()",
            failures=4,
        )
        self.assertEqual(result.returncode, 77)
        self.assertEqual(attempts, 3)

    def test_other_failures_are_immediate(self):
        for message in (
            "error: builder failed with exit code 1",
            "error: hash mismatch in fixed-output derivation",
            "error: unable to download 'https://cache.nixos.org/nar/example.nar.zst': HTTP error 403 ()",
        ):
            with self.subTest(message=message):
                result, attempts = self.run_build(message)
                self.assertEqual(result.returncode, 77)
                self.assertEqual(attempts, 1)


@unittest.skipUnless(Path("/bin/bash").exists(), "no /bin/bash")
class CiBuildSystemBashTest(CiBuildTest):
    """macOS runners and developer machines may run the script with Bash 3.2."""
    shell = "/bin/bash"


if __name__ == "__main__":
    unittest.main()
