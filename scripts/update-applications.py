#!/usr/bin/env python3
"""Refresh a release manifest, or update Flake inputs and Quick Capture."""

import argparse
import base64
from concurrent.futures import ThreadPoolExecutor
from contextlib import nullcontext
import fcntl
import gzip
import hashlib
import io
import json
from pathlib import Path, PurePosixPath
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time
from urllib.parse import urlparse
from urllib.request import Request, urlopen


ROOT = Path(__file__).resolve().parents[1]
PLUGIN_LOCK = Path("assets/desktop-state/dms-plugins.lock.json")
PLUGIN = Path("vendor/quickCapture")
VENDOR_README = Path("vendor/README.md")
UPDATE_PATHS = (Path("flake.lock"), PLUGIN_LOCK, VENDOR_README, PLUGIN)

EDGE_REPO = "https://packages.microsoft.com/repos/edge"
GOOGLE_RELEASES = "https://storage.googleapis.com/antigravity-public"
HUB_MANIFEST = (
    "https://antigravity-hub-auto-updater-974169037036.us-central1.run.app"
    "/manifest/latest-x64-linux.yml"
)
QQ_CONFIG = "https://cdn-go.cn/qq-web/im.qq.com_new/latest/rainbow/linuxConfig.js"
QQ_SIGN = (
    "https://im.qq.com/http2rpc/gotrpc/noauth/"
    "trpc.qqntv2.urlsign.UrlSign/GetSign"
)
CODEX_ARCHIVE = "codex-package-x86_64-unknown-linux-musl.tar.zst"
QUICK_CAPTURE_REPO = "hthienloc/dms-plugins"


def download(url, data=None, headers=None):
    request = Request(url, data=data, headers={
        "User-Agent": "Mozilla/5.0 (compatible; aurora-nixos updater)",
        **(headers or {}),
    })
    with urlopen(request, timeout=45) as response:
        return response.read()


def github(path):
    return json.loads(download(
        f"https://api.github.com/{path}",
        headers={"Accept": "application/vnd.github+json"},
    ))


def load_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def write_json(path, value):
    path.write_text(json.dumps(value, indent=2) + "\n", encoding="utf-8")


def version_key(version):
    match = re.fullmatch(r"(\d+(?:\.\d+)+)(?:-(\d{4}-\d{2}-\d{2}))?", version)
    if match is None:
        raise ValueError(f"Unexpected stable version: {version!r}")
    return tuple(map(int, match[1].split("."))), match[2] or ""


def integrity(algorithm, digest):
    sizes = {"sha256": 64, "sha512": 128}
    if not re.fullmatch(rf"[0-9a-fA-F]{{{sizes[algorithm]}}}", digest):
        raise ValueError(f"Invalid {algorithm} digest")
    encoded = base64.b64encode(bytes.fromhex(digest)).decode("ascii")
    return f"{algorithm}-{encoded}"


def edge_release():
    index = gzip.decompress(download(f"{EDGE_REPO}/dists/stable/main/binary-amd64/Packages.gz"))
    candidates = []
    for paragraph in index.decode("utf-8").split("\n\n"):
        fields = dict(line.split(": ", 1) for line in paragraph.splitlines() if ": " in line)
        if fields.get("Package") != "microsoft-edge-stable":
            continue
        match = re.fullmatch(r"(\d+(?:\.\d+){3})-(\d+)", fields["Version"])
        if match and fields["Architecture"] == "amd64":
            candidates.append((version_key(match[1]), int(match[2]), match[1], fields))
    _, _, version, fields = max(candidates, key=lambda entry: entry[:2])
    filename = fields["Filename"]
    if not re.fullmatch(r"pool/main/m/microsoft-edge-stable/[A-Za-z0-9_.-]+\.deb", filename):
        raise ValueError("Unexpected Edge package path")
    return {"version": version, "src": {
        "url": f"{EDGE_REPO}/{filename}", "hash": integrity("sha256", fields["SHA256"]),
    }}


def antigravity_cli_release():
    base = f"{GOOGLE_RELEASES}/antigravity-cli"
    version = download(f"{base}/latest").decode().strip()
    version_key(version)
    manifest = json.loads(download(f"{base}/{version}/manifest.json"))
    if manifest["version"] != version:
        raise ValueError("Antigravity CLI manifest version differs from its stable release")
    sources = {}
    for libc, platform in (("glibc", "linux-x64"), ("musl", "linux-x64-musl")):
        # Both NixOS hosts use glibc. Some releases omit the optional musl build.
        if libc == "musl" and platform not in manifest["platforms"]:
            continue
        entry = manifest["platforms"][platform]
        if not entry["url"].startswith(f"{base}/{version}-"):
            raise ValueError("Unexpected Antigravity CLI source")
        sources[libc] = {"url": entry["url"], "hash": integrity("sha512", entry["sha512"])}
    return {"version": version, "platforms": {"x86_64-linux": sources}}


