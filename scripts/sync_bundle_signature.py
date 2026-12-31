"""Align the final app and extension signatures with their installed bundle IDs."""
import argparse
import plistlib
import shutil
import struct
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

from macho_inspect import string

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "NativeDownloads/tools"))
from macho_text import _commands
from signing_metadata import embedded_entitlements


def align_app_id(entitlements, bundle_id):
    key = "application-identifier"
    if key not in entitlements:
        return
    prefix, _, old_id = entitlements[key].partition(".")
    if not prefix or not old_id:
        raise ValueError("Expected a prefixed application-identifier")
    if not old_id.endswith("*") and old_id != bundle_id:
        entitlements[key] = f"{prefix}.{bundle_id}"


def verify_signature(binary, bundle_id, expected):
    data = binary.read_bytes()
    # This validates the load commands, superblob and slot bounds before the directory lookup.
    if embedded_entitlements(data) != expected:
        raise ValueError(f"{binary}: signed entitlements differ from expected values")
    for cmd, at in _commands(data):
        if cmd != 0x1D:  # LC_CODE_SIGNATURE
            continue
        start, = struct.unpack_from("<I", data, at + 8)
        count, = struct.unpack_from(">I", data, start + 8)
        primary = False
        for i in range(count):
            slot, offset = struct.unpack_from(">II", data, start + 12 + 8 * i)
            if slot != 0 and not 0x1000 <= slot < 0x1005:
                continue
            directory = start + offset
            magic, size = struct.unpack_from(">II", data, directory)
            if magic != 0xFADE0C02 or size < 24:
                raise ValueError(f"{binary}: invalid CodeDirectory")
            ident, = struct.unpack_from(">I", data, directory + 20)
            actual = string(data, directory + ident, directory + size)
            if actual != bundle_id:
                raise ValueError(f"{binary}: CodeDirectory identifies {actual}, expected {bundle_id}")
            if slot == 0:
                primary = True
        if primary:
            return
    raise ValueError(f"{binary}: missing primary CodeDirectory")


def bundle_metadata(bundle):
    info = plistlib.loads((bundle / "Info.plist").read_bytes())
    bundle_id = info["CFBundleIdentifier"]
    executable = info["CFBundleExecutable"]
    if not bundle_id or not executable or Path(executable).name != executable:
        raise ValueError(f"{bundle}: invalid bundle identifier or executable")
    return bundle_id, bundle / executable


def check_input(ipa, no_plugins):
    # cyan re-signs from XML only, so a DER-only grant would already be lost after injection.
    with zipfile.ZipFile(ipa) as archive:
        root = zipfile.Path(archive)
        app, = (entry for entry in (root / "Payload").iterdir() if entry.name.endswith(".app"))
        bundles = [app]
        if not no_plugins:
            prefix = app.at + "PlugIns/"
            extensions = {name.split(".appex/", 1)[0] + ".appex/" for name in archive.namelist()
                          if name.startswith(prefix) and ".appex/" in name}
            bundles.extend(root / name for name in sorted(extensions))
        for bundle in bundles:
            _, binary = bundle_metadata(bundle)
            try:
                embedded_entitlements(binary.read_bytes())
            except ValueError as error:
                raise ValueError(f"{binary.at}: {error}") from error


def sync_bundle(bundle):
    bundle_id, binary = bundle_metadata(bundle)
    if binary.is_symlink():
        raise ValueError(f"{binary}: expected a bundle executable, not a symlink")
    expected = embedded_entitlements(binary.read_bytes())
    align_app_id(expected, bundle_id)
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "entitlements.plist"
        if expected:
            path.write_bytes(plistlib.dumps(expected, sort_keys=False))
        if shutil.which("codesign"):
            command = ["codesign", "--force", "--sign", "-", "--timestamp=none", "--identifier", bundle_id]
            if expected:
                command += ["--entitlements", str(path), "--generate-entitlement-der"]
            subprocess.run(command + [str(binary)], check=True)
            subprocess.run(["codesign", "--verify", "--strict", str(binary)], check=True)
        else:
            subprocess.run(["ldid", "-Cadhoc", "-I" + bundle_id, "-S" + (str(path) if expected else ""),
                            str(binary)], check=True)
    verify_signature(binary, bundle_id, expected)


def sync_app(app):
    for extension in sorted((app / "PlugIns").rglob("*.appex")):
        if extension.is_symlink():
            raise ValueError(f"{extension}: expected an extension directory, not a symlink")
        sync_bundle(extension)
    sync_bundle(app)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("path", type=Path)
    parser.add_argument("--check-input", action="store_true", help="validate the original IPA before injection")
    parser.add_argument("--no-plugins", action="store_true", help="exclude extensions removed during packaging")
    args = parser.parse_args(argv)
    if args.check_input:
        check_input(args.path, args.no_plugins)
    elif args.no_plugins:
        parser.error("--no-plugins requires --check-input")
    else:
        sync_app(args.path)


if __name__ == "__main__":
    main()
