"""Verify Tack patched-tree preparation avoids private pins while supporting declared nested pins."""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest


REPO = Path(__file__).resolve().parents[1]
TACK_PATCHED = REPO / "packages/tack-patched.nix"


def eval_json(expr):
    result = subprocess.run(
        ["nix-instantiate", "--eval", "--strict", "--json", "--expr", expr],
        capture_output=True, text=True, check=False,
    )
    return result


class TackPreparedTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    def write_resolver(self, directory, own_name, *, throw_nested=True, nested_drvs=None):
        directory.mkdir(parents=True, exist_ok=True)
        if throw_nested:
            nested_body = 'private = throw "unauthenticated private pin fetched";'
        else:
            nested_body = "\n".join(
                f'{k} = {{ type = "derivation"; name = "{v}"; }};'
                for k, v in (nested_drvs or {}).items()
            )
        (directory / "default.nix").write_text(f'''
let
  call = {{ system ? "x86_64-linux", ... }}: {{
    _patched = {{
      {own_name} = {{ type = "derivation"; name = "{own_name}-${{system}}"; }};
      _nested = {{
        recurseForDerivations = true;
        {nested_body}
      }};
    }};
    __functor = _: args: call args;
  }};
in
  call {{}}
''')

    def test_skips_nested_private_scan_and_returns_own_patched(self):
        tack = self.root / "with space" / ".tack"
        self.write_resolver(tack, "public-patch", throw_nested=True)
        # Raw `_patched._nested` would throw.
        raw = eval_json(f'(import {json.dumps(str(tack))})._patched._nested.private')
        self.assertNotEqual(raw.returncode, 0)
        self.assertIn("unauthenticated private pin fetched", raw.stderr)
        # tack-patched.nix materializes only ownPatched without touching _nested.
        prepared = eval_json(
            f'let p = import {TACK_PATCHED} {{ tackDir = {json.dumps(str(tack))}; system = "aarch64-linux"; }}; '
            f'in builtins.mapAttrs (_: v: v.name) p'
        )
        self.assertEqual(prepared.returncode, 0, prepared.stderr)
        self.assertEqual(json.loads(prepared.stdout), {"public-patch": "public-patch-aarch64-linux"})

    def test_declared_nested_pins_are_materialized_without_touching_private_pins(self):
        tack = self.root / ".tack"
        self.write_resolver(tack, "root-patch", throw_nested=True)
        dep = self.root / "nested-dep"
        self.write_resolver(dep / ".tack", "dep-patch", throw_nested=True)
        (tack / "pins.lock.json").write_text(json.dumps({
            "nested-dep": {"type": "path", "path": str(dep)},
            "private-font": {"type": "github", "owner": "private", "repo": "secret", "rev": "0" * 40},
        }))
        prepared = eval_json(
            f'let p = import {TACK_PATCHED} {{ tackDir = {json.dumps(str(tack))}; system = "x86_64-linux"; nestedPins = ["nested-dep"]; }}; '
            f'in {{ root = p."root-patch".name; nested = p._nested."nested-dep"."dep-patch".name; recurse = p._nested.recurseForDerivations; depRecurse = p._nested."nested-dep".recurseForDerivations; }}'
        )
        self.assertEqual(prepared.returncode, 0, prepared.stderr)
        self.assertEqual(json.loads(prepared.stdout), {
            "root": "root-patch-x86_64-linux",
            "nested": "dep-patch-x86_64-linux",
            "recurse": True,
            "depRecurse": True,
        })

    def test_single_derivation_patched_fallback(self):
        tack = self.root / "simple-tack"
        tack.mkdir()
        (tack / "default.nix").write_text('{ _patched = { type = "derivation"; name = "single"; }; }\n')
        prepared = eval_json(
            f'let p = import {TACK_PATCHED} {{ tackDir = {json.dumps(str(tack))}; system = "x86_64-linux"; }}; '
            f'in p.patched.name'
        )
        self.assertEqual(prepared.returncode, 0, prepared.stderr)
        self.assertEqual(json.loads(prepared.stdout), "single")


if __name__ == "__main__":
    unittest.main()
