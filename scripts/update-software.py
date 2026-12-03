#!/usr/bin/env python3
"""Update system software and preserve the DMS tray patch on demand."""

import argparse
import fcntl
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile


DMS_REPO = "duxlabs-dev/dux-shell"
DMS_TAG = re.compile(r"v(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)")
DMS_URL = re.compile(r'(?<=url = "github:duxlabs-dev/dux-shell/)v\d+\.\d+\.\d+(?=";)')
CLI_HASH = re.compile(r'(?<=hash = ")sha256-[A-Za-z0-9+/]{43}=(?=";)')
PATCH = Path("home/aurora/dms-tray-focus.patch")
DESKTOP = Path("home/aurora/desktop.nix")
ROOT = Path(__file__).resolve().parents[1]
UPDATE_FILES = ("flake.nix", "flake.lock", str(DESKTOP), str(PATCH))


def run(cwd, *args, capture=False, **kwargs):
    return subprocess.run(
        args, cwd=cwd, check=True, text=True, capture_output=capture, **kwargs
    ).stdout


def rewrite(path, pattern, replacement):
    updated, count = pattern.subn(replacement, path.read_text())
    if count != 1:
        raise ValueError(f"Expected one match in {path}, found {count}")
    path.write_text(updated)


def latest_dms_tag(work):
    tags = run(work, "git", "ls-remote", "--tags",
               f"https://github.com/{DMS_REPO}.git", "refs/tags/v*", capture=True)
    refs = dict(line.split()[::-1] for line in tags.splitlines())
    releases = []
    for ref, revision in refs.items():
        tag = ref.removeprefix("refs/tags/")
        match = DMS_TAG.fullmatch(tag)
        if match:
            version = tuple(map(int, match.groups()))
            releases.append((version, tag, refs.get(ref + "^{}", revision)))
    if not releases:
        raise ValueError("No stable DMS tags found")
    return max(releases)


def dms_lock(work):
    lock = json.loads((work / "flake.lock").read_text())
    node = lock["nodes"][lock["root"]]["inputs"]["dms"]
    return lock["nodes"][node]


def dms_source(work, lock):
    revision = lock["locked"]["rev"]
    data = run(work, "nix", "flake", "prefetch", "--json",
               f"github:{DMS_REPO}/{revision}", capture=True)
    return Path(json.loads(data)["storePath"]) / "quickshell"


def adapt_patch(old_tree, new_tree, original_patch, work):
    tree = work / "quickshell"
    run(work, "git", "init", "-q")

    def commit(message):
        run(work, "git", "add", "-f", "-A", "--", "quickshell")
        run(work, "git", "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null",
            "-c", "user.name=DMS Patch Update",
            "-c", "user.email=dms-patch@localhost", "commit", "-qm", message)
        return run(work, "git", "rev-parse", "HEAD", capture=True).strip()

    def copy_source(source):
        shutil.copytree(source, tree, symlinks=True)
        for path in [tree, *tree.rglob("*")]:
            if not path.is_symlink():
                path.chmod(path.stat().st_mode | 0o200)

    copy_source(old_tree)
    base = commit("Previous upstream DMS")
    run(tree, "patch", "--batch", "--forward", "--fuzz=0", "-p1",
        "-i", str(original_patch))
    patched = commit("Previous DMS with tray patch")
    run(work, "git", "switch", "-q", "--detach", base)
    shutil.rmtree(tree)
    copy_source(new_tree)
    upstream = commit("New upstream DMS")
    merge = subprocess.run(
        ["git", "merge-tree", "--write-tree", upstream, patched],
        cwd=work, text=True, capture_output=True,
    )
    if merge.returncode:
        print(merge.stdout + merge.stderr, file=sys.stderr)
        raise ValueError("DMS tray patch needs a manual merge")
    merged = merge.stdout.splitlines()[0]
    updated = run(work, "git", "diff", "--no-ext-diff", "--no-color",
                  "--relative=quickshell", "--binary", upstream, merged,
                  "--", "quickshell", capture=True)
    if not updated:
        raise ValueError("New DMS already contains the patch changes. Verify the tray behavior before removing the patch.")
    run(new_tree, "patch", "--dry-run", "--batch", "--forward", "--fuzz=0",
        "-p1", input=updated)
    return updated


