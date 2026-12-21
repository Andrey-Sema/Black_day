"""One Windows job: package a pinned checkout and publish only an authenticated envelope."""
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shutil
import stat
import subprocess
import sys
from urllib.request import urlopen
import zipfile

COMMIT = "fd2213d267990a95b4432543808e7572af228975"
TREE = "9ca5b9056f375a2caba9bb5b9892cc81302b121d"
BINDINGS = "c83a65144f01ad65b4fbbca76f1a4108d2fca1f2"
BRANCH = "refs/heads/courier-windows-beta-fd2213"
VERSION, GODOT, ABI = "0.29.0", "4.7.2", 49
DLL = "libblackday.windows.template_release.x86_64.dll"
FILES = ("BlackDay.exe", DLL, "BlackDayUpdater.exe")
OLD = "836b506d961ebb01f4ee6164505d34a545be55fd"
OLD_BLOB = "ee76328082c60de7e3bd3b45dcbdb9a93557668c"
LIMIT = 512 * 1024 * 1024
GITHUB = "https://github.com/"
ASSETS = {
    "editor": ("win64.exe.zip", 86013866,
               "731980f9608d61333e5baf54a2ef17210acc7a538446c0cb9969f002aca1e953"),
    "templates": ("export_templates.tpz", 1281349702,
                  "f298490b8d44d934be425a5a65a51bf15f422428b229a06a6e11d9ffea248011"),
}
P = Path(os.environ["GITHUB_WORKSPACE"]) / "product"
C = P.parent / "courier"
W = Path(os.environ["RUNNER_TEMP"]) / "blackday-owner-beta"
E = os.environ.copy()
E.pop("GITHUB_STEP_SUMMARY", None)
E["PIP_DISABLE_PIP_VERSION_CHECK"] = "1"
STAGE = "provenance"


class GateFailure(RuntimeError):
    """Safe failure code drawn only from this script, never from a child or exception."""
    def __init__(self, code):
        self.code = code


def require(condition):
    if not condition:
        raise GateFailure(f"check-line-{sys._getframe(1).f_lineno}")


def hash_file(path):
    with path.open("rb") as s:
        return hashlib.file_digest(s, "sha256").hexdigest()


def stage(name):
    global STAGE
    STAGE = name
    print(f"Gate: {name}", flush=True)


def run(name, args, cwd=P, env=E, timeout=180, output=None):
    with (output or (W / f"{name}.log")).open("xb") as f:
        done = subprocess.run([str(a) for a in args], cwd=cwd, env=env, stdin=subprocess.DEVNULL,
                              stdout=f, stderr=subprocess.STDOUT, timeout=timeout, check=False)
    if done.returncode != 0:
        raise GateFailure(f"process-{name}-exit-{done.returncode}")
    return output or (W / f"{name}.log")


def git(name, *args, cwd=P):
    return run(name, ["git", *args], cwd=cwd).read_text(encoding="utf-8").strip()


def download(url, path, size, sha=None):
    with urlopen(url, timeout=90) as resp, path.open("xb") as out:
        copied = 0
        while block := resp.read(1024 * 1024):
            copied += len(block)
            require(copied <= size)
            out.write(block)
    require(copied == size and (sha is None or hash_file(path) == sha))


def extract(archive, member, dest):
    info = archive.getinfo(member)
    require(archive.namelist().count(member) == 1 and not info.is_dir() and
            not stat.S_ISLNK(info.external_attr >> 16) and 0 < info.file_size <= LIMIT)
    with archive.open(info) as src, dest.open("xb") as dst:
        shutil.copyfileobj(src, dst, 1024 * 1024)


def cms_seal(openssl, cert, source, cipher, label):
    run(label, [openssl, "cms", "-encrypt", "-binary", "-aes-256-gcm", "-outform", "DER",
                "-in", source, "-out", cipher, "-recip", cert, "-keyopt", "rsa_padding_mode:oaep",
                "-keyopt", "rsa_oaep_md:sha256", "-keyopt", "rsa_mgf1_md:sha256"], timeout=300)


