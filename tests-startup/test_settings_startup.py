"""Bundle-level regression for the settings crash, without touching user data."""
import json
import os
import plistlib
import shutil
import subprocess
import tempfile
import time
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
IDENTIFIERS = ("dev.local.CharacterNotification", "dev.local.CharacterNotification.dev")


class SettingsStartupTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.build = tempfile.TemporaryDirectory(prefix="charatify-settings-build-")
        cls.addClassCleanup(cls.build.cleanup)
        build = Path(cls.build.name)
        objects = []
        # Compile the actual settings dependencies without the GUI entry point.
        flags = ["-module-cache-path", str(build / "ModuleCache")]
        for module in ("AppConfiguration", "CharacterIconKit", "CharacterMediaKit", "NotificationCore"):
            obj = build / f"{module}.o"
            subprocess.run([
                "swiftc", *flags, "-parse-as-library", "-whole-module-optimization",
                "-emit-object", "-emit-module", "-module-name", module,
                "-emit-module-path", str(build / f"{module}.swiftmodule"),
                *map(str, sorted((ROOT / "Sources" / module).glob("*.swift"))),
                "-o", str(obj),
            ], check=True, cwd=ROOT)
            objects.append(str(obj))
        cls.executable = build / "SettingsStartupCheck"
        subprocess.run([
            "swiftc", *flags, "-parse-as-library", "-I", str(build),
            str(ROOT / "Sources/Charatify/Settings.swift"),
            str(ROOT / "Sources/Charatify/ExpressionLabels.swift"),
            str(ROOT / "Sources/Charatify/ExpressionAgentConnection.swift"),
            str(ROOT / "Sources/Charatify/ExpressionMCPServer.swift"),
            str(ROOT / "tests-startup/SettingsStartupCheck.swift"),
            *objects, "-o", str(cls.executable),
        ], check=True, cwd=ROOT)

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="charatify-settings-home-")
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name).resolve()

    def make_bundle(self, bundle_id):
        contents = self.home / f"{bundle_id}.app/Contents"
        executable = contents / "MacOS/SettingsStartupCheck"
        executable.parent.mkdir(parents=True, exist_ok=True)
        if not executable.exists():
            executable.write_bytes(self.executable.read_bytes())
            executable.chmod(0o755)
        (contents / "Info.plist").write_bytes(plistlib.dumps({
            "CFBundleIdentifier": bundle_id,
            "CFBundleExecutable": executable.name,
            "CFBundlePackageType": "APPL",
        }))
        return executable

    def launch(self, bundle_id, values, enabled, duration, display,
               use_character_menu_icon=None, use_character_dock_icon=None, *, notification_scale=None,
               notification_app_ids=(), restricts_notification_apps=False):
        executable = self.make_bundle(bundle_id)
        fixture = self.home / "settings.plist"
        # Override the app's persistent filter even when this case tests the fallback.
        fixture.write_bytes(plistlib.dumps({"notificationAppFilter": b"", **values}))
        cmd = [str(executable), bundle_id, str(fixture), str(enabled).lower(), str(duration),
               display, str(self.home), str(notification_scale), ",".join(notification_app_ids),
               str(restricts_notification_apps).lower()]
        if use_character_menu_icon is not None and use_character_dock_icon is not None:
            cmd.extend([str(use_character_menu_icon).lower(), str(use_character_dock_icon).lower()])
        result = subprocess.run(cmd, env=dict(os.environ, CFFIXED_USER_HOME=str(self.home)),
            capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn(f"Settings startup passed: {bundle_id}", result.stdout)

    def test_startup_reads_settings_in_both_bundles(self):
        for bundle_id in IDENTIFIERS:
            with self.subTest(bundle_id=bundle_id):
                self.launch(bundle_id, {"enabled": False, "duration": 11, "displayID": "saved-display"},
                            False, 11, "saved-display")

    def test_startup_clamps_duration_and_tolerates_invalid_optional_data(self):
        for bundle_id in IDENTIFIERS:
            with self.subTest(bundle_id=bundle_id):
                self.launch(bundle_id, {"enabled": True, "duration": 999, "displayID": "main",
                                       "characterAppearance": b"invalid json", "iconConfiguration": b"invalid json"},
                            True, 30, "main")

    def test_startup_reads_and_clamps_notification_scale(self):
        for saved, expected in [("invalid", 1), (0.5, 0.75), (1.25, 1.25), (2, 1.5)]:
            with self.subTest(saved=saved):
                self.launch(IDENTIFIERS[0], {"enabled": True, "duration": 8, "displayID": "main",
                                            "notificationScale": saved}, True, 8, "main",
                            notification_scale=expected)

    def test_startup_reads_notification_app_filter(self):
        app_ids = ("com.apple.mail", "com.apple.ical")
        for restricts_apps in (False, True):
            with self.subTest(restricts_apps=restricts_apps):
                saved_filter = json.dumps({
                    "restrictsApps": restricts_apps,
                    "selectedBundleIDs": app_ids,
                }).encode()
                self.launch(IDENTIFIERS[0], {"enabled": True, "duration": 8, "displayID": "main",
                                            "notificationAppFilter": saved_filter},
                            True, 8, "main", notification_app_ids=app_ids,
                            restricts_notification_apps=restricts_apps)

    def test_startup_reads_independent_icon_toggles(self):
        cases = [(False, True), (True, False), (False, False)]
        for bundle_id in IDENTIFIERS:
            for menu_icon, dock_icon in cases:
                with self.subTest(bundle_id=bundle_id, menu_icon=menu_icon, dock_icon=dock_icon):
                    self.launch(bundle_id, {
                        "enabled": True,
                        "duration": 8,
                        "displayID": "main",
                        "useCharacterMenuBarIcon": menu_icon,
                        "useCharacterDockIcon": dock_icon,
                    }, True, 8, "main", menu_icon, dock_icon)

    def test_stdio_mcp_registers_expressions_in_running_settings(self):
        executable = self.make_bundle(IDENTIFIERS[1])
        media_root = self.home / "Library/Application Support/CharacterNotification-Dev"
        media_root.mkdir(parents=True)
        image = self.home / "test character.png"
        shutil.copyfile(ROOT / "Resources/Charatify.png", image)
        shutil.copyfile(image, media_root / "character.png")
        invalid_image = self.home / "invalid.png"
        invalid_image.write_text("not an image")
        video = ROOT / "assets/intro-video/Charatify-intro-ja.mp4"
        environment = dict(os.environ, CFFIXED_USER_HOME=str(self.home))

        def call(name, **arguments):
            return ("tools/call", {"name": name, "arguments": arguments})

        def request(*calls):
            lines = [json.dumps({"jsonrpc": "2.0", "id": index, "method": method, "params": params})
                     for index, (method, params) in enumerate(calls)]
            process = subprocess.run([str(executable), "--mcp", str(socket_path)], input="\n".join(lines) + "\n",
                                     env=environment, capture_output=True, text=True, check=True, timeout=30)
            responses = [json.loads(line) for line in process.stdout.splitlines()]
            self.assertEqual([response["id"] for response in responses], list(range(len(calls))))
            return [response["result"] for response in responses]

        with tempfile.TemporaryDirectory(prefix="charatify-mcp-", dir="/tmp") as socket_dir:
            socket_path = Path(socket_dir) / "app.sock"
            no_app, = request(call("list_expressions"))
            self.assertTrue(no_app["isError"])
            listener = subprocess.Popen([str(executable), "--serve-expressions", str(socket_path), str(self.home)],
                                        env=environment)
            try:
                deadline = time.monotonic() + 5
                while not socket_path.is_socket() and listener.poll() is None and time.monotonic() < deadline:
                    time.sleep(0.02)
                self.assertTrue(socket_path.is_socket(), "The app did not start its local expression listener")
                initialized, tools, before, added, duplicate, invalid, video_result, after = request(
                    ("initialize", {"protocolVersion": "2025-11-25", "capabilities": {},
                                    "clientInfo": {"name": "test", "version": "1"}}),
                    ("tools/list", {}),
                    call("list_expressions"),
                    call("set_expression_asset", expression="done", path=str(image)),
                    call("set_expression_asset", expression="done", path=str(video)),
                    call("set_expression_asset", expression="done", path=str(invalid_image), replace=True),
                    call("set_expression_asset", expression="sleepy", path=str(video)),
                    call("list_expressions"),
                )
                self.assertEqual(initialized["protocolVersion"], "2025-11-25")
                self.assertEqual([tool["name"] for tool in tools["tools"]], ["list_expressions", "set_expression_asset"])
                self.assertEqual(Path(before["structuredContent"]["referenceImagePath"]).resolve(),
                                 media_root / "character.png")
                self.assertFalse(any(slot["registered"] for slot in before["structuredContent"]["expressions"]))
                self.assertEqual(added["structuredContent"], {"expression": "done", "kind": "image", "registered": True})
                self.assertTrue(duplicate["isError"])
                self.assertTrue(invalid["isError"])
                self.assertEqual(video_result["structuredContent"]["kind"], "video")
                registered = {slot["id"]: slot["kind"] for slot in after["structuredContent"]["expressions"]
                              if slot["registered"]}
                self.assertEqual(registered, {"done": "image", "sleepy": "video"})

                modern = {"io.modelcontextprotocol/protocolVersion": "2026-07-28"}
                method, params = call("set_expression_asset", expression="done", path=str(video), replace=True)
                discovered, replaced = request(("server/discover", {"_meta": modern}),
                                               (method, dict(params, _meta=modern)))
                self.assertIn("2026-07-28", discovered["supportedVersions"])
                self.assertEqual(replaced["resultType"], "complete")
                self.assertEqual(replaced["structuredContent"]["kind"], "video")
                manifest = json.loads((media_root / "expressions/done/media.json").read_text())
                self.assertEqual(manifest["kind"], "video")
            finally:
                listener.terminate()
                listener.wait(timeout=5)


if __name__ == "__main__":
    unittest.main()