def update_inputs(work, scratch, include_dms):
    old_dms = dms_lock(work)
    inputs = ["nixpkgs", "home-manager"]
    new_tag = None
    if include_dms:
        version, tag, revision = latest_dms_tag(work)
        current = DMS_TAG.fullmatch(old_dms["original"]["ref"])
        if not current:
            raise ValueError("Current DMS ref is not a stable version tag")
        if version > tuple(map(int, current.groups())):
            new_tag = tag
            rewrite(work / "flake.nix", DMS_URL, tag)
            inputs.append("dms")

    run(work, "nix", "flake", "update", *inputs)
    if not new_tag:
        return

    new_dms = dms_lock(work)
    if new_dms["locked"]["rev"] != revision:
        raise ValueError(f"DMS tag {new_tag} changed while resolving the update")
    old_source = dms_source(work, old_dms)
    new_source = dms_source(work, new_dms)
    version_text = new_tag.removeprefix("v")
    if (new_source / "VERSION").read_text().strip().removeprefix("v") != version_text:
        raise ValueError(f"DMS source VERSION differs from {new_tag}")
    cli_url = f"https://github.com/{DMS_REPO}/releases/download/{new_tag}/dms-cli-{version_text}.tar.gz"
    archive = run(work, "nix", "store", "prefetch-file", "--json",
                  "--hash-type", "sha256", cli_url, capture=True)
    rewrite(work / DESKTOP, CLI_HASH, json.loads(archive)["hash"])
    merge_dir = scratch / "dms-merge"
    merge_dir.mkdir()
    updated_patch = adapt_patch(old_source, new_source, work / PATCH, merge_dir)
    (work / PATCH).write_text(updated_patch)


def check_update_files():
    status = run(ROOT, "git", "status", "--porcelain", "--", *UPDATE_FILES, capture=True)
    if status:
        raise ValueError(f"Commit or set aside pending changes to the update files:\n{status}")


def update(host, include_dms, action):
    base = run(ROOT, "git", "rev-parse", "HEAD", capture=True).strip()
    check_update_files()
    local = Path("hosts") / host / "local"
    if not (ROOT / local).is_dir():
        raise ValueError(f"Restore {local} before building an update")
    with tempfile.TemporaryDirectory(prefix="aurora-update-") as temp:
        scratch = Path(temp)
        work = scratch / "repo"
        run(ROOT, "git", "worktree", "add", "--quiet", "--detach", str(work), base)
        try:
            shutil.copytree(ROOT / local, work / local, symlinks=True, dirs_exist_ok=True)
            update_inputs(work, scratch, include_dms)
            changes = run(work, "git", "diff", "--no-ext-diff", "--no-color",
                          "--binary", "HEAD", "--", *UPDATE_FILES, capture=True)
            output = run(work, "nix", "build", "--no-link", "--print-out-paths",
                         "--no-write-lock-file",
                         f"path:{work}#nixosConfigurations.{host}.config.system.build.toplevel",
                         stdout=subprocess.PIPE).strip()
            current = run(ROOT, "git", "rev-parse", "HEAD", capture=True).strip()
            if current != base:
                raise ValueError("Repository HEAD changed during the build. Rerun the update.")
            check_update_files()
            if changes:
                run(ROOT, "git", "apply", "--whitespace=nowarn", "-", input=changes)
                print("Saved validated updates to the working tree", flush=True)
            print(f"Built {output}", flush=True)
        finally:
            run(ROOT, "git", "worktree", "remove", "--force", str(work))
    if action == "switch":
        run(ROOT, "sudo", "nixos-rebuild", "switch", "--flake",
            f"path:{ROOT}#{host}", "--no-write-lock-file")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("build", "switch"))
    parser.add_argument("--host", choices=("aurora", "laptop"), default="aurora")
    parser.add_argument("--skip-dms", action="store_true", help="update nixpkgs and Home Manager only")
    args = parser.parse_args()
    state = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / "aurora-updates"
    state.mkdir(parents=True, exist_ok=True)
    with (state / "update.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        update(args.host, not args.skip_dms, args.action)


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        if error.stderr:
            print(error.stderr.strip(), file=sys.stderr)
        sys.exit(f"Software update failed: {error}")
    except (OSError, ValueError) as error:
        sys.exit(f"Software update failed: {error}")
