"""Build changed pins independently and publish only successful candidates."""

import json
from pathlib import Path
import subprocess
import sys
import tempfile


def verify(previous, path):
    candidates = json.loads(path.read_text())
    if candidates.keys() != previous.keys():
        raise ValueError("Unexpected application list change")
    accepted = previous.copy()
    failures = []
    with tempfile.TemporaryDirectory() as directory:
        (Path(directory) / "sources.json").write_text(json.dumps(candidates))
        for name, pin in candidates.items():
            if pin == previous[name]:
                continue
            check = "flclash-loader" if name == "flclash" else name
            print(f"Building {name} {pin['version']}", flush=True)
            try:
                subprocess.run([
                    "timeout", "--kill-after=30s", "10m",
                    "nix", "build", "--no-link", "-L", "--no-accept-flake-config",
                    "--override-input", "app-sources", f"path:{directory}",
                    f".#checks.x86_64-linux.{check}",
                ], check=True)
            except subprocess.CalledProcessError as error:
                print(f"::warning::{name} build failed ({error.returncode}). Keeping previous pin.")
                failures.append(name)
            else:
                accepted[name] = pin
    if failures and accepted == previous:
        sys.exit("No changed application passed validation")
    path.write_text(json.dumps(accepted, indent=2) + "\n")


if __name__ == "__main__":
    verify(json.loads(Path(sys.argv[1]).read_text()), Path(sys.argv[2]))
