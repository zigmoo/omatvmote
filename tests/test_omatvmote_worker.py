#!/usr/bin/env python3
"""Unit and safety regression tests for OmaTVMote."""

from __future__ import annotations

import asyncio
import importlib.util
import json
import re
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import AsyncMock

PLUGIN_ROOT = Path(__file__).resolve().parent.parent
WORKER_PATH = PLUGIN_ROOT / "bin" / "omatvmote_worker.py"

spec = importlib.util.spec_from_file_location("omatvmote_worker", WORKER_PATH)
assert spec and spec.loader
worker_mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(worker_mod)


class FakeEnum:
    def __init__(self, name: str) -> None:
        self.name = name


class TestValidationAndSanitization(unittest.TestCase):
    def test_validate_host_accepts_valid_targets(self) -> None:
        self.assertEqual(worker_mod.validate_host("10.0.1.182"), "10.0.1.182")
        self.assertEqual(worker_mod.validate_host("office-atv.local"), "office-atv.local")
        self.assertEqual(worker_mod.validate_host("fe80::1"), "fe80::1")

    def test_validate_host_rejects_shell_or_markup_injection(self) -> None:
        self.assertIsNone(worker_mod.validate_host("10.0.1.182; rm -rf /"))
        self.assertIsNone(worker_mod.validate_host("$(whoami)"))
        self.assertIsNone(worker_mod.validate_host("<img src=x>"))
        self.assertIsNone(worker_mod.validate_host("   "))

    def test_validate_url_restricts_to_http_https(self) -> None:
        self.assertEqual(
            worker_mod.validate_url("https://example.com/movie.mp4"),
            "https://example.com/movie.mp4",
        )
        self.assertEqual(
            worker_mod.validate_url("http://10.0.1.5:8080/stream.m3u8"),
            "http://10.0.1.5:8080/stream.m3u8",
        )
        self.assertIsNone(worker_mod.validate_url("file:///etc/passwd"))
        self.assertIsNone(worker_mod.validate_url("javascript:alert(1)"))
        self.assertIsNone(worker_mod.validate_url("not-a-url"))

    def test_sanitize_text_strips_nulls_and_bounds_length(self) -> None:
        self.assertEqual(worker_mod.sanitize_text("ab\x00cd", 10), "abcd")
        self.assertEqual(worker_mod.sanitize_text("x" * 50, 12), "x" * 12)

    def test_resolve_device_specs_covers_legacy_and_tvos_generations(self) -> None:
        gen3 = worker_mod.resolve_device_specs("AppleTV3,2", "Gen3", "Apple TV 3", "Legacy", "8.4.3")
        self.assertEqual(gen3["generation"], "Apple TV (3rd Gen · Rev A)")
        self.assertEqual(gen3["family"], "legacy")
        self.assertIn("Apple A5", gen3["chip"])
        self.assertIn("1080p HD", gen3["video"])
        self.assertFalse(gen3["supports_tvos_companion"])

        gen4k3 = worker_mod.resolve_device_specs("AppleTV14,1", "AppleTV4KGen3", "Apple TV 4K (gen 3)", "TvOS", "18.2")
        self.assertEqual(gen4k3["generation"], "Apple TV 4K (3rd Gen)")
        self.assertEqual(gen4k3["family"], "tvos_4k")
        self.assertIn("A15 Bionic", gen4k3["chip"])
        self.assertTrue(gen4k3["supports_tvos_companion"])
        self.assertTrue(gen4k3["supports_proximity_signin"])

        fallback = worker_mod.resolve_device_specs("", "Gen4", "Apple TV 4", "TvOS", "17.0")
        self.assertEqual(fallback["generation"], "Apple TV HD (4th Gen)")
        self.assertEqual(fallback["family"], "tvos_hd")
        self.assertEqual(fallback["type_label"], "Apple TV")

        hp = worker_mod.resolve_device_specs("AudioAccessory5,1", "HomePodMini", "HomePod Mini", "TvOS", "27.2.1")
        self.assertEqual(hp["category"], "homepod")
        self.assertEqual(hp["type_label"], "HomePod")

        mac = worker_mod.resolve_device_specs("MacBookPro18,2", "Unknown", "MacBookPro18,2", "MacOS", "")
        self.assertEqual(mac["category"], "mac")
        self.assertEqual(mac["type_label"], "Mac")
        self.assertEqual(mac["generation"], "MacBook Pro")

    def test_parse_avahi_browse_records_extracts_ips_and_txt_hints(self) -> None:
        sample = (
            '+;wlp191s0;IPv4;Office\\032Apple\\032TV;AirPlay Remote Video;local\n'
            '=;wlp191s0;IPv4;Office\\032Apple\\032TV;AirPlay Remote Video;local;Office-Apple-TV.local;10.0.1.182;7000;"deviceid=AA:BB:CC:DD:EE:01" "model=AppleTV3,2" "osvers=8.4.4"\n'
            '=;wlp191s0;IPv4;AppleTVDen;AirPlay Remote Video;local;AppleTVDen.local;10.0.1.120;7000;"deviceid=AA:BB:CC:DD:EE:02" "model=AppleTV14,1" "osvers=27.2.1"\n'
            '=;lo;IPv4;loop;AirPlay;local;localhost;127.0.0.1;7000;"model=Mac"\n'
        )
        recs = worker_mod.parse_avahi_browse_records(sample)
        self.assertEqual(sorted(recs.keys()), ["10.0.1.120", "10.0.1.182"])
        self.assertEqual(recs["10.0.1.182"]["raw_model"], "AppleTV3,2")
        self.assertEqual(recs["10.0.1.182"]["version"], "8.4.4")
        self.assertEqual(recs["10.0.1.120"]["raw_model"], "AppleTV14,1")


