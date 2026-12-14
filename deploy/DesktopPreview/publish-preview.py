"""Build a public preview pin or promote one immutable build on the file server.

Run prepare on the x64 build machine and publish in the existing file-server
working directory. Only channel.json is mutable. Never upload build.json.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

PROJECT = "reparo-preview"
BASE = "https://file.thetechnologist.io/" + PROJECT


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def sha(path):
    require(path.is_file() and not path.is_symlink(), "Expected regular artifact")
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest().upper()


def encode(record):
    return (json.dumps(record, separators=(",", ":"), ensure_ascii=True) + "\n").encode("ascii")


def validate(pin):
    fields = "schema channel platform version commit installer bytes sha256 product files payloadSha256".split()
    require(list(pin) == fields, "Unexpected channel fields")
    require(pin["schema"] == "reparo-desktop-preview/1" and pin["channel"] == "preview"
            and pin["platform"] == "windows-x64", "Wrong channel")
    version = re.fullmatch(r"2\.0\.0-preview\.([1-9][0-9]{0,4})", pin["version"])
    require(version and 4 <= int(version[1]) <= 65535, "Invalid version")
    require(re.fullmatch("[a-f0-9]{40}", pin["commit"]), "Invalid source")
    require(re.fullmatch(r"\{[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}\}", pin["product"]), "Invalid product")
    require(all(re.fullmatch("[0-9A-F]{64}", pin[k]) for k in ("sha256", "payloadSha256")), "Invalid digest")
    require(2**20 <= pin["bytes"] <= 250 * 2**20 and 0 < pin["files"] <= 1500, "Invalid size")
    require(pin["installer"] == f"{BASE}/{pin['commit']}/Reparo-{pin['version']}-Setup-x64.exe", "Invalid URL")
    return int(version[1])


def prepare(folder, output):
    meta = json.loads((folder / "build.json").read_text(encoding="utf-8-sig"))
    require(meta["name"] == "Reparo Desktop Preview" and meta["validation"] is False, "Validation product refused")
    exe = folder / f"Reparo-{meta['preview']}-Setup-x64.exe"
    require(sha(exe) == meta["setupHash"], "Installer digest mismatch")
    app = folder / "app"
    files = sorted(app.iterdir(), key=lambda p: p.name)
    require(len(files) == meta["fileCount"] and sha(app / "Reparo.ps1") == meta["cliHash"], "Payload changed")
    require(all(re.fullmatch("[A-Za-z0-9_.+-]+", p.name) for p in files), "Unexpected filename")
    lines = [f"{p.name}={sha(p)}" for p in files] + ["bin\\reparo2.cmd=" + sha(folder / "reparo2.cmd")]
    if (folder / "reparo.cmd").exists():
        lines.append("bin\\reparo.cmd=" + sha(folder / "reparo.cmd"))
    digest = hashlib.sha256("\n".join(lines).encode("ascii")).hexdigest().upper()
    pin = dict(schema="reparo-desktop-preview/1", channel="preview", platform="windows-x64",
               version=meta["preview"], commit=meta["head"], installer=f"{BASE}/{meta['head']}/{exe.name}",
               bytes=exe.stat().st_size, sha256=sha(exe), product=meta["product"],
               files=len(files), payloadSha256=digest)
    validate(pin)
    with output.open("xb") as f:
        f.write(encode(pin))
    print(sha(output))


def publish(stage, reviewed, previous):
    import fcntl
    root = Path.cwd()
    require(stage.parent == Path("incoming") and re.fullmatch("[A-Za-z0-9_.-]+", stage.name)
            and stage.name not in (".", "..") and not stage.is_symlink(), "Expected incoming staging directory")
    for directory in ("incoming", "data", "data/public", "receipts"):
        require(not Path(directory).is_symlink() and Path(directory).is_dir(), "Unsafe server layout")
    src = stage / "channel.json"
    require(sha(src) == reviewed and src.stat().st_size <= 8192, "Review pin mismatch")
    raw = src.read_bytes()
    new = json.loads(raw)
    require(encode(new) == raw, "Use canonical JSON")
    number = validate(new)
    release = Path("data/public") / PROJECT
    version = release / new["commit"]
    pointer = release / "channel.json"
    setup = stage / new["installer"].split("/")[-1]
    require(sha(setup) == new["sha256"] and setup.stat().st_size == new["bytes"], "Staged installer mismatch")
    with Path("receipts/reparo-preview.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        require(not any(p.is_symlink() for p in (release, version, pointer)), "Refusing symlinks")
        if pointer.exists():
            require(sha(pointer) == previous, "Previous pin differs. Refresh before promoting")
            old = json.loads(pointer.read_bytes())
            require(number > validate(old) and old["product"] != new["product"], "Only new previews can be promoted")
        else:
            require(previous == "none", "Missing previous channel")
        if not version.exists():
            subprocess.run([sys.executable, "-B", "publish.py", "--area", "public", "--project", PROJECT,
                            "--version", new["commit"], "--source", str(setup)], check=True)
        require(sha(version / setup.name) == new["sha256"], "Published file digest mismatch")
        require(sha(src) == reviewed == hashlib.sha256(raw).hexdigest().upper(), "Changed staging pin")
        # Never alter any published version, stable project, index or web configuration.
        fd, temp = tempfile.mkstemp(prefix=".next-", dir=release)
        try:
            with os.fdopen(fd, "wb") as stream:
                stream.write(raw)
                stream.flush()
                os.fsync(stream.fileno())
            os.chmod(temp, 0o644)
            os.replace(temp, pointer)
        finally:
            Path(temp).unlink(missing_ok=True)
        require(sha(pointer) == reviewed, "Published channel verification failed")
        print(BASE + "/channel.json", reviewed)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_subparsers(required=True, dest="mode")
    build = modes.add_parser("prepare")
    build.add_argument("build", type=Path)
    build.add_argument("output", type=Path)
    live = modes.add_parser("publish")
    live.add_argument("stage", type=Path)
    live.add_argument("--reviewed", required=True)
    live.add_argument("--previous", required=True)
    args = parser.parse_args()
    if args.mode == "prepare":
        prepare(args.build, args.output)
    else:
        publish(args.stage, args.reviewed, args.previous)
