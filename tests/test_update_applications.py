import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, patch

script = Path(__file__).resolve().parents[1] / "scripts/update-applications.py"
spec = importlib.util.spec_from_file_location("updater", script)
updater = importlib.util.module_from_spec(spec)
spec.loader.exec_module(updater)


class SourceTests(unittest.TestCase):
    def test_glibc_only_release(self):
        entry = {"url": updater.GOOGLE_RELEASES + "/antigravity-cli/1.6.3-build/linux-x64",
                 "sha512": "a" * 128}
        manifest = {"version": "1.6.3", "platforms": {"linux-x64": entry}}
        with patch.object(updater, "download", side_effect=[b"1.6.3", json.dumps(manifest)]):
            candidate = updater.antigravity_cli_release()
        self.assertEqual(list(candidate["platforms"]["x86_64-linux"]), ["glibc"])

    def test_failed_lookup_and_hash_keep_only_their_old_pins(self):
        names = ["edge", "antigravity-cli", "antigravity-hub", "qq", "codex-cli", "flclash"]
        old = {"version": "1.0", "src": {"hash": "old"}}
        new = {"version": "2.0", "src": {"hash": "new"}}
        mocks = {name.replace("-", "_") + "_release": Mock(return_value=new) for name in names}
        mocks["codex_release"] = mocks.pop("codex_cli_release")
        mocks["edge_release"].side_effect = OSError("offline")
        mocks["qq_release"].return_value = old
        mocks["fill_source_hash"] = Mock(side_effect=ValueError("invalid archive"))
        with tempfile.TemporaryDirectory() as tmp, patch.multiple(updater, **mocks), \
                patch.object(updater.time, "sleep"):
            path = Path(tmp) / "sources.json"
            updater.write_json(path, dict.fromkeys(names, old))
            updater.refresh_sources(path, False)
            result = updater.load_json(path)
        self.assertEqual(mocks["edge_release"].call_count, 3)
        for name in names:
            self.assertEqual(result[name], old if name in ("edge", "qq", "antigravity-hub") else new)


if __name__ == "__main__":
    unittest.main()