class TestWorkerDispatch(unittest.IsolatedAsyncioTestCase):
    def _make_fake_atv(self, vol_up_state: str = "Available") -> SimpleNamespace:
        features_map = {
            "VolumeUp": SimpleNamespace(state=FakeEnum(vol_up_state)),
            "VolumeDown": SimpleNamespace(state=FakeEnum(vol_up_state)),
            "SetVolume": SimpleNamespace(state=FakeEnum("Available")),
        }

        def get_feature(feat_name):
            name = getattr(feat_name, "name", str(feat_name))
            return features_map.get(name, SimpleNamespace(state=FakeEnum("Available")))

        return SimpleNamespace(
            features=SimpleNamespace(
                get_feature=get_feature,
                all_features=lambda include_unsupported=True: {
                    FakeEnum("Up"): SimpleNamespace(state=FakeEnum("Available")),
                    FakeEnum("Menu"): SimpleNamespace(state=FakeEnum("Available")),
                    FakeEnum("TextSet"): SimpleNamespace(state=FakeEnum("Available")),
                    FakeEnum("TextAppend"): SimpleNamespace(state=FakeEnum("Available")),
                },
            ),
            remote_control=SimpleNamespace(
                up=AsyncMock(),
                down=AsyncMock(),
                left=AsyncMock(),
                right=AsyncMock(),
                select=AsyncMock(),
                menu=AsyncMock(),
                home=AsyncMock(),
                home_hold=AsyncMock(),
                top_menu=AsyncMock(),
                control_center=AsyncMock(),
                guide=AsyncMock(),
                screensaver=AsyncMock(),
                channel_up=AsyncMock(),
                channel_down=AsyncMock(),
                play=AsyncMock(),
                pause=AsyncMock(),
                play_pause=AsyncMock(),
                stop=AsyncMock(),
                next=AsyncMock(),
                previous=AsyncMock(),
                skip_forward=AsyncMock(),
                skip_backward=AsyncMock(),
                set_position=AsyncMock(),
                set_repeat=AsyncMock(),
                set_shuffle=AsyncMock(),
                volume_up=AsyncMock(),
                volume_down=AsyncMock(),
            ),
            audio=SimpleNamespace(
                volume=30.0,
                output_devices=[SimpleNamespace(name="Office", identifier="dev-1")],
                set_volume=AsyncMock(),
                volume_up=AsyncMock(),
                volume_down=AsyncMock(),
                add_output_devices=AsyncMock(),
                remove_output_devices=AsyncMock(),
                set_output_devices=AsyncMock(),
            ),
            power=SimpleNamespace(
                power_state=FakeEnum("On"),
                turn_on=AsyncMock(),
                turn_off=AsyncMock(),
            ),
            keyboard=SimpleNamespace(
                text_focus_state=FakeEnum("Focused"),
                text_get=AsyncMock(return_value="hello"),
                text_append=AsyncMock(),
                text_set=AsyncMock(),
                text_clear=AsyncMock(),
            ),
            touch=SimpleNamespace(
                swipe=AsyncMock(),
                click=AsyncMock(),
                action=AsyncMock(),
            ),
            apps=SimpleNamespace(
                app_list=AsyncMock(
                    return_value=[SimpleNamespace(name="YouTube", identifier="com.google.ios.youtube")]
                ),
                launch_app=AsyncMock(),
            ),
            user_accounts=SimpleNamespace(
                account_list=AsyncMock(
                    return_value=[SimpleNamespace(name="Jason", identifier="acct-1")]
                ),
                switch_account=AsyncMock(),
            ),
            stream=SimpleNamespace(
                play_url=AsyncMock(),
                stream_file=AsyncMock(),
                close=AsyncMock(),
            ),
        )

    async def test_unknown_command_returns_error(self) -> None:
        events = []
        w = worker_mod.OmaTvMoteWorker(asyncio.get_running_loop(), emit_fn=events.append)
        resp = await w.dispatch({"id": 1, "cmd": "bogus"})
        self.assertFalse(resp["ok"])
        self.assertIn("Unknown command", resp["error"])

    async def test_remote_requires_connection(self) -> None:
        w = worker_mod.OmaTvMoteWorker(asyncio.get_running_loop(), emit_fn=lambda _: None)
        resp = await w.dispatch({"id": 2, "cmd": "remote", "action": "menu"})
        self.assertFalse(resp["ok"])
        self.assertIn("Not connected", resp["error"])

    async def test_remote_and_feature_commands_dispatch(self) -> None:
        events = []
        w = worker_mod.OmaTvMoteWorker(asyncio.get_running_loop(), emit_fn=events.append)
        w.atv = self._make_fake_atv()

        resp = await w.dispatch({"id": 3, "cmd": "remote", "action": "up", "input_action": "Hold"})
        self.assertTrue(resp["ok"])
        w.atv.remote_control.up.assert_awaited_once()

        resp = await w.dispatch({"id": 4, "cmd": "remote", "action": "skip_forward", "seconds": 15})
        self.assertTrue(resp["ok"])
        w.atv.remote_control.skip_forward.assert_awaited_once_with(time_interval=15.0)

        resp = await w.dispatch({"id": 5, "cmd": "audio", "op": "set_volume", "level": 45})
        self.assertTrue(resp["ok"])
        w.atv.audio.set_volume.assert_awaited_once_with(45.0)

        resp = await w.dispatch({"id": 6, "cmd": "keyboard", "op": "append", "text": "matrix"})
        self.assertTrue(resp["ok"])
        w.atv.keyboard.text_append.assert_awaited_once_with("matrix")

        resp = await w.dispatch({"id": 61, "cmd": "keyboard", "op": "submit", "text": "hello@example.com"})
        self.assertTrue(resp["ok"])
        w.atv.keyboard.text_set.assert_awaited_once_with("hello@example.com")
        w.atv.remote_control.select.assert_awaited_once()

        resp = await w.dispatch({"id": 7, "cmd": "touch", "op": "swipe", "start_x": 100, "start_y": 500, "end_x": 900, "end_y": 500, "duration_ms": 150})
        self.assertTrue(resp["ok"])
        w.atv.touch.swipe.assert_awaited_once_with(100, 500, 900, 500, 150)

        resp = await w.dispatch({"id": 8, "cmd": "apps", "op": "list"})
        self.assertTrue(resp["ok"])
        self.assertEqual(resp["data"]["apps"][0]["name"], "YouTube")

        resp = await w.dispatch({"id": 9, "cmd": "accounts", "op": "list"})
        self.assertTrue(resp["ok"])
        self.assertEqual(resp["data"]["accounts"][0]["name"], "Jason")

        resp = await w.dispatch({"id": 10, "cmd": "stream", "op": "play_url", "url": "https://example.com/v.mp4", "position": 12})
        self.assertTrue(resp["ok"])
        w.atv.stream.play_url.assert_awaited_once_with("https://example.com/v.mp4", position=12)

        bad_stream = await w.dispatch({"id": 11, "cmd": "stream", "op": "play_url", "url": "file:///etc/passwd"})
        self.assertFalse(bad_stream["ok"])

    async def test_volume_step_falls_back_to_set_volume_when_unavailable(self) -> None:
        if not worker_mod.PYATV_AVAILABLE:
            self.skipTest("pyatv not installed in this test interpreter")
        events = []
        w = worker_mod.OmaTvMoteWorker(asyncio.get_running_loop(), emit_fn=events.append)
        w.atv = self._make_fake_atv(vol_up_state="Unavailable")
        # Override feature state with actual pyatv FeatureState enum
        w.atv.features.get_feature = lambda fn: SimpleNamespace(
            state=worker_mod.const.FeatureState.Unavailable
            if fn in (worker_mod.const.FeatureName.VolumeUp, worker_mod.const.FeatureName.VolumeDown)
            else worker_mod.const.FeatureState.Available
        )

        resp = await w.dispatch({"id": 12, "cmd": "audio", "op": "volume_up"})
        self.assertTrue(resp["ok"])
        w.atv.audio.set_volume.assert_awaited_once_with(35.0)


    async def test_dmap_keyboard_fallback_sends_cmte_prompt(self) -> None:
        if not worker_mod.PYATV_AVAILABLE:
            self.skipTest("pyatv not installed in this test interpreter")
        w = worker_mod.OmaTvMoteWorker(asyncio.get_running_loop(), emit_fn=lambda _: None)
        dmap_apple_tv = SimpleNamespace(
            daap=object(),
            controlprompt_data=AsyncMock(),
            controlprompt_cmd=AsyncMock(),
        )
        w.atv = SimpleNamespace(
            features=SimpleNamespace(
                all_features=lambda include_unsupported=True: {
                    FakeEnum("TextSet"): SimpleNamespace(state=FakeEnum("Unsupported")),
                    FakeEnum("TextAppend"): SimpleNamespace(state=FakeEnum("Unsupported")),
                }
            ),
            remote_control=SimpleNamespace(apple_tv=dmap_apple_tv),
            keyboard=SimpleNamespace(),
        )

        resp = await w.dispatch({"id": 77, "cmd": "keyboard", "op": "submit", "text": "Office ATV"})
        self.assertTrue(resp["ok"])
        self.assertEqual(resp["data"]["keyboard_transport"], "dacp_experimental")
        dmap_apple_tv.controlprompt_data.assert_awaited_once()
        sent_bytes = dmap_apple_tv.controlprompt_data.await_args.args[0]
        self.assertIn(b"cmte", sent_bytes)
        self.assertIn(b"Office ATV", sent_bytes)
        dmap_apple_tv.controlprompt_cmd.assert_awaited_once_with("select")

    async def test_hap_srp_step1_accepts_pin_without_srptools_typeerror(self) -> None:
        from pyatv.auth.hap_srp import SRPAuthHandler

        handler = SRPAuthHandler()
        handler.initialize()
        handler.step1("1234")
        self.assertIsNotNone(handler._session)

    async def test_airplay_playback_info_403_compat_keeps_session_alive(self) -> None:
        from pyatv import exceptions as atv_exceptions
        from pyatv.protocols.airplay.player import AirPlayPlayer

        class FakeConn:
            def __init__(self) -> None:
                self.transport = object()

            async def get(self, path: str):
                raise atv_exceptions.AuthenticationError("not authenticated")

        fake_conn = FakeConn()
        p = AirPlayPlayer(SimpleNamespace(connection=fake_conn), SimpleNamespace())
        task = asyncio.create_task(p._wait_for_media_to_end())
        await asyncio.sleep(0.05)
        self.assertFalse(task.done(), "Session should stay open instead of aborting on /playback-info 403")
        task.cancel()
        with self.assertRaises(asyncio.CancelledError):
            await task


