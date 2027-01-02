import filecmp
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile


CRATE = Path(__file__).resolve().parent
ARCHIVE = "libclover_wgsl.a"
IOS = "aarch64-apple-ios"


def target_dir():
    if os.environ.get("CARGO_TARGET_DIR"):
        return Path(os.environ["CARGO_TARGET_DIR"]).resolve()
    if shutil.which("git"):
        common = subprocess.run(["git", "rev-parse", "--git-common-dir"], cwd=CRATE,
                                capture_output=True, text=True)
        if common.returncode == 0:
            main = (CRATE / common.stdout.rstrip("\n")).resolve().parent / "vendor/clover-wgsl"
            if (main / "Cargo.toml").is_file():
                return main / "build/target"
    return CRATE / "build/target"


def inputs(ios, flags):
    files = [Path(name) for name in ("Cargo.toml", "Cargo.lock", "build.py", "build-ios.sh")]
    for folder in ("src", "include") if ios else ("src", "include", "tests"):
        files.extend(sorted(p for p in Path(folder).rglob("*") if p.is_file()))
    cargo_home = Path(os.environ.get("CARGO_HOME", Path.home() / ".cargo"))
    for folder in [cargo_home, *(p / ".cargo" for p in (*CRATE.parents, CRATE))]:
        for name in ("config", "config.toml"):
            if (folder / name).is_file():
                files.append(folder / name)
    if Path("build.rs").is_file():
        files.append(Path("build.rs"))
    env = {k: v for k, v in os.environ.items() if k.startswith(
        ("CARGO_PROFILE_", "CARGO_TARGET_AARCH64_APPLE_IOS_", "CARGO_BUILD_", "RUSTC"))
        or k in ("RUSTFLAGS", "CARGO_ENCODED_RUSTFLAGS", "IPHONEOS_DEPLOYMENT_TARGET",
                 "SDKROOT", "DEVELOPER_DIR", "MACOSX_DEPLOYMENT_TARGET")}
    h = hashlib.sha256(subprocess.check_output([os.environ.get("RUSTC", "rustc"), "-Vv"]))
    h.update(json.dumps([flags, env], sort_keys=True).encode())
    # Detect even an edit reverted during compilation without making timestamps part of the cache key.
    changes = [(s.st_ino, s.st_ctime_ns) for s in map(Path.stat, files)]
    for path in files:
        h.update(os.fsencode(path) + b"\0" + hashlib.sha256(path.read_bytes()).digest())
    return h.hexdigest(), changes


def publish(src, dst):
    if dst.exists() and filecmp.cmp(src, dst, shallow=False):
        return
    dst.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=dst.parent) as tmp:
        staged = Path(tmp) / ARCHIVE
        if subprocess.run(["cp", "-c", src, staged], stderr=subprocess.DEVNULL).returncode:
            subprocess.run(["cp", src, staged], check=True)
        # A clone can predate the dylib linked against the previously installed archive.
        staged.touch()
        os.replace(staged, dst)


def build_ios():
    lib = Path(subprocess.check_output(["rustc", "--print", "sysroot"], text=True).strip()) / "lib/rustlib" / IOS / "lib"
    flags = ["--release", "--target", IOS]
    if not any(lib.glob("libstd-*.rlib")):
        os.environ["RUSTC_BOOTSTRAP"] = "1"
        flags.append("-Zbuild-std=std,panic_unwind")
    cache = target / ".ios-cache"
    before = inputs(True, flags)
    archive = cache / before[0] / ARCHIVE
    if not archive.is_file():
        # Cargo uses mtimes for path packages, which can go backwards across checkouts.
        run("cargo", "clean", "--locked", "-p", "clover-wgsl", "--release", "--target", IOS)
        run("cargo", "build", "--locked", *flags)
        if inputs(True, flags) != before:
            sys.exit("Clover inputs changed during iOS compilation")
        publish(target / IOS / "release" / ARCHIVE, archive)
    publish(archive, Path("build/ios") / ARCHIVE)
    entries = [p for p in cache.iterdir() if re.fullmatch("[0-9a-f]{64}", p.name) and p.is_dir()]
    for old in sorted(entries, key=lambda p: p.stat().st_mtime_ns, reverse=True)[4:]:
        shutil.rmtree(old)


def build_host(smoke, link):
    before = inputs(False, [])
    key = before[0]
    stamp = target / ".clover-host"
    fresh = stamp.exists() and stamp.read_text() == key
    stamp.unlink(missing_ok=True)
    if not fresh:
        run("cargo", "clean", "--locked", "-p", "clover-wgsl", "--profile", "dev")
        host = subprocess.check_output(["rustc", "--print", "host-tuple"], text=True).strip()
        run("cargo", "clean", "--locked", "-p", "clover-wgsl", "--release", "--target", host)
    if smoke:
        run("cargo", "test", "--locked")
        host = subprocess.check_output(["rustc", "--print", "host-tuple"], text=True).strip()
        run("cargo", "test", "--locked", "--release", "--target", host, "compiler_panic_returns_a_c_error")
    run("cargo", "build", "--locked")
    if inputs(False, []) != before:
        sys.exit("Clover inputs changed during host compilation")
    stamp.write_text(key)
    run(*link, target / "debug" / ARCHIVE)


def run(*args):
    subprocess.run(args, check=True, pass_fds=(lock.fileno(),))


target = target_dir()
os.environ["CARGO_TARGET_DIR"] = str(target)
os.chdir(CRATE)
target.mkdir(parents=True, exist_ok=True)
with (target / ".clover-lock").open("a") as lock:
    # Cargo releases its own lock before the archive is consumed.
    fcntl.flock(lock, fcntl.LOCK_EX)
    if sys.argv[1] == "ios":
        build_ios()
    else:
        build_host(sys.argv[1] == "smoke", sys.argv[2:])
