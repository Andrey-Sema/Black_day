#!/usr/bin/env python3
"""Pack exactly the three Windows runtime files; publish only a newer checked build."""
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import zipfile

FILES = ("BlackDay.exe", "libblackday.windows.template_release.x86_64.dll", "BlackDayUpdater.exe")
BRANCH = "release/windows"
CHANNEL = "windows-x64.json"
VERSION = re.compile(r"(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})")
MAX_ARCHIVE = 900 * 1024 * 1024


def info(folder):
    manifest = json.loads((folder / CHANNEL).read_text(encoding="utf-8"))
    version = manifest["version"]
    if not VERSION.fullmatch(version):
        raise ValueError("invalid release version")
    return manifest, folder / f"BlackDay-{version}-Windows-x64.zip"


def pack(source, out):
    project = Path("project.godot").read_text(encoding="utf-8")
    version = re.search(r'^config/version="([^"]+)"$', project, re.MULTILINE).group(1)
    if not VERSION.fullmatch(version):
        raise ValueError("invalid project release version")
    out.mkdir(parents=True, exist_ok=True)
    archive = out / f"BlackDay-{version}-Windows-x64.zip"
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=4) as bundle:
        for name in FILES:
            path = source / name
            if path.stat().st_size < 4096:
                raise ValueError(f"incomplete Windows runtime: {name}")
            bundle.write(path, name)
    size = archive.stat().st_size
    with archive.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    if size > MAX_ARCHIVE:
        raise ValueError("archive exceeds updater package limit")
    manifest = dict(schema=1, version=version, sha256=digest, size=size)
    (out / CHANNEL).write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")


def gh(*args, allow_missing=False):
    p = subprocess.run(["gh", *args], capture_output=True, text=True, check=False)
    if p.returncode:
        if allow_missing and ("HTTP 404" in p.stderr or "Not Found (HTTP 404)" in p.stderr):
            return None
        raise RuntimeError(p.stderr.strip() or "GitHub command failed")
    return p.stdout


def publish(folder):
    repo = os.environ["GITHUB_REPOSITORY"]
    sha = os.environ["GITHUB_SHA"]
    if repo.lower() != "andrey-sema/black_day" or os.environ["GITHUB_REF"] != "refs/heads/main":
        raise RuntimeError("only the official main can advance the Windows channel")
    main = json.loads(gh("api", f"repos/{repo}/git/ref/heads/main"))["object"]["sha"]
    if main != sha:
        raise RuntimeError("main changed during the release; build again before publishing")
    m, archive = info(folder)
    with archive.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    if archive.stat().st_size != m["size"] or digest != m["sha256"]:
        raise ValueError("release ZIP does not match its manifest")
    api = f"repos/{repo}/contents/{CHANNEL}"
    branch = gh("api", f"repos/{repo}/git/ref/heads/{BRANCH}", allow_missing=True)
    current = gh("api", f"{api}?ref={BRANCH}", allow_missing=True) if branch else None
    previous = None
    if current:
        previous = json.loads(current)
        old = json.loads(base64.b64decode(previous["content"]))
        if old == m:
            return
        if tuple(map(int, old["version"].split("."))) >= tuple(map(int, m["version"].split("."))):
            raise RuntimeError("Windows versions must increase; package the next release number")
    tag = f'windows-v{m["version"]}'
    # Reuse a partially completed upload only if GitHub reports the exact file digest and
    # the versioned tag actually points at this source commit. Never clobber an asset.
    existing = gh("api", f"repos/{repo}/releases/tags/{tag}", allow_missing=True)
    if not existing:
        gh("release", "create", tag, str(archive), "--repo", repo, "--target", sha,
           "--latest=false", "--title", f'Black Day {m["version"]} · Windows', "--notes", "Verified Windows x64 build.")
    release = json.loads(gh("api", f"repos/{repo}/releases/tags/{tag}"))
    ref = json.loads(gh("api", f"repos/{repo}/git/ref/tags/{tag}"))["object"]
    asset = next((a for a in release["assets"] if a["name"] == archive.name), None)
    if ref["type"] != "commit" or ref["sha"] != sha or release["draft"] or not asset:
        raise RuntimeError("unexpected versioned release or source tag")
    if asset["state"] != "uploaded" or asset["size"] != m["size"] or asset["digest"] != "sha256:" + digest:
        raise RuntimeError("uploaded asset digest was not verified")
    if not branch:
        gh("api", "--method", "POST", f"repos/{repo}/git/refs", "-f", f"ref=refs/heads/{BRANCH}", "-f", f"sha={sha}")
    payload = base64.b64encode((folder / CHANNEL).read_bytes()).decode("ascii")
    command = ["api", "--method", "PUT", api, "-f", f"branch={BRANCH}",
               "-f", f'message=Publish checked Windows {m["version"]}', "-f", "content=" + payload]
    if previous:
        command += ["-f", "sha=" + previous["sha"]]
    gh(*command)


if __name__ == "__main__":
    if sys.argv[1] == "pack":
        pack(Path(sys.argv[2]), Path(sys.argv[3]))
    elif sys.argv[1] == "publish":
        publish(Path(sys.argv[2]))
    else:
        raise SystemExit("use pack or publish")