class TestQmlSafetyAndManifest(unittest.TestCase):
    def test_manifest_is_valid_json_with_expected_id(self) -> None:
        manifest = json.loads((PLUGIN_ROOT / "manifest.json").read_text(encoding="utf-8"))
        self.assertEqual(manifest["id"], "moo.omatvmote")
        self.assertEqual(manifest["kinds"], ["bar-widget", "panel", "service"])

    def test_bar_widget_neutralizes_dynamic_tooltip_markup(self) -> None:
        src = (PLUGIN_ROOT / "BarWidget.qml").read_text(encoding="utf-8")
        self.assertIn("function plain(", src)
        self.assertIn(".replace(/[<>&]/g, \"\")", src)
        self.assertIn("tooltipText: root.computedTooltip", src)

    def test_qml_files_never_use_autotext_for_plain_text_elements(self) -> None:
        for qml_file in PLUGIN_ROOT.rglob("*.qml"):
            content = qml_file.read_text(encoding="utf-8")
            # Every standalone `Text {` block must explicitly set textFormat: Text.PlainText
            for match in re.finditer(r"(?<![A-Za-z])Text\s*\{", content):
                snippet = content[match.start() : match.start() + 300]
                self.assertIn(
                    "textFormat: Text.PlainText",
                    snippet,
                    f"Text block in {qml_file.name} missing textFormat: Text.PlainText",
                )

    def test_i18n_catalog_parses_cleanly(self) -> None:
        catalog = json.loads((PLUGIN_ROOT / "i18n" / "en.json").read_text(encoding="utf-8"))
        self.assertIn("app.title", catalog)
        self.assertIn("tooltip.playing", catalog)

    def test_window_supports_arrow_and_vi_navigation_across_tabs(self) -> None:
        src = (PLUGIN_ROOT / "ui" / "OmaTvMoteWindow.qml").read_text(encoding="utf-8")
        # Root FocusScope and centralized navigation handler
        self.assertIn("id: navRoot", src)
        self.assertIn("function handleNavigationKey(event)", src)
        # Arrow keys + Vi hjkl
        for token in (
            "Qt.Key_Up",
            "Qt.Key_Down",
            "Qt.Key_Left",
            "Qt.Key_Right",
            "Qt.Key_H",
            "Qt.Key_J",
            "Qt.Key_K",
            "Qt.Key_L",
            "Qt.Key_Escape",
            "Qt.Key_Tab",
            "focusPolicy: Qt.NoFocus",
        ):
            self.assertIn(token, src, f"Missing navigation support token: {token}")
        # Every TextField blurs cleanly on Escape back to navRoot
        self.assertGreaterEqual(src.count("Keys.onEscapePressed"), 8)
        # WebcamTuner-style top-level Controls | Config tabs & ConfigPanel
        self.assertIn('objectName: "navigationTabs"', src)
        self.assertIn('objectName: "controlsSubTabs"', src)
        self.assertIn("ConfigPanel {", src)
        self.assertIn("DeviceInfoPanel {", src)
        cfg_src = (PLUGIN_ROOT / "ui" / "ConfigPanel.qml").read_text(encoding="utf-8")
        self.assertIn("Apple ID / Apple Account Association Assistant", cfg_src)
        self.assertIn("Two-Factor Authentication (2FA)", cfg_src)
        self.assertIn("com.apple.TVSettings", cfg_src)
        info_src = (PLUGIN_ROOT / "ui" / "DeviceInfoPanel.qml").read_text(encoding="utf-8")
        self.assertIn("Hardware & Model Specifications", info_src)
        self.assertIn("Serial Number (S/N)", info_src)
        self.assertIn("OS Build Number", info_src)
        about_src = (PLUGIN_ROOT / "ui" / "AboutPanel.qml").read_text(encoding="utf-8")
        self.assertIn("AboutPanel {", src)
        self.assertIn('objectName: "liveTypeBar"', src)
        self.assertIn('objectName: "liveTypeInput"', src)
        self.assertIn('objectName: "copyDeviceSpecsButton"', src)
        self.assertIn('objectName: "companionPairBanner"', src)
        self.assertIn("Siri Remote (1st Gen) · tvOS", src)
        self.assertIn("Siri Remote (2nd Gen) · tvOS", src)
        self.assertIn("Siri Remote (3rd Gen) · tvOS", src)
        self.assertIn("Apple Remote · Gen 2/3 (DMAP)", src)
        self.assertIn('objectName: "copyDeviceInfoJsonButton"', info_src)
        copy_src = (PLUGIN_ROOT / "ui" / "CopyButton.qml").read_text(encoding="utf-8")
        self.assertIn("Quickshell.clipboardText", copy_src)
        self.assertIn("#22c55e", copy_src)
        self.assertIn("PanelToolTip", copy_src)
        self.assertIn("󰄬", copy_src)
        self.assertIn("Repository & Commit Information", about_src)
        self.assertIn("Number of Commits", about_src)
        self.assertIn("Current Commit", about_src)
        self.assertIn("DIL Task ID", about_src)
        self.assertIn("Runtime & Dependencies", about_src)
        self.assertIn("Apple TV Factory Reset Assistant", cfg_src)
        self.assertIn("Reset to Factory Defaults", cfg_src)
        self.assertIn("Forget Pairing", cfg_src)

    def test_collect_about_info_returns_manifest_and_dependencies(self) -> None:
        info = worker_mod.collect_about_info(PLUGIN_ROOT)
        self.assertEqual(info["id"], "moo.omatvmote")
        self.assertEqual(info["author"], "Jason Benjamin Ziegler Sr")
        self.assertEqual(info["dil_task_id"], "DIL-A3731")
        self.assertIn("git", info)
        self.assertGreater(len(info["python_dependencies"]), 0)
        self.assertGreater(len(info["system_dependencies"]), 0)

    def test_service_ipc_and_readme_support_agentic_discovery(self) -> None:
        svc_src = (PLUGIN_ROOT / "Service.qml").read_text(encoding="utf-8")
        for method in (
            "function help(): string",
            "function devices(): string",
            "function deviceInfo(): string",
            "function sendAction(",
            "function typeText(",
            "function submitText(",
            "function clearText(",
            "function launchApp(",
            "function streamFile(",
            "function closeStream(",
            "remoteProfile:",
            "companionPaired:",
        ):
            self.assertIn(method, svc_src)
        readme = (PLUGIN_ROOT / "README.md").read_text(encoding="utf-8")
        self.assertIn("## Agentic Use via the `omarchy` Skill", readme)
        self.assertIn("omarchy-shell moo.omatvmote help", readme)
        self.assertIn("omarchy-shell moo.omatvmote devices", readme)
        self.assertIn("omarchy-shell moo.omatvmote deviceInfo", readme)
        self.assertIn("srptools<2", readme)
        self.assertIn("## Tested Apple TV & AirPlay Models", readme)
        self.assertIn("AppleTV3,2", readme)
        self.assertIn("AppleTV11,1", readme)
        self.assertIn("AppleTV14,1", readme)

        readme_info = worker_mod.collect_readme_info(PLUGIN_ROOT)
        self.assertTrue(readme_info["exists"])
        self.assertGreater(readme_info["lines"], 50)
        kinds = {b["kind"] for b in readme_info["blocks"]}
        self.assertTrue({"h1", "h2", "table", "code", "bullet"}.issubset(kinds))

        win_src = (PLUGIN_ROOT / "ui" / "OmaTvMoteWindow.qml").read_text(encoding="utf-8")
        self.assertIn("ReadmePanel {", win_src)
        self.assertIn("id: keySink", win_src)
        self.assertIn("keySink.forceActiveFocus()", win_src)
        self.assertIn('objectName: "remoteAirPlayBanner"', win_src)
        self.assertIn('objectName: "streamAirPlayPairBanner"', win_src)
        self.assertIn('objectName: "castWindowCard"', win_src)
        self.assertIn('objectName: "castPortalButton"', win_src)
        self.assertIn('objectName: "fwAuthButton"', win_src)
        self.assertIn('objectName: "fwOpenPortButton"', win_src)
        self.assertIn('objectName: "openBrowserPreviewButton"', win_src)
        self.assertIn('objectName: "toggleInlinePreviewButton"', win_src)
        self.assertIn('text: "Preview:"', win_src)
        self.assertIn("InlineCastPreview {", win_src)
        self.assertIn('objectName: "copyErrorButton"', win_src)
        self.assertLess(win_src.index('tab.remote'), win_src.index('tab.stream'))
        self.assertLess(win_src.index('tab.stream'), win_src.index('tab.devices'))
        self.assertLess(win_src.index('tab.devices'), win_src.index('tab.apps'))
        self.assertLess(win_src.index('tab.apps'), win_src.index('tab.info'))
        self.assertTrue((PLUGIN_ROOT / "assets" / "omatvmote.svg").is_file())
        self.assertTrue((PLUGIN_ROOT / "assets" / "moo.omatvmote.desktop").is_file())
        self.assertTrue((PLUGIN_ROOT / "bin" / "install-titlebar-icon").is_file())
        inline_src = (PLUGIN_ROOT / "ui" / "InlineCastPreview.qml").read_text(encoding="utf-8")
        self.assertIn('objectName: "inlineCastPreviewCard"', inline_src)
        self.assertIn("import QtMultimedia", inline_src)
        tb_src = (PLUGIN_ROOT / "ui" / "WindowTitleBar.qml").read_text(encoding="utf-8")
        self.assertIn('objectName: "copyUxStateButton"', tb_src)
        svc_src = (PLUGIN_ROOT / "Service.qml").read_text(encoding="utf-8")
        self.assertIn("function uxState()", svc_src)
        self.assertIn("function toggleInlinePreview()", svc_src)
        self.assertLess(win_src.index("AboutPanel {"), win_src.index("ReadmePanel {"))
        self.assertLess(win_src.index('tab.about'), win_src.index('tab.readme'))

    def test_tvos_airplay_video_compat_patch_and_preview_url(self) -> None:
        mgr = worker_mod.AirPlayCastManager()
        st = mgr.state()
        self.assertIn("preview_url", st)
        self.assertIn("snapshot_url", st)
        self.assertIn("stream_url", st)
        self.assertIn("http_hits", st)
        if worker_mod.PYATV_AVAILABLE:
            from pyatv.protocols.airplay import player as airplay_player
            from pyatv.protocols.airplay.channels import EventChannel
            from pyatv.protocols.raop.protocols import airplayv2

            self.assertTrue(getattr(EventChannel.handle_received, "_omatvmote_patched", False))
            self.assertTrue(getattr(airplayv2.AirPlayV2.play_url, "_omatvmote_patched", False))
            self.assertTrue(getattr(airplay_player.AirPlayPlayer._wait_for_media_to_end, "_omatvmote_patched", False))
            self.assertTrue(getattr(airplay_player.timing_server, "_omatvmote_patched", False))

    def test_ufw_gate_validates_private_lan_subnet_and_port(self) -> None:
        gate_spec = importlib.util.spec_from_file_location(
            "omatvmote_ufw_gate", PLUGIN_ROOT / "bin" / "omatvmote_ufw_gate.py"
        )
        assert gate_spec and gate_spec.loader
        gate = importlib.util.module_from_spec(gate_spec)
        gate_spec.loader.exec_module(gate)

        self.assertEqual(gate.validate_private_subnet("10.0.1.0/24"), "10.0.1.0/24")
        self.assertEqual(gate.validate_private_subnet("192.168.1.0/24"), "192.168.1.0/24")
        self.assertEqual(gate.validate_port("8765"), 8765)
        for bad_net in ("0.0.0.0/0", "8.8.8.0/24", "10.0.0.0/16", "10.0.1.5/24", "10.0.1.0/24; id"):
            with self.assertRaises(ValueError):
                gate.validate_private_subnet(bad_net)
        for bad_port in ("22", "80", "0", "70000", "abc"):
            with self.assertRaises(ValueError):
                gate.validate_port(bad_port)
        fw_state = worker_mod.check_ufw_port_state(8765, "10.0.1.0/24")
        self.assertEqual(fw_state["port"], 8765)
        self.assertIn("port_open", fw_state)

    def test_cast_target_validation_and_source_listing(self) -> None:
        self.assertEqual(worker_mod.validate_cast_target("slurp"), "slurp")
        self.assertEqual(worker_mod.validate_cast_target("portal"), "portal")
        self.assertEqual(worker_mod.validate_cast_target("DP-11"), "DP-11")
        self.assertEqual(worker_mod.validate_cast_target("640x360+1280+350"), "640x360+1280+350")
        for bad in ("", "portal; rm -rf /", "$(id)", "../../etc/passwd", "640x360"):
            with self.assertRaises(ValueError):
                worker_mod.validate_cast_target(bad)
        sources = worker_mod.list_hyprland_cast_sources("10.0.1.67", 8765)
        self.assertEqual(sources["port"], 8765)
        self.assertGreaterEqual(len(sources["sources"]), 1)
        self.assertIn("portal", [s["id"] for s in sources["sources"]])


if __name__ == "__main__":
    unittest.main()