def antigravity_hub_release():
    manifest = download(HUB_MANIFEST).decode()
    version = re.search(r"(?m)^version:\s*([0-9.]+)\s*$", manifest)
    archive = re.search(
        rf"{re.escape(GOOGLE_RELEASES)}/antigravity-hub/"
        r"([0-9.]+)-(\d+)/linux-x64/Antigravity\.(?:AppImage|deb)",
        manifest,
    )
    if not version or not archive or version[1] != archive[1]:
        raise ValueError("Unexpected Antigravity Hub release manifest")
    release, build_id = archive.groups()
    url = f"{GOOGLE_RELEASES}/antigravity-hub/{release}-{build_id}/linux-x64/Antigravity.tar.gz"
    return {"version": release, "buildId": build_id, "src": {"url": url}}


def qq_release():
    # CDN edges can serve stale metadata for the unversioned URL.
    data = download(f"{QQ_CONFIG}?t={int(time.time() * 1000)}").decode()
    prefix = re.search(r"\bvar params\s*=\s*", data)
    if not prefix:
        raise ValueError("QQ download configuration is missing its version data")
    release, _ = json.JSONDecoder().raw_decode(data[prefix.end():])
    url = release["x64DownloadUrl"]["deb"]
    if urlparse(url).netloc != "qqdl.gtimg.cn" or not url.startswith("https://") or not url.endswith(".deb"):
        raise ValueError("Unexpected QQ download source")
    return {"version": f"{release['version']}-{release['updateDate']}", "src": {"url": url}}


def flclash_release():
    release = github("repos/concord-net/FlClash/releases/latest")
    tag = release["tag_name"]
    if release["draft"] or release["prerelease"] or not re.fullmatch(r"v[0-9]+(?:\.[0-9]+){2}", tag):
        raise ValueError("Unexpected FlClash stable release")
    version = tag[1:]
    name = f"FlClash-{version}-linux-amd64.deb"
    url = f"https://github.com/concord-net/FlClash/releases/download/{tag}/{name}"
    asset = next((item for item in release["assets"] if item["name"] == name), None)
    if not asset or asset["browser_download_url"] != url:
        raise ValueError("Missing official FlClash Linux amd64 Debian package")
    digest = asset.get("digest") or ""
    if not digest.startswith("sha256:"):
        raise ValueError("FlClash Linux package lacks a SHA-256 digest")
    return {"version": version, "src": {
        "url": url, "hash": integrity("sha256", digest.removeprefix("sha256:")),
    }}


def codex_release():
    release = github("repos/openai/codex/releases/latest")
    if release["prerelease"] or not release["tag_name"].startswith("rust-v"):
        raise ValueError("Unexpected Codex CLI stable release")
    tag = release["tag_name"]
    version = tag.removeprefix("rust-v")
    version_key(version)
    asset = next((entry for entry in release["assets"] if entry["name"] == CODEX_ARCHIVE), None)
    if not asset or not (asset.get("digest") or "").startswith("sha256:"):
        raise ValueError("Codex CLI release lacks a SHA-256 for its full Linux package")
    return {"version": version, "src": {
        "url": f"https://github.com/openai/codex/releases/download/{tag}/{CODEX_ARCHIVE}",
        "hash": integrity("sha256", asset["digest"].removeprefix("sha256:")),
    }}


def quick_capture_release():
    commits = github(f"repos/{QUICK_CAPTURE_REPO}/commits?path=quickCapture&per_page=1")
    if not commits or not re.fullmatch(r"[0-9a-f]{40}", commits[0]["sha"]):
        raise ValueError("Quick Capture commit was not resolved")
    commit = commits[0]["sha"]
    url = f"https://raw.githubusercontent.com/{QUICK_CAPTURE_REPO}/{commit}/quickCapture/plugin.json"
    manifest = json.loads(download(url))
    if manifest["id"] != "quickCapture":
        raise ValueError("Unexpected plugin in Quick Capture upstream")
    return commit, manifest


def prefetch(name, url):
    digest = hashlib.sha256()
    with urlopen(Request(url, headers={"User-Agent": "Mozilla/5.0"}), timeout=120) as response:
        if urlparse(response.url).scheme != "https":
            raise ValueError(f"Insecure redirect for {name}")
        if not response.readable():
            raise ValueError(f"Cannot read {name}")
        magic = b"!<arch>\n" if name.endswith(".deb") else b"\x1f\x8b"
        header = response.read(len(magic))
        if header != magic:
            raise ValueError(f"Unexpected download format for {name}")
        digest.update(header)
        for chunk in iter(lambda: response.read(1024 * 1024), b""):
            digest.update(chunk)
    return integrity("sha256", digest.hexdigest())


