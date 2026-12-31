import plistlib
import struct
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

import sync_bundle_signature as sync


def image(identifier, grants=None, der_only=False):
    name = identifier.encode() + b"\0"
    directory = struct.pack(">6I", 0xFADE0C02, 44 + len(name), 0x20001, 2, 0, 44) + bytes(20) + name
    slots = [(0, directory)]
    if der_only:
        slots.append((7, struct.pack(">II", 0xFADE7172, 8)))
    elif grants:
        xml = plistlib.dumps(grants)
        slots.append((5, struct.pack(">II", 0xFADE7171, len(xml) + 8) + xml))
    index = blobs = b""
    for slot, blob in slots:
        index += struct.pack(">II", slot, 12 + len(slots) * 8 + len(blobs))
        blobs += blob
    signature = struct.pack(">III", 0xFADE0CC0, 12 + len(index + blobs), len(slots)) + index + blobs
    return (struct.pack("<8I", 0xFEEDFACF, 0x100000C, 0, 2, 1, 16, 0, 0)
            + struct.pack("<4I", 0x1D, 16, 48, len(signature)) + signature)


def bundle(root, path, identifier):
    folder = root / path
    folder.mkdir(parents=True)
    (folder / "Info.plist").write_bytes(plistlib.dumps({
        "CFBundleIdentifier": identifier, "CFBundleExecutable": "Runner",
    }))
    return folder / "Runner"


class BundleSignatureTests(unittest.TestCase):
    def test_application_identifier(self):
        for original, result in [("TEAM.old.app", "TEAM.new.app"), ("TEAM.new.app", "TEAM.new.app"),
                                 ("TEAM.old.*", "TEAM.old.*"), ("TEAM.*", "TEAM.*"), (None, None)]:
            with self.subTest(original=original):
                grants = {"application-identifier": original} if original else {}
                sync.align_app_id(grants, "new.app")
                self.assertEqual(grants, {"application-identifier": result} if result else {})

    @patch("shutil.which", return_value=None)
    def test_ldid_app_and_extensions(self, which):
        groups = {"keychain-access-groups": ["TEAM.old.app"],
                  "com.apple.security.application-groups": ["group.old.app"], "get-task-allow": False}
        with tempfile.TemporaryDirectory() as tmp:
            main = bundle(Path(tmp), "Example.app", "new.app")
            widget = bundle(main.parent, "PlugIns/Widget.appex", "new.widget")
            service = bundle(main.parent, "PlugIns/Service.appex", "new.service")
            main.write_bytes(image("old", {**groups, "application-identifier": "TEAM.old.app"}))
            widget.write_bytes(image("old", {"application-identifier": "OTHER.old.widget"}))
            service.write_bytes(image("old"))
            signed = {}

            def ldid(args, check):
                tool, flag, identity, signing, path = args
                self.assertEqual((tool, flag, identity[:2], signing[:2]), ("ldid", "-Cadhoc", "-I", "-S"))
                grants = plistlib.loads(Path(signing[2:]).read_bytes()) if signing != "-S" else {}
                signed[Path(path)] = (identity[2:], grants)
                Path(path).write_bytes(image(identity[2:], grants))

            with patch("subprocess.run", side_effect=ldid):
                sync.sync_app(main.parent)
            self.assertEqual(signed, {
                main: ("new.app", {**groups, "application-identifier": "TEAM.new.app"}),
                widget: ("new.widget", {"application-identifier": "OTHER.new.widget"}),
                service: ("new.service", {}),
            })

    def test_der_only_refused_before_signing(self):
        with tempfile.TemporaryDirectory() as tmp:
            main = bundle(Path(tmp), "Example.app", "new.app")
            main.write_bytes(image("old", der_only=True))
            with self.assertRaisesRegex(ValueError, "DER-only"):
                sync.sync_app(main.parent)

    def test_original_ipa_der_only(self):
        host = "Payload/Example.app"
        widget = host + "/PlugIns/Widget.appex"
        with tempfile.TemporaryDirectory() as tmp:
            ipa = Path(tmp) / "original.ipa"
            for der_bundle in (host, widget):
                with zipfile.ZipFile(ipa, "w") as archive:
                    for folder, identifier in [(host, "old.app"), (widget, "old.widget")]:
                        archive.writestr(folder + "/Info.plist", plistlib.dumps({
                            "CFBundleIdentifier": identifier, "CFBundleExecutable": "Runner",
                        }))
                        archive.writestr(folder + "/Runner", image(identifier, der_only=folder == der_bundle))
                args = ["--check-input", str(ipa)]
                with self.assertRaisesRegex(ValueError, der_bundle + "/Runner: DER-only"):
                    sync.main(args)
                if der_bundle == widget:
                    sync.main(args + ["--no-plugins"])
                else:
                    with self.assertRaisesRegex(ValueError, "DER-only"):
                        sync.main(args + ["--no-plugins"])

    def test_reject_stale_signature(self):
        with tempfile.TemporaryDirectory() as tmp:
            main = bundle(Path(tmp), "Example.app", "new.app")
            with patch("subprocess.run"):
                for app_id, error in [("TEAM.old.app", "entitlements"), ("TEAM.new.app", "CodeDirectory")]:
                    main.write_bytes(image("old", {"application-identifier": app_id}))
                    with self.assertRaisesRegex(ValueError, error):
                        sync.sync_app(main.parent)

    @unittest.skipUnless(sys.platform == "darwin", "requires Apple's codesign and clang")
    def test_real_codesign(self):
        with tempfile.TemporaryDirectory() as tmp:
            main = bundle(Path(tmp), "Example.app", "new.app")
            subprocess.run(["xcrun", "clang", "-x", "c", "-", "-o", str(main)],
                           input=b"int main(void) { return 0; }", check=True)
            entitlements = Path(tmp) / "original.plist"
            entitlements.write_bytes(plistlib.dumps({"application-identifier": "TEAM.old.app"}))
            subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(entitlements), str(main)], check=True)
            sync.sync_app(main.parent)
            details = subprocess.check_output(["codesign", "-d", "-v", str(main)], stderr=subprocess.STDOUT)
            self.assertIn(b"Identifier=new.app\n", details)
            xml = subprocess.check_output(["codesign", "-d", "--entitlements", "-", "--xml", str(main)])
            self.assertEqual(plistlib.loads(xml)["application-identifier"], "TEAM.new.app")