def windoors():
    require(os.name == "nt" and platform.machine().lower() in ("amd64", "x86_64"))
    require(E.get("GITHUB_REPOSITORY", "").lower() == "andrey-sema/black_day")
    require(E.get("GITHUB_REF") == BRANCH and E.get("GITHUB_EVENT_NAME") == "push" and
            E.get("GITHUB_RUN_ATTEMPT") == "1" and E.get("GITHUB_RUN_ID", "").isdigit())
    require(shutil.disk_usage(W.parent).free >= 7 * 1024**3)
    W.mkdir()
    require(git("product-head", "rev-parse", "HEAD") == COMMIT)
    require(git("product-tree", "rev-parse", "HEAD^{tree}") == TREE)
    require(git("orchestrator-head", "rev-parse", "HEAD", cwd=C) == E["GITHUB_SHA"])
    require(git("bindings-head", "rev-parse", "HEAD", cwd=P / "native/godot-cpp") == BINDINGS)
    require(git("prebuild-status", "status", "--porcelain", "--ignore-submodules=untracked") == "")
    bash = Path(os.environ["ProgramFiles"]) / "Git/bin/bash.exe"
    openssl = Path(os.environ["ProgramFiles"]) / "OpenSSL/bin/openssl.exe"
    require(bash.is_file() and openssl.is_file() and shutil.which("dumpbin.exe"))

    stage("toolchain-download")
    tool = W / "godot"
    tool.mkdir()
    base = f"{GITHUB}godotengine/godot-builds/releases/download/{GODOT}-stable/"
    archives = {}
    for label, (suffix, size, digest) in ASSETS.items():
        stage(f"official-godot-{label}-bytes")
        name = f"Godot_v{GODOT}-stable_{suffix}"
        archives[label] = W / name
        download(base + name, archives[label], size, digest)
    stage("godot-editor-members")
    with zipfile.ZipFile(archives["editor"]) as z:
        for member in z.namelist():
            if re.fullmatch(r"(?:[^/]+/)?Godot_v4\.7\.2-stable_win64(?:_console)?\.exe", member):
                extract(z, member, tool / Path(member).name)
    gd = tool / f"Godot_v{GODOT}-stable_win64_console.exe"
    require(gd.is_file() and (tool / f"Godot_v{GODOT}-stable_win64.exe").is_file())
    stage("godot-template-members")
    templates = Path(E["APPDATA"]) / "Godot/export_templates" / f"{GODOT}.stable"
    templates.mkdir(parents=True, exist_ok=False)
    with zipfile.ZipFile(archives["templates"]) as z:
        for name in ("windows_release_x86_64.exe", "version.txt"):
            extract(z, "templates/" + name, templates / name)
    require((templates / "version.txt").read_text().strip() == f"{GODOT}.stable")
    for path in archives.values():
        path.unlink()
    stage("godot-program-version")
    require(run("godot-version", [gd, "--version"]).read_text().strip().startswith(GODOT + ".stable"))
    stage("go-program-version")
    require(run("go-version", ["go", "version"]).read_text().startswith("go version go1.26.8 "))
    stage("official-image-openssl-version")
    ssl_version = run("opensslofficial-version", [openssl, "version"]).read_text().strip()
    require(re.fullmatch(r"OpenSSL 3\.6\.5[ \t]+[^(\r\n]*\(Library: OpenSSL 3\.6\.5[ \t]+[^)\r\n]*\)", ssl_version))
    libraries = []
    for name in ("libcrypto", "libssl"):
        found = sorted(openssl.parent.glob(name + "*.dll"))
        require(len(found) == 1 and found[0].is_file())
        libraries.extend(found)
    runtime = {x.name: hash_file(x) for x in [openssl, *libraries]}
    cert = C / "tools/owner-courier/owner-recipient.pem"
    cert_sha = run("cert-id", [openssl, "x509", "-in", cert, "-noout", "-fingerprint", "-sha256"]).read_text()
    require(cert_sha.strip().split("=", 1)[-1].strip().upper() == "5D:2E:CC:88:0A:32:15:62:3B:6A:10:31:41:69:51:58:60:57:B6:7C:05:4A:1C:59:9A:77:9B:B6:DF:C0:27:6F")
    stage("official-windows-cms-compatibility-probe")
    probe = W / "cms-probe.txt"
    probe.write_bytes(b"Black Day CMS Windows compatibility probe; not a game file.\n")
    probe_sealed = W / "cms-probe.der"
    cms_seal(openssl, cert, probe, probe_sealed, "cms-probe-cipher")
    cms_meta = run("cms-probe-algorithms", [openssl, "cms", "-cmsout", "-print", "-inform", "DER",
                                          "-in", probe_sealed]).read_text()
    require(all(x in cms_meta for x in ("1.2.840.113549.1.9.16.1.23", "2.16.840.1.101.3.4.1.46",
                                        "1.2.840.113549.1.1.7")) and
            re.search(r"\bmgf1\b|1\.2\.840\.113549\.1\.1\.8", cms_meta, re.I) and
            sum(bool(re.search(r"sha256|2\.16\.840\.1\.101\.3\.4\.2\.1", ln, re.I))
                for ln in cms_meta.splitlines()) >= 2)
    probe.unlink()
    probe_sealed.unlink()
    require(runtime == {x.name: hash_file(x) for x in [openssl, *libraries]})
    stage("verified-scons-wheel-for-vs2026")
    wheel = W / "scons-4.11.1-py3-none-any.whl"
    download("https://files.pythonhosted.org/packages/8e/43/"
             "d6285848e893c19682c06e92679dc1a07d37ff7ea148747b1df681ec496c/" + wheel.name,
             wheel, 4123659, "454cef364348053422696e3d2ecb4fa593c96a624f955842eaaea64f95c8d11d")
    run("scons-install", [sys.executable, "-m", "pip", "install", "--no-input", "--no-index",
                         "--no-deps", wheel])

    stage("strict-release-dll")
    dll = P / "bin" / DLL
    dll.unlink()
    build = run("native-build", [sys.executable, "-c", "from SCons.Script import main; main()",
                "platform=windows", "target=template_release", "arch=x86_64",
                "use_mingw=no", "use_static_cpp=yes", "silence_msvc=no", "verbose=yes", "-j4",
                f"blackday_commit={COMMIT}"], cwd=P / "native", timeout=3600)
    log = build.read_text(encoding="utf-8", errors="replace")
    require(all(f in log for f in ("/fp:precise", "/W4", "/WX")) and
            not re.search(r"/fp:(fast|contract)|-ffast-math|-Ofast|-ffp-contract=(?:fast|on)", log))
    require(dll.is_file())
    export = run("dll-exports", ["dumpbin.exe", "/exports", dll]).read_text(errors="replace")
    headers = run("dll-headers", ["dumpbin.exe", "/headers", dll]).read_text(errors="replace")
    deps = run("dll-dependents", ["dumpbin.exe", "/dependents", dll]).read_text(errors="replace")
    require(re.search(r"\bblack_day_library_init\b", export) and re.search(r"8664 machine \(x64\)", headers)
            and not re.search(r"(?i)\b(?:vcruntime|msvcp|concrt)\d+[^\s]*\.dll\b", deps))

    stage("exact-windows-package")
    checker = P / "tools/release/release_check.py"
    stamp = P / "data/build_stamp.json"
    require(not stamp.exists())
    run("stamp", [sys.executable, checker, "stamp", "--commit", COMMIT])
    try:
        args = E | {"GODOT": gd.as_posix(), "BLACK_DAY_OUTPUT": (W / "files").as_posix(),
                    "BLACK_DAY_REQUIRE_NATIVE": "1", "BLACK_DAY_DEMO": "0"}
        args.pop("BLACK_DAY_EXPECT_COMMIT", None)
        reexport = run("export", [bash, "tools/release/build.sh", "windows"], env=args, timeout=900)
        require(not re.search(r"SCRIPT ERROR|Parse Error|ERROR:", reexport.read_text(errors="replace")))
    finally:
        stamp.unlink(missing_ok=True)
    status = git("postbuild-status", "status", "--porcelain", "--ignore-submodules=untracked",
                 "--", ".", f":(exclude)bin/{DLL}")
    require(status == "")
    files = W / "files"
    require(hash_file(files / DLL) == hash_file(dll))
    run("inspect", [sys.executable, checker, "inspect", "--commit", COMMIT, "--exe",
                    files / "BlackDay.exe", "--dll", files / DLL])
    rel = W / "release"
    run("pack", [sys.executable, P / "tools/release/windows_channel.py", "pack", files, rel], timeout=300)
    manifest_path = rel / "windows-x64.json"
    manifest = json.loads(manifest_path.read_text())
    game = rel / f"BlackDay-{VERSION}-Windows-x64.zip"
    require(manifest == {"schema": 1, "version": VERSION, "sha256": hash_file(game),
                         "size": game.stat().st_size} and 100_000_000 < game.stat().st_size <= LIMIT)
    with zipfile.ZipFile(game) as z:
        require(sorted(z.namelist()) == sorted(FILES) and z.testzip() is None)

    stage("isolated-packed-boot")
    boot = W / "boot"
    boot.mkdir()
    with zipfile.ZipFile(game) as z:
        for member in FILES:
            extract(z, member, boot / member)
    profile = W / "boot-profile"
    profile.mkdir()
    isolated = E | {k: str(profile) for k in ("APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME",
                                               "XDG_CONFIG_HOME", "XDG_CACHE_HOME")}
    boot_log = W / "packed-boot.log"
    run("boot-console", [boot / "BlackDay.exe", "--headless", "--audio-driver", "Dummy",
                          "--quit-after", "300", "--log-file", boot_log],
        cwd=boot, env=isolated, timeout=120)
    text = boot_log.read_text(encoding="utf-8", errors="replace")
    require(re.search(r"Black Day 0\.29\.0 \| Godot 4\.7\.2[^|]*\| Windows \| debug=false", text)
            and not re.search(r"SCRIPT ERROR|Parse Error|ERROR:", text)
            and (profile / "Godot/app_userdata/Black Day").is_dir())
    shutil.rmtree(boot)

    old_dll = W / "old-abi48.dll"
    download(f"https://raw.githubusercontent.com/Andrey-Sema/Black_day/{OLD}/bin/{DLL}",
             old_dll, 1600512)
    require(git("old-blob", "hash-object", str(old_dll)) == OLD_BLOB)
    proofs = {}
    for mode, name in (("defense", "raven_keep_day1"), ("assault", "ridge_pass_day1")):
        stage(f"packed-native-{mode}")
        out = W / mode
        run(mode, [sys.executable, checker, "check", "--zip", game, "--manifest", manifest_path,
                   "--commit", COMMIT, "--out", out, "--version", VERSION,
                   "--scenario", P / f"tools/bench/scenarios/{name}.json",
                   "--native", mode, "--expect-cpp", "--old-dll", old_dll,
                   "--measure-s", "10", "--skip-to-tick", "300", "--timeout-min", "9"], timeout=640)
        report = json.loads((out / "report.json").read_text())
        launch = report["release_run"]
        battle = launch["battle"]
        owner = launch["native_library"]["versions"]["NativeSiegeSession"]
        require(report["commit"] == COMMIT and report["native"] == mode and report["expect_cpp"] and
                report["failed"] == 0 and report["checks"] and all(x["ok"] for x in report["checks"]) and
                report["zip"]["sha256"] == manifest["sha256"] and report["zip"]["size"] == manifest["size"] and
                launch["debug_build"] is False and launch["version"] == VERSION and
                owner["built"] == ABI == owner["expected"] and
                launch["native_library"]["sha256"] == hash_file(dll)
                and battle["ticks_observed"] == battle["cpp_ticks"] > 0
                and not battle["fallback"])
        proofs[mode] = {"scenario": name, "start_tick": battle["from_tick"], "end_tick": battle["to_tick"],
                        "ticks": battle["ticks_observed"], "cpp_ticks": battle["cpp_ticks"], "fallback": False}
        shutil.rmtree(out / "unpacked")
    require(hash_file(game) == manifest["sha256"])

    stage("owner-envelope")
    payload = dict(schema=1, repository=E["GITHUB_REPOSITORY"], workflow_head=E["GITHUB_SHA"],
                   run_id=int(E["GITHUB_RUN_ID"]), run_attempt=1, commit=COMMIT, tree=TREE,
                   platform="Windows x64", version=VERSION, abi=ABI, godot=GODOT,
                   boot="release-extracted-windows", native=proofs, game=manifest,
                   cms_runtime={"openssl_version": "3.6.5", "bin_sha256": runtime},
                   runtime_members={name: hash_file(files / name) for name in FILES},
                   limits=["F9 UI and mid-battle Save/Continue not exercised in the packed harness",
                           "Measured native windows, not full-battle outcomes or default flag coverage"])
    require(runtime == {x.name: hash_file(x) for x in [openssl, *libraries]})
    content = W / "authenticated-content.zip"
    with zipfile.ZipFile(content, "w", compression=zipfile.ZIP_STORED) as z:
        z.write(game, game.name)
        z.write(manifest_path, "windows-x64.json")
        z.writestr("verification.json", json.dumps(payload, sort_keys=True, indent=2))
    sealed = W / "sealed"
    sealed.mkdir()
    temp = W / "owner-unpublished.cms"
    cms_seal(openssl, cert, content, temp, "seal")
    require(runtime == {x.name: hash_file(x) for x in [openssl, *libraries]})
    require(content.stat().st_size < temp.stat().st_size <= LIMIT + 16384)
    temp.rename(sealed / "owner.cms")
    print("Sealed a package which passed isolated packed Windows boot and both ABI49 battle windows.", flush=True)


if __name__ == "__main__":
    try:
        windoors()
    except Exception as exc:
        # Do not print tracebacks, child output, paths or reports to the public runner log.
        code = exc.code if isinstance(exc, GateFailure) else type(exc).__name__
        print(f"::error::Owner courier stopped at {STAGE} ({code}). No game artifact was uploaded.",
              flush=True)
        sys.exit(1)