def fill_source_hash(name, candidate):
    source = candidate["src"]
    url = source["url"]
    print(f"{name}: fetching the release to calculate its hash", flush=True)
    if name == "qq":
        signed = json.loads(download(
            QQ_SIGN,
            data=json.dumps({"url": url}).encode(),
            headers={
                "Content-Type": "application/json",
                "x-oidb": '{"uint32_command":"0x9b8e","uint32_service_type":1}',
            },
        ))["data"]["url"]
        if not signed.startswith("https://") or urlparse(signed).netloc != urlparse(url).netloc:
            raise ValueError("Unexpected signed QQ download URL")
        source["hash"] = prefetch(PurePosixPath(urlparse(url).path).name, signed)
    else:
        source["hash"] = prefetch(PurePosixPath(urlparse(url).path).name, url)


def check_dms_requirement(work, plugin):
    lock = load_json(work / "flake.lock")
    dms = lock["nodes"][lock["nodes"][lock["root"]]["inputs"]["dms"]]
    required = re.fullmatch(r">=\s*(\d+(?:\.\d+)+)", plugin["requires_dms"])
    current = dms["original"]["ref"].removeprefix("v")
    if not required or version_key(current) < version_key(required[1]):
        raise ValueError(
            f"Quick Capture {plugin['version']} requires DMS {plugin['requires_dms']}, locked DMS is {current}"
        )


def update_plugin(work, old_version, commit, expected):
    status = git(
        ROOT, "status", "--porcelain", "--untracked-files=all", "--ignored=matching",
        "--", str(PLUGIN), capture_output=True, text=True,
    )
    if status.stdout:
        raise ValueError("Quick Capture has local files or edits that would be replaced by its new snapshot")
    archive = download(f"https://codeload.github.com/{QUICK_CAPTURE_REPO}/tar.gz/{commit}")
    destination = work / PLUGIN
    shutil.rmtree(destination)
    prefix = (f"dms-plugins-{commit}", PLUGIN.name)
    with tarfile.open(fileobj=io.BytesIO(archive), mode="r:gz") as upstream:
        for member in upstream:
            parts = PurePosixPath(member.name).parts
            if parts[:2] != prefix:
                continue
            relative = parts[2:]
            if ".." in relative or not (member.isdir() or member.isfile()):
                raise ValueError(f"Unexpected entry in plugin archive: {member.name}")
            path = destination.joinpath(*relative)
            if member.isdir():
                path.mkdir(parents=True, exist_ok=True)
            else:
                path.parent.mkdir(parents=True, exist_ok=True)
                with upstream.extractfile(member) as source, path.open("xb") as installed:
                    shutil.copyfileobj(source, installed)
                path.chmod(member.mode & 0o777)
    if load_json(destination / "plugin.json") != expected:
        raise ValueError("Quick Capture archive does not match the pinned manifest")

    lock_path = work / PLUGIN_LOCK
    lock = load_json(lock_path)
    plugin = lock["plugins"]["quickCapture"]
    old_commit = plugin["commit"]
    plugin["commit"] = commit
    write_json(lock_path, lock)
    readme = work / VENDOR_README
    contents = readme.read_text(encoding="utf-8")
    old_description = f"commit {old_commit} (plugin version {old_version})"
    if old_description not in contents:
        raise ValueError("Quick Capture provenance in vendor/README.md does not match its lock")
    contents = contents.replace(old_commit, commit).replace(
        f"plugin version {old_version}", f"plugin version {expected['version']}",
    )
    readme.write_text(contents, encoding="utf-8")


def git(cwd, *args, **kwargs):
    return subprocess.run(("git", *args), cwd=cwd, check=True, **kwargs)


def prepare_snapshot(work):
    tracked = (Path("flake.nix"), *UPDATE_PATHS)
    for relative in tracked:
        source = ROOT / relative
        destination = work / relative
        destination.parent.mkdir(parents=True, exist_ok=True)
        if source.is_dir():
            shutil.copytree(source, destination, symlinks=True)
        else:
            shutil.copy2(source, destination)
    git(work, "init", "--quiet")
    git(work, "add", "--force", "--", *(str(path) for path in tracked))


