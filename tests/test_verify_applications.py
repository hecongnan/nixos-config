import json
from pathlib import Path
import runpy
import subprocess
import tempfile
import unittest
from unittest.mock import patch

verify = runpy.run_path(str(Path(__file__).resolve().parents[1] / "scripts/verify-applications.py"))["verify"]


class VerifyTests(unittest.TestCase):
    def test_failed_build_only_reverts_that_pin(self):
        old = {name: {"version": "1"} for name in ("antigravity-hub", "flclash", "edge")}
        candidate = {**old, "antigravity-hub": {"version": "2"}, "flclash": {"version": "2"}}
        with tempfile.TemporaryDirectory() as tmp, patch("subprocess.run") as build:
            path = Path(tmp) / "sources.json"
            path.write_text(json.dumps(candidate))
            build.side_effect = [subprocess.CalledProcessError(1, "nix"), None]
            verify(old, path)
            self.assertEqual(json.loads(path.read_text()), {**old, "flclash": {"version": "2"}})
            self.assertEqual([c.args[0][-1] for c in build.call_args_list], [
                ".#checks.x86_64-linux.antigravity-hub", ".#checks.x86_64-linux.flclash-loader"
            ])

    def test_no_success_blocks_publication(self):
        with tempfile.TemporaryDirectory() as tmp, patch("subprocess.run") as build:
            path = Path(tmp) / "sources.json"
            path.write_text('{"edge":{"version":"2"}}')
            build.side_effect = subprocess.CalledProcessError(124, "timeout")
            with self.assertRaises(SystemExit):
                verify({"edge": {"version": "1"}}, path)


if __name__ == "__main__":
    unittest.main()