def apply_snapshot(work):
    for path in ("flake.nix", "flake.lock"):
        original = git(work, "show", f":{path}", stdout=subprocess.PIPE).stdout
        if (ROOT / path).read_bytes() != original:
            raise ValueError(f"{path} changed during the update; rerun with the current configuration")
    paths = tuple(str(path) for path in UPDATE_PATHS)
    additions = git(work, "ls-files", "--others", "-z", "--", *paths, stdout=subprocess.PIPE).stdout
    if additions:
        git(work, "add", "--intent-to-add", "--force", "--", *additions.decode().rstrip("\0").split("\0"))
    patch = git(work, "diff", "--binary", "--no-ext-diff", "--", *paths, stdout=subprocess.PIPE).stdout
    if patch:
        git(ROOT, "apply", "--check", "-", input=patch)
        git(ROOT, "apply", "--whitespace=nowarn", "-", input=patch)
        print("Saved updates to the working tree.")
    else:
        print("All selected inputs and application pins are current.")


def newer(name, current, available):
    installed = version_key(current)
    release = version_key(available)
    if release > installed:
        print(f"{name}: {current} -> {available}", flush=True)
        return True
    suffix = f", upstream reports {available}" if release < installed else ""
    print(f"{name}: keeping {current}{suffix}", flush=True)
    return False


def check_source(name, source, current, check):
    for attempt in range(1, 4):
        try:
            candidate = source()
            if not newer(name, current, candidate["version"]):
                return None
            if not check and name in ("antigravity-hub", "qq"):
                fill_source_hash(name, candidate)
            return candidate
        except Exception as error:
            # Keep upstream errors local to this application, including hash failures.
            print(f"{name}: attempt {attempt}: {type(error).__name__}: {error!r}", flush=True)
            if attempt < 3:
                time.sleep(15)
    return False


def refresh_sources(path, check):
    lock = load_json(path)
    sources = {
        "edge": edge_release,
        "antigravity-cli": antigravity_cli_release,
        "antigravity-hub": antigravity_hub_release,
        "qq": qq_release,
        "codex-cli": codex_release,
        "flclash": flclash_release,
    }
    failed = []
    with ThreadPoolExecutor() as executor:
        requests = {
            name: executor.submit(check_source, name, source, lock[name]["version"], check)
            for name, source in sources.items()
        }
        for name, request in requests.items():
            candidate = request.result()
            if candidate is False:
                failed.append(name)
                print(f"::warning::{name} failed after 3 attempts. Keeping previous pin.", flush=True)
            elif candidate is not None:
                lock[name] = candidate
    if len(failed) == len(sources):
        raise ValueError("All application checks failed")
    if not check:
        write_json(path, lock)


def update(work, inputs, check):
    flake = load_json(work / "flake.lock")
    unknown = set(inputs) - flake["nodes"][flake["root"]]["inputs"].keys()
    if unknown:
        raise ValueError(f"Unknown root Flake inputs: {', '.join(sorted(unknown))}")

    commit, plugin = quick_capture_release()
    old_version = load_json(work / PLUGIN / "plugin.json")["version"]
    plugin_is_new = newer("Quick Capture", old_version, plugin["version"])
    subprocess.run(
        ["nix", "flake", "update", "--no-accept-flake-config", "--flake", f"path:{work}", *inputs],
        cwd=work, check=True,
    )
    if plugin_is_new:
        check_dms_requirement(work, plugin)
    if check:
        print("Preview complete.")
        return
    if plugin_is_new:
        update_plugin(work, old_version, commit, plugin)
    apply_snapshot(work)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sources", type=Path, help="only refresh the specified app-sources manifest")
    parser.add_argument("--check", action="store_true", help="preview updates without writing to the checkout")
    parser.add_argument("--all-inputs", action="store_true", help="refresh all Flake inputs")
    parser.add_argument("inputs", nargs="*",
                        help="root Flake inputs to refresh (default: nixpkgs-apps app-sources)")
    args = parser.parse_args()
    if args.sources:
        if args.inputs or args.all_inputs:
            parser.error("--sources cannot be combined with Flake inputs")
        return refresh_sources(args.sources, args.check)
    if args.all_inputs and args.inputs:
        parser.error("--all-inputs cannot be combined with named inputs")
    inputs = [] if args.all_inputs else args.inputs or ["nixpkgs-apps", "app-sources"]
    git_dir = git(ROOT, "rev-parse", "--absolute-git-dir", capture_output=True, text=True).stdout.strip()
    guard = nullcontext() if args.check else (Path(git_dir) / "update-applications.lock").open("a")
    with guard as lock, tempfile.TemporaryDirectory(prefix="aurora-applications-") as temp:
        if lock is not None:
            fcntl.flock(lock, fcntl.LOCK_EX)
        work = Path(temp)
        prepare_snapshot(work)
        update(work, inputs, args.check)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError, tarfile.TarError) as error:
        sys.exit(f"Application update failed: {error}")
