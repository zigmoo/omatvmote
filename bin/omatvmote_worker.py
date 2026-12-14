#!/usr/bin/env python3
"""OmaTVMote backend worker for pyatv.

Supports two modes:
  1. Interactive NDJSON daemon (default, no args or `--serve`):
     Reads one JSON object per line from stdin, writes one JSON event per line to stdout.
     Maintains a persistent pyatv session for low-latency remote control, live PushUpdater
     events, artwork caching, and interactive two-step pairing.
  2. One-shot CLI (`--once '<json>'`):
     Executes a single command JSON payload and prints the JSON response.
"""

from __future__ import annotations

import argparse
import asyncio
import hashlib
import importlib.metadata
import inspect
import ipaddress
import json
import os
import platform
import plistlib
import re
import shutil
import socket
import subprocess
import sys
import traceback
from pathlib import Path
from typing import Any, Dict, List, Optional
from urllib.parse import urlparse

try:
    import aiohttp
except Exception:  # pragma: no cover
    aiohttp = None  # type: ignore

try:
    import pyatv
    from pyatv import const, interface
    from pyatv.storage.file_storage import FileStorage
    from pyatv.protocols.dmap import tags as dmap_tags
    PYATV_AVAILABLE = True
    PYATV_IMPORT_ERROR = ""
except Exception as exc:  # pragma: no cover - surfaced gracefully when pyatv missing
    pyatv = None  # type: ignore
    const = None  # type: ignore
    interface = None  # type: ignore
    FileStorage = None  # type: ignore
    dmap_tags = None  # type: ignore
    PYATV_AVAILABLE = False
    PYATV_IMPORT_ERROR = str(exc)


def _patch_srptools_compat() -> None:
    """Work around pyatv 0.18.0 passing `private` positionally to srptools>=2.0."""
    try:
        import srptools  # type: ignore

        orig_init = srptools.SRPClientSession.__init__
        params = list(inspect.signature(orig_init).parameters.values())
        if len(params) >= 3 and params[2].name == "private" and params[2].kind == inspect.Parameter.KEYWORD_ONLY:
            def _compat_init(self, srp_context, private="", *args, **kwargs):  # type: ignore[no-untyped-def]
                if "private" not in kwargs and private != "":
                    kwargs["private"] = private
                return orig_init(self, srp_context, *args, **kwargs)

            srptools.SRPClientSession.__init__ = _compat_init  # type: ignore[method-assign]
    except Exception:
        pass


_patch_srptools_compat()


MAX_TEXT_LEN = 2048
DEFAULT_CAST_PORT = 8765

AIRPLAY_RCS_CLIENT_TYPE_UUID = "A6B27562-B43A-4F2D-B75F-82391E250194"
AIRPLAY_COMMAND_HEADERS = {
    "User-Agent": "AirPlay/960.13.1",
    "Content-Type": "application/x-apple-binary-plist",
}


def _patch_airplay_tvos_video_compat() -> None:
    """Modern tvOS (18/26/27+) AirPlay 2 video compatibility shims for pyatv 0.18.0.

    1. Implements the modern AirPlay 2 video play-queue protocol (upstream pyatv#2899):
       PTP video SETUP -> EventChannel -> RECORD -> RTSP GET /info -> RCS SETUP
       (type=130, controlType=1) -> POST /command (insertPlayQueueItem, setProperty,
       setRate) -> feedback, falling back to legacy POST /play on older receivers.
    2. Uses RTSP GET /info (rtsp.info()) first since tvOS 27+ returns HTTP 403 to
       HTTP/1.1 GET /info and GET /playback-info.
    3. Tracks EventChannel playbackState events so playback waits cleanly without
       polling GET /playback-info on RCS sessions.
    4. Pins legacy NTP TimingServer to UDP DEFAULT_CAST_PORT (8765) so host UFW
       doesn't drop clock-sync packets on older receivers.
    """
    if not PYATV_AVAILABLE:
        return
    try:
        from contextlib import asynccontextmanager
        from uuid import uuid4
        from pyatv import exceptions as atv_exceptions
        from pyatv.auth.hap_channel import setup_channel
        from pyatv.protocols.airplay import player as airplay_player
        from pyatv.protocols.airplay.auth import verify_connection
        from pyatv.protocols.airplay.channels import EventChannel
        from pyatv.protocols.airplay.utils import decode_plist_body
        from pyatv.protocols.raop.protocols import TimingServer, airplayv2
        from pyatv.support.http import decode_bplist_from_body

        # 1. Decode bplist events on EventChannel and dispatch to optional listener
        orig_event_handle = EventChannel.handle_received
        if not getattr(orig_event_handle, "_omatvmote_patched", False):
            def _compat_event_handle(self) -> None:  # type: ignore[no-untyped-def]
                listener = getattr(self, "_omatvmote_listener", None)
                if listener is not None and getattr(self, "buffer", b""):
                    buf = bytes(self.buffer)
                    while buf:
                        try:
                            req, _, rest = self.parse_request(buf)
                        except Exception:
                            break
                        if req is None:
                            break
                        buf = rest
                        body = req.body if isinstance(req.body, bytes) else b""
                        if body.startswith(b"bplist00"):
                            try:
                                outer = decode_plist_body(body)
                                if isinstance(outer, dict):
                                    params = outer.get("params")
                                    nested = params.get("data") if isinstance(params, dict) else None
                                    event = decode_plist_body(nested) if isinstance(nested, bytes) else outer
                                    if isinstance(event, dict):
                                        listener(event)
                            except Exception:
                                pass
                return orig_event_handle(self)

            _compat_event_handle._omatvmote_patched = True  # type: ignore[attr-defined]
            EventChannel.handle_received = _compat_event_handle  # type: ignore[method-assign]

        # 2. Modern AirPlayV2 PTP + RCS + POST /command play_url with legacy fallback
        orig_v2_play_url = airplayv2.AirPlayV2.play_url
        orig_v2_teardown = airplayv2.AirPlayV2.teardown
        if not getattr(orig_v2_play_url, "_omatvmote_patched", False):
            def _compat_v2_teardown(self) -> None:  # type: ignore[no-untyped-def]
                ev = getattr(self, "_omatvmote_media_ended", None)
                if ev is not None:
                    ev.set()
                return orig_v2_teardown(self)

            async def _compat_v2_play_url(self, timing_server_port: int, url: str, position: float = 0.0):  # type: ignore[no-untyped-def]
                self._omatvmote_rcs_active = False
                self._omatvmote_rcs_stream_id = None
                self._omatvmote_media_ended = asyncio.Event()
                item_uuid = str(uuid4()).upper()

                if self._verifier is None:
                    self._verifier = await verify_connection(
                        self.context.credentials, self.rtsp.connection
                    )

                local_ip = self.rtsp.connection.local_ip
                peer = {
                    "ID": self.uuid.upper(),
                    "Addresses": [local_ip],
                    "DeviceType": 0,
                    "SupportsClockPortMatchingOverride": True,
                }
                try:
                    setup_resp = await self.rtsp.setup(
                        body={
                            "timingProtocol": "PTP",
                            "timingPeerInfo": peer,
                            "timingPeerList": [peer],
                            "sessionUUID": str(uuid4()).upper(),
                            "sessionCorrelationUUID": self.uuid.upper(),
                            "updateSessionRequest": False,
                            "statsCollectionEnabled": False,
                            "isMultiSelectAirPlay": False,
                            "deviceID": "AA:BB:CC:DD:EE:FF",
                            "macAddress": "AA:BB:CC:DD:EE:FF",
                            "model": "iPhone14,3",
                            "name": "OmaTVMote",
                            "osName": "iPhone OS",
                            "osVersion": "16.5",
                            "osBuildVersion": "20F66",
                            "sourceVersion": "690.7.1",
                        }
                    )
                except atv_exceptions.HttpError:
                    # Older AirPlay 2 receivers without PTP video setup fall back cleanly
                    return await orig_v2_play_url(self, timing_server_port, url, position)

                setup_dict = decode_bplist_from_body(setup_resp) or {}
                event_port = int(setup_dict.get("eventPort") or 0)
                if event_port:
                    retries = 5
                    transport = None
                    protocol = None
                    while transport is None:
                        try:
                            transport, protocol = await setup_channel(
                                EventChannel,
                                self._verifier,
                                self.rtsp.connection.remote_ip,
                                event_port,
                                airplayv2.EVENTS_SALT,
                                airplayv2.EVENTS_READ_INFO,
                                airplayv2.EVENTS_WRITE_INFO,
                            )
                        except ConnectionRefusedError:
                            retries -= 1
                            if retries == 0:
                                raise
                            await asyncio.sleep(0.5)

                    def _on_event(ev: Dict[str, Any]) -> None:
                        if ev.get("type") == "playbackState" and ev.get("name") == "stopped":
                            self._omatvmote_media_ended.set()

                    if protocol is not None:
                        protocol._omatvmote_listener = _on_event  # type: ignore[attr-defined]
                    self.event_channel = transport

                await self.rtsp.record()

                # Read psi via RTSP GET /info (required on tvOS 27+), falling back to HTTP GET /info
                psi = ""
                try:
                    info = await self.rtsp.info()
                    if isinstance(info, dict):
                        psi = str(info.get("psi") or "")
                except Exception:
                    psi = ""
                if not psi:
                    try:
                        raw_info = await self.rtsp.connection.get("/info", allow_error=True)
                        if raw_info.code == 200 and raw_info.body:
                            parsed_info = decode_bplist_from_body(raw_info) or {}
                            psi = str(parsed_info.get("psi") or "")
                    except Exception:
                        psi = ""

                rcs_stream_id: Optional[int] = None
                if psi:
                    try:
                        rcs_resp = await self.rtsp.setup(
                            body={
                                "streams": [
                                    {
                                        "type": 130,
                                        "controlType": 1,
                                        "channelID": f"{psi}-RCS-1",
                                        "clientUUID": str(uuid4()).upper(),
                                        "clientTypeUUID": AIRPLAY_RCS_CLIENT_TYPE_UUID,
                                    }
                                ]
                            }
                        )
                        rcs_dict = decode_bplist_from_body(rcs_resp) or {}
                        streams = rcs_dict.get("streams") or []
                        if streams and isinstance(streams[0], dict):
                            rcs_stream_id = int(streams[0].get("streamID") or 1)
                    except Exception:
                        rcs_stream_id = None

                if rcs_stream_id is not None:
                    self._omatvmote_rcs_stream_id = rcs_stream_id
                    self._omatvmote_rcs_active = True

                    async def _send_cmd(command: Dict[str, Any]) -> Any:
                        headers = dict(AIRPLAY_COMMAND_HEADERS)
                        headers["X-Apple-StreamID"] = str(rcs_stream_id)
                        inner = plistlib.dumps(command, fmt=plistlib.FMT_BINARY)
                        return await self.rtsp.connection.post(
                            "/command",
                            headers=headers,
                            body=plistlib.dumps({"params": {"data": inner}}, fmt=plistlib.FMT_BINARY),
                            allow_error=True,
                        )

                    queue_item = {
                        "uuid": item_uuid,
                        "Content-Location": url,
                        "mediaType": "file",
                        "IsTLSEnabled": url.startswith("https://"),
                        "playbackRestrictions": 0,
                        "referenceRestrictions": 2,
                        "supportsIntegratedTimeline": False,
                        "snapTimeToPausePlayback": False,
                        "clientBundleID": "dev.pyatv",
                        "clientProcName": "pyatv",
                        "playerLoggingID": "P/ATV",
                        "playerItemLoggingID": "I/PYATV.01",
                        "Start-Position": {
                            "flags": 1,
                            "value": int(position),
                            "epoch": 0,
                            "timescale": 1,
                        },
                    }
                    resp = await _send_cmd({"type": "insertPlayQueueItem", "item": queue_item})
                    if resp.code == 200:
                        await _send_cmd(
                            {
                                "type": "setProperty",
                                "property": "isInterestedInDateRange",
                                "value": True,
                                "item": {"uuid": item_uuid},
                            }
                        )
                        await _send_cmd({"type": "setRate", "rate": 1.0})
                        await self.start_feedback()
                    return resp

                # Receiver did not offer an RCS stream: fall back to legacy POST /play on the active session
                legacy_body = {
                    "Content-Location": url,
                    "Start-Position-Seconds": position,
                    "uuid": self.uuid,
                    "streamType": 1,
                    "mediaType": "file",
                    "mightSupportStorePastisKeyRequests": True,
                    "playbackRestrictions": 0,
                    "secureConnectionMs": 22,
                    "volume": 1.0,
                    "infoMs": 122,
                    "connectMs": 18,
                    "authMs": 0,
                    "bonjourMs": 0,
                    "referenceRestrictions": 3,
                    "SenderMACAddress": "AA:BB:CC:DD:EE:FF",
                    "model": "iPhone14,3",
                    "postAuthMs": 0,
                    "clientBundleID": "dev.pyatv.GPU",
                    "clientProcName": "dev.pyatv.GPU",
                    "osBuildVersion": "20G1116",
                    "rate": 1.0,
                }
                resp = await self.rtsp.connection.post(
                    "/play",
                    headers=airplayv2.HEADERS,
                    body=plistlib.dumps(legacy_body, fmt=plistlib.FMT_BINARY),
                    allow_error=True,
                )
                await self.rtsp.exchange("PUT", uri="/setProperty?isInterestedInDateRange", body={"value": True})
                await self.rtsp.exchange("PUT", uri="/setProperty?actionAtItemEnd", body={"value": 0})
                await self.rtsp.exchange("POST", uri="/rate?value=1.000000")
                await self.start_feedback()
                return resp

            _compat_v2_play_url._omatvmote_patched = True  # type: ignore[attr-defined]
            airplayv2.AirPlayV2.play_url = _compat_v2_play_url  # type: ignore[method-assign]
            airplayv2.AirPlayV2.teardown = _compat_v2_teardown  # type: ignore[method-assign]

        # 3. Wait for EventChannel media-end on RCS sessions (never poll /playback-info)
        orig_wait = airplay_player.AirPlayPlayer._wait_for_media_to_end
        if not getattr(orig_wait, "_omatvmote_patched", False):
            async def _compat_wait_for_media_to_end(self) -> None:  # type: ignore[no-untyped-def]
                sp = getattr(self, "stream_protocol", None)
                if getattr(sp, "_omatvmote_rcs_active", False):
                    ended_ev = getattr(sp, "_omatvmote_media_ended", None)
                    conn = getattr(getattr(self, "rtsp", None), "connection", None)
                    while True:
                        if ended_ev is not None and ended_ev.is_set():
                            return
                        if conn is not None and getattr(conn, "transport", None) is None:
                            return
                        if ended_ev is not None:
                            try:
                                await asyncio.wait_for(ended_ev.wait(), timeout=1.0)
                                return
                            except asyncio.TimeoutError:
                                continue
                        await asyncio.sleep(1.0)
                try:
                    await orig_wait(self)
                    return
                except atv_exceptions.AuthenticationError:
                    conn = getattr(getattr(self, "rtsp", None), "connection", None)
                    while True:
                        if conn is not None and getattr(conn, "transport", None) is None:
                            break
                        await asyncio.sleep(1.0)

            _compat_wait_for_media_to_end._omatvmote_patched = True  # type: ignore[attr-defined]
            airplay_player.AirPlayPlayer._wait_for_media_to_end = _compat_wait_for_media_to_end  # type: ignore[method-assign]

        # 4. Pin legacy NTP TimingServer to UDP DEFAULT_CAST_PORT (8765)
        if not getattr(airplay_player.timing_server, "_omatvmote_patched", False):
            @asynccontextmanager
            async def _fixed_port_timing_server(rtsp):  # type: ignore[no-untyped-def]
                loop = asyncio.get_running_loop()
                local_ip = rtsp.connection.local_ip
                try:
                    _, server = await loop.create_datagram_endpoint(
                        TimingServer, local_addr=(local_ip, DEFAULT_CAST_PORT)
                    )
                except OSError:
                    _, server = await loop.create_datagram_endpoint(
                        TimingServer, local_addr=(local_ip, 0)
                    )
                try:
                    yield server
                finally:
                    server.close()

            _fixed_port_timing_server._omatvmote_patched = True  # type: ignore[attr-defined]
            airplay_player.timing_server = _fixed_port_timing_server  # type: ignore[assignment]
    except Exception:
        pass


_patch_airplay_tvos_video_compat()


def validate_cast_target(target: str) -> str:
    """Validate a gpu-screen-recorder -w target: 'slurp', 'portal', monitor name, or WxH+X+Y region."""
    cleaned = sanitize_text(target, 96).strip()
    if cleaned in ("portal", "slurp"):
        return cleaned
    if re.match(r"^\d{2,5}x\d{2,5}\+-?\d{1,5}\+-?\d{1,5}$", cleaned):
        return cleaned
    if re.match(r"^[A-Za-z][A-Za-z0-9._-]{0,31}$", cleaned):
        return cleaned
    raise ValueError(f"Invalid cast target: {cleaned!r}")


def detect_local_lan_ip(target_ip: str = "10.0.1.1") -> str:
    """Determine the local LAN IPv4 address used to reach the Apple TV."""
    probe_host = validate_host(target_ip) or "10.0.1.1"
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.connect((probe_host, 7000))
        ip = sock.getsockname()[0]
        if ip and not ip.startswith("127."):
            return ip
    except Exception:
        pass
    finally:
        sock.close()
    return "127.0.0.1"


def resolve_hls_dir() -> Path:
    """Use DIL_TEMP_ROOT or XDG cache for temporary AirPlay HLS segments (never /tmp)."""
    dil_temp = os.environ.get("DIL_TEMP_ROOT", "").strip()
    if dil_temp:
        base = Path(dil_temp) / "omatvmote" / "hls"
    else:
        xdg_cache = os.environ.get("XDG_CACHE_HOME", "").strip()
        base = (Path(xdg_cache) if xdg_cache else Path.home() / ".cache") / "omatvmote" / "hls"
    base.mkdir(parents=True, exist_ok=True)
    return base


def _even_dim(val: int) -> int:
    return max(64, int(val) & ~1)


def _collect_visible_hyprland_boxes() -> str:
    """Build slurp stdin predefined boxes (`x,y WxH label`) for all visible Hyprland tiles & floating windows."""
    hyprctl_bin = shutil.which("hyprctl")
    if not hyprctl_bin:
        return ""
    active_ws: set[int] = set()
    mon_names: Dict[int, str] = {}
    try:
        mons = json.loads(
            subprocess.check_output([hyprctl_bin, "monitors", "-j"], timeout=2, stderr=subprocess.DEVNULL).decode("utf-8", errors="replace")
        )
        if isinstance(mons, list):
            for m in mons:
                if not isinstance(m, dict):
                    continue
                if m.get("id") is not None and m.get("name"):
                    mon_names[int(m["id"])] = sanitize_text(m["name"], 32)
                aw = m.get("activeWorkspace")
                if isinstance(aw, dict) and aw.get("id") is not None:
                    active_ws.add(int(aw["id"]))
    except Exception:
        pass

    lines: List[str] = []
    try:
        clients = json.loads(
            subprocess.check_output([hyprctl_bin, "clients", "-j"], timeout=2, stderr=subprocess.DEVNULL).decode("utf-8", errors="replace")
        )
        if isinstance(clients, list):
            for c in clients:
                if not isinstance(c, dict) or not c.get("mapped", True) or c.get("hidden", False):
                    continue
                ws = c.get("workspace") or {}
                ws_id = ws.get("id") if isinstance(ws, dict) else None
                ws_name = sanitize_text(ws.get("name") if isinstance(ws, dict) else "", 16)
                if active_ws and ws_id is not None and int(ws_id) not in active_ws:
                    continue
                title = sanitize_text(c.get("title") or "", 64).replace("\n", " ").replace("\t", " ").replace("|", "/").strip()
                cls = sanitize_text(c.get("class") or "", 40).replace("\n", " ").replace("\t", " ").replace("|", "/").strip()
                if title == "OmaTVMote" or cls.lower() == "omatvmote":
                    continue
                at = c.get("at") or []
                size = c.get("size") or []
                if len(at) != 2 or len(size) != 2:
                    continue
                x, y = int(at[0]), int(at[1])
                w, h = int(size[0]), int(size[1])
                if w < 64 or h < 64:
                    continue
                win_type = "Floating" if c.get("floating", False) else "Tile"
                mon_name = mon_names.get(int(c.get("monitor")), "") if c.get("monitor") is not None else ""
                lbl = f"{win_type}|{cls}|{title or cls}|{mon_name}|{ws_name}"
                lines.append(f"{x},{y} {w}x{h} {lbl}")
    except Exception:
        pass
    return "\n".join(lines) + ("\n" if lines else "")


def list_hyprland_cast_sources(target_ip: str = "", port: int = DEFAULT_CAST_PORT) -> Dict[str, Any]:
    """Enumerate Portal, Hyprland monitors, and open Hyprland windows for AirPlay casting."""
    gsr_bin = shutil.which("gpu-screen-recorder") or ""
    ffmpeg_bin = shutil.which("ffmpeg") or ""
    slurp_bin = shutil.which("slurp") or ""
    hyprctl_bin = shutil.which("hyprctl") or ""
    lan_ip = detect_local_lan_ip(target_ip or "10.0.1.1")
    sources: List[Dict[str, Any]] = []
    if slurp_bin:
        sources.append({
            "id": "slurp",
            "kind": "region",
            "source_type": "Window / Region",
            "source_name": "Click Window / Drag Region",
            "app_class": "slurp",
            "monitor": "",
            "workspace": "",
            "resolution": "Interactive",
            "target": "slurp",
            "label": "Window / Region · Click any tile/window or drag a box",
            "detail": "Direct GPU KMS capture — highlights every Hyprland tile & floating window (incl. WebcamTuner).",
        })
    sources.append({
        "id": "portal",
        "kind": "portal",
        "source_type": "Portal",
        "source_name": "Hyprland Portal Window",
        "app_class": "xdg-desktop-portal",
        "monitor": "",
        "workspace": "",
        "resolution": "Dynamic",
        "target": "portal",
        "label": "Portal · Pick Hyprland Window (follows window)",
        "detail": "Opens Hyprland's native portal picker; tracks the window even if moved or covered.",
    })

    mon_names: Dict[int, str] = {}
    if hyprctl_bin:
        try:
            mon_out = subprocess.check_output(
                [hyprctl_bin, "monitors", "-j"], timeout=2, stderr=subprocess.DEVNULL
            ).decode("utf-8", errors="replace")
            monitors = json.loads(mon_out)
            if isinstance(monitors, list):
                for m in monitors:
                    if not isinstance(m, dict):
                        continue
                    name = sanitize_text(m.get("name") or "", 32).strip()
                    if not name or not re.match(r"^[A-Za-z][A-Za-z0-9._-]{0,31}$", name):
                        continue
                    if m.get("id") is not None:
                        mon_names[int(m["id"])] = name
                    w = int(m.get("width") or 0)
                    h = int(m.get("height") or 0)
                    scale = float(m.get("scale") or 1.0) or 1.0
                    lw = int(round(w / scale))
                    lh = int(round(h / scale))
                    res_str = f"{lw}×{lh}"
                    sources.append({
                        "id": f"monitor:{name}",
                        "kind": "monitor",
                        "source_type": "Monitor",
                        "source_name": name,
                        "app_class": "display",
                        "monitor": name,
                        "workspace": "",
                        "resolution": res_str,
                        "target": name,
                        "label": f"Monitor · {name} · {res_str} ({w}×{h} @ {scale:.2g}x)",
                        "detail": f"Full display {name} · logical {res_str} · native {w}×{h} @ {scale:.2g}x",
                    })
        except Exception:
            pass

        try:
            cli_out = subprocess.check_output(
                [hyprctl_bin, "clients", "-j"], timeout=2, stderr=subprocess.DEVNULL
            ).decode("utf-8", errors="replace")
            clients = json.loads(cli_out)
            if isinstance(clients, list):
                for c in clients:
                    if not isinstance(c, dict) or not c.get("mapped", True) or c.get("hidden", False):
                        continue
                    title = sanitize_text(c.get("title") or "", 80).strip()
                    cls = sanitize_text(c.get("class") or "", 48).strip()
                    if title == "OmaTVMote" or cls.lower() == "omatvmote":
                        continue
                    at = c.get("at") or []
                    size = c.get("size") or []
                    if len(at) != 2 or len(size) != 2:
                        continue
                    x, y = int(at[0]), int(at[1])
                    w, h = _even_dim(int(size[0])), _even_dim(int(size[1]))
                    if w < 120 or h < 120:
                        continue
                    ws = c.get("workspace") or {}
                    ws_name = sanitize_text(ws.get("name") if isinstance(ws, dict) else "", 24)
                    addr = sanitize_text(c.get("address") or "", 32)
                    win_type = "Floating" if c.get("floating", False) else "Tile"
                    mon_name = mon_names.get(int(c.get("monitor")), "") if c.get("monitor") is not None else ""
                    region = f"{w}x{h}+{x}+{y}"
                    res_str = f"{w}×{h}"
                    short_title = title if len(title) <= 38 else (title[:35] + "...")
                    mon_part = f" · {mon_name}" if mon_name else ""
                    ws_part = f" · WS {ws_name}" if ws_name else ""
                    label = f"{win_type} · {short_title or cls or region} · {res_str}{mon_part}{ws_part}"
                    sources.append({
                        "id": f"window:{addr or region}",
                        "kind": "window",
                        "source_type": win_type,
                        "source_name": title or cls or region,
                        "title": title,
                        "app_class": cls,
                        "monitor": mon_name,
                        "workspace": ws_name,
                        "resolution": res_str,
                        "target": region,
                        "label": label,
                        "detail": f"{win_type} · {cls or 'window'} · {res_str}{mon_part}{ws_part} · {region}",
                    })
        except Exception:
            pass

    subnet = ".".join(lan_ip.split(".")[:3]) + ".0/24" if lan_ip.count(".") == 3 else "10.0.1.0/24"
    fw_info = check_ufw_port_state(port=int(port), subnet=subnet)
    return {
        "sources": sources,
        "lan_ip": lan_ip,
        "subnet": subnet,
        "port": int(port),
        "ufw_command": f"sudo ufw allow from {subnet} to any port {int(port)}",
        "firewall": fw_info,
        "gsr_available": bool(gsr_bin),
        "ffmpeg_available": bool(ffmpeg_bin),
        "slurp_available": bool(slurp_bin),
        "aiohttp_available": aiohttp is not None,
    }


def check_ufw_port_state(port: int = DEFAULT_CAST_PORT, subnet: str = "10.0.1.0/24") -> Dict[str, Any]:
    """Read-only check of whether UFW is active and TCP port is already allowed."""
    ufw_active = False
    try:
        st = subprocess.run(
            ["systemctl", "is-active", "ufw"],
            capture_output=True,
            text=True,
            timeout=1.5,
            check=False,
        )
        ufw_active = st.stdout.strip() == "active"
    except Exception:
        ufw_active = False

    tcp_open = False
    udp_open = False
    rules_path = Path("/etc/ufw/user.rules")
    try:
        if rules_path.is_file():
            content = rules_path.read_text(encoding="utf-8", errors="ignore")
            pat_tcp = re.compile(rf"-p\s+tcp\s+--dport\s+{int(port)}\b.*-j\s+ACCEPT")
            pat_udp = re.compile(rf"-p\s+udp\s+--dport\s+{int(port)}\b.*-j\s+ACCEPT")
            for line in content.splitlines():
                if pat_tcp.search(line):
                    tcp_open = True
                if pat_udp.search(line):
                    udp_open = True
    except Exception:
        pass

    return {
        "ufw_active": ufw_active,
        "port": int(port),
        "subnet": subnet,
        "tcp_open": tcp_open or (not ufw_active),
        "udp_open": udp_open or (not ufw_active),
        "port_open": (tcp_open and udp_open) or (not ufw_active),
        "pkexec_available": bool(shutil.which("pkexec")),
        "ufw_available": bool(shutil.which("ufw")),
    }


class UfwAuthGateManager:
    """Two-step polkit gate: Step 1 authorizes via pkexec (fingerprint/password); Step 2 applies ufw allow."""

    def __init__(self) -> None:
        self._proc: Any = None
        self.authorized: bool = False
        self.subnet: str = ""
        self.port: int = DEFAULT_CAST_PORT
        self._gate_script: Path = (Path(__file__).resolve().parent / "omatvmote_ufw_gate.py").resolve()

    def is_alive(self) -> bool:
        alive = bool(self.authorized and self._proc is not None and self._proc.returncode is None)
        if self.authorized and not alive:
            self.authorized = False
            self._proc = None
        return alive

    def state(self, lan_ip: str = "", port: int = DEFAULT_CAST_PORT) -> Dict[str, Any]:
        subnet = ".".join(lan_ip.split(".")[:3]) + ".0/24" if lan_ip.count(".") == 3 else (self.subnet or "10.0.1.0/24")
        info = check_ufw_port_state(port=port, subnet=subnet)
        info["authorized"] = self.is_alive()
        return info

    async def authorize(self, *, subnet: str, port: int = DEFAULT_CAST_PORT) -> Dict[str, Any]:
        await self.cancel()
        pkexec_bin = shutil.which("pkexec")
        if not pkexec_bin:
            raise RuntimeError("pkexec is not installed")
        if not self._gate_script.is_file():
            raise RuntimeError(f"Missing UFW gate helper: {self._gate_script}")
        # Validate private /24 subnet & port before invoking pkexec
        net = ipaddress.IPv4Network(subnet.strip(), strict=True)
        if net.prefixlen != 24 or not net.is_private:
            raise ValueError(f"Only private /24 LAN subnets are allowed: {subnet!r}")
        port = max(1024, min(65535, int(port)))

        cmd = ["/usr/bin/python3", str(self._gate_script), str(net), str(port)]
        omarchy_shell = shutil.which("omarchy-shell")
        if omarchy_shell:
            try:
                expect_proc = await asyncio.create_subprocess_exec(
                    omarchy_shell,
                    "-q",
                    "omarchy.polkit",
                    "expect",
                    " ".join(cmd),
                    f"OmaTVMote: authorize opening LAN TCP port {port} for AirPlay casting",
                    stdin=asyncio.subprocess.DEVNULL,
                    stdout=asyncio.subprocess.DEVNULL,
                    stderr=asyncio.subprocess.DEVNULL,
                )
                await asyncio.wait_for(expect_proc.wait(), timeout=2.0)
            except Exception:
                pass

        proc = await asyncio.create_subprocess_exec(
            pkexec_bin,
            *cmd,
            stdin=asyncio.subprocess.PIPE,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
        )
        try:
            raw_line = await asyncio.wait_for(proc.stdout.readline(), timeout=65.0)
        except asyncio.TimeoutError:
            try:
                proc.kill()
            except Exception:
                pass
            raise RuntimeError("Authentication timed out")

        line = raw_line.decode("utf-8", errors="replace").strip()
        if line != "AUTHORIZED":
            err_bytes = b""
            try:
                err_bytes = await asyncio.wait_for(proc.stderr.read(), timeout=2.0)
            except Exception:
                pass
            await proc.wait()
            err_msg = err_bytes.decode("utf-8", errors="replace").strip()
            raise RuntimeError(err_msg or "Authentication was cancelled or denied")

        self._proc = proc
        self.authorized = True
        self.subnet = str(net)
        self.port = port
        info = check_ufw_port_state(port=port, subnet=str(net))
        info["authorized"] = True
        return info

    async def apply_open(self) -> Dict[str, Any]:
        if not self.is_alive() or self._proc is None or self._proc.stdin is None:
            raise RuntimeError("Authorization expired — click Authorize first")
        proc = self._proc
        subnet = self.subnet
        port = self.port
        self._proc = None
        self.authorized = False
        try:
            proc.stdin.write(b"APPLY\n")
            await proc.stdin.drain()
            proc.stdin.close()
        except Exception as exc:
            try:
                proc.kill()
            except Exception:
                pass
            raise RuntimeError(f"Failed to send command to authorized gate: {exc}") from exc

        try:
            out_bytes, err_bytes = await asyncio.wait_for(proc.communicate(), timeout=15.0)
        except asyncio.TimeoutError:
            proc.kill()
            raise RuntimeError("Timed out applying UFW firewall rule")

        out_str = out_bytes.decode("utf-8", errors="replace").strip()
        err_str = err_bytes.decode("utf-8", errors="replace").strip()
        if proc.returncode != 0 or "APPLIED" not in out_str:
            raise RuntimeError(err_str or out_str or f"UFW rule failed (exit {proc.returncode})")

        info = check_ufw_port_state(port=port, subnet=subnet)
        info["authorized"] = False
        info["applied"] = True
        return info

    async def cancel(self) -> Dict[str, Any]:
        proc = self._proc
        self._proc = None
        self.authorized = False
        if proc is not None and proc.returncode is None:
            try:
                if proc.stdin is not None:
                    proc.stdin.write(b"CANCEL\n")
                    await proc.stdin.drain()
                    proc.stdin.close()
            except Exception:
                pass
            try:
                await asyncio.wait_for(proc.wait(), timeout=2.0)
            except Exception:
                try:
                    proc.kill()
                except Exception:
                    pass
        return check_ufw_port_state(port=self.port, subnet=self.subnet or "10.0.1.0/24")


class AirPlayCastManager:
    """Captures a Hyprland window/monitor via gpu-screen-recorder -> ffmpeg HLS and serves it over HTTP."""

    def __init__(self) -> None:
        self.active: bool = False
        self.target: str = ""
        self.label: str = ""
        self.source_type: str = ""
        self.source_name: str = ""
        self.app_class: str = ""
        self.monitor: str = ""
        self.workspace: str = ""
        self.resolution: str = ""
        self.fps: int = 30
        self.audio: bool = False
        self.port: int = DEFAULT_CAST_PORT
        self.stream_url: str = ""
        self.preview_url: str = ""
        self.snapshot_url: str = ""
        self.hls_dir: Path = resolve_hls_dir()
        self._gsr_proc: Any = None
        self._ffmpeg_proc: Any = None
        self._runner: Any = None
        self._site: Any = None
        self._gsr_err_lines: List[str] = []
        self._http_hits: List[str] = []
        self._stderr_task: Optional[asyncio.Task[Any]] = None

    def state(self) -> Dict[str, Any]:
        alive = bool(
            self.active
            and self._gsr_proc is not None
            and self._gsr_proc.returncode is None
            and self._ffmpeg_proc is not None
            and self._ffmpeg_proc.returncode is None
        )
        if self.active and not alive:
            self.active = False
        return {
            "active": alive,
            "target": self.target if alive else "",
            "label": self.label if alive else "",
            "source_type": self.source_type if alive else "",
            "source_name": self.source_name if alive else "",
            "app_class": self.app_class if alive else "",
            "monitor": self.monitor if alive else "",
            "workspace": self.workspace if alive else "",
            "resolution": self.resolution if alive else "",
            "fps": self.fps,
            "audio": self.audio,
            "codec": "H.264 HLS",
            "port": self.port,
            "stream_url": self.stream_url if alive else "",
            "preview_url": self.preview_url if alive else "",
            "snapshot_url": self.snapshot_url if alive else "",
            "http_hits": list(self._http_hits[-10:]) if alive else [],
        }

    def _clean_hls_dir(self) -> None:
        self.hls_dir.mkdir(parents=True, exist_ok=True)
        for p in self.hls_dir.iterdir():
            try:
                if p.is_file():
                    p.unlink()
            except Exception:
                pass

    async def _start_http_server(self, port: int) -> int:
        if aiohttp is None:
            raise RuntimeError("aiohttp is required to serve the local AirPlay HLS stream")
        from aiohttp import web

        hls_dir = self.hls_dir

        async def handle_preview(request: Any) -> Any:
            import html as _html

            title_text = _html.escape(self.source_name or self.label or "Live AirPlay Cast")
            type_text = _html.escape(self.source_type or "Live")
            meta_parts = [p for p in [
                self.resolution,
                f"{self.fps} fps",
                "Audio ON" if self.audio else "Audio OFF",
                self.monitor,
                f"WS {self.workspace}" if self.workspace else "",
            ] if p]
            meta_text = _html.escape(" · ".join(meta_parts))
            page = (
                "<!doctype html><html><head><meta charset='utf-8'>"
                f"<title>OmaTVMote Preview · {title_text}</title>"
                "<style>"
                "*{box-sizing:border-box}"
                "body{margin:0;background:#0e1015;color:#e5e7eb;font-family:system-ui,-apple-system,sans-serif;"
                "display:flex;flex-direction:column;height:100vh;padding:14px;gap:10px}"
                ".hdr{display:flex;align-items:center;justify-content:space-between;gap:10px;padding:8px 12px;"
                "background:#171b24;border:1px solid #2b3242;border-radius:8px;font-size:12px}"
                ".badge{background:rgba(34,197,94,.18);color:#22c55e;border:1px solid #22c55e;border-radius:4px;"
                "padding:2px 7px;font-weight:700;font-size:10px;text-transform:uppercase}"
                ".title{font-weight:600;color:#f3f4f6}.meta{color:#9ca3af;margin-left:auto}"
                ".stage{flex:1;min-height:0;display:flex;align-items:center;justify-content:center;background:#000;"
                "border:1px solid #2b3242;border-radius:8px;overflow:hidden}"
                "video{width:100%;height:100%;object-fit:contain;background:#000}"
                ".ftr{display:flex;align-items:center;justify-content:space-between;font-size:11px;color:#9ca3af}"
                "#st{color:#93c5aa}"
                "</style>"
                "<script src='https://cdn.jsdelivr.net/npm/hls.js@1/dist/hls.min.js'></script></head><body>"
                f"<div class='hdr'><span class='badge'>{type_text}</span>"
                f"<span class='title'>{title_text}</span>"
                f"<span class='meta'>{meta_text}</span></div>"
                "<div class='stage'><video id='v' controls autoplay muted playsinline></video></div>"
                "<div class='ftr'><span id='st'>Connecting to /stream.m3u8…</span>"
                "<span>Chromium HLS Preview · OmaTVMote</span></div>"
                "<script>"
                "const v=document.getElementById('v'),st=document.getElementById('st'),u='/stream.m3u8';"
                "if(window.Hls&&Hls.isSupported()){"
                "  const h=new Hls({lowLatencyMode:true,liveSyncDuration:0.6,liveMaxLatencyDuration:1.8,maxBufferLength:3,backBufferLength:2});"
                "  h.loadSource(u);h.attachMedia(v);"
                "  h.on(Hls.Events.MANIFEST_PARSED,()=>{st.textContent='Live HLS playing (muted by browser autoplay — unmute in controls)';v.play().catch(()=>{});});"
                "  h.on(Hls.Events.ERROR,(_,d)=>{if(d.fatal){st.textContent='Recovering stream ('+d.type+')…';"
                "    if(d.type===Hls.ErrorTypes.NETWORK_ERROR)setTimeout(()=>h.startLoad(),1000);"
                "    else if(d.type===Hls.ErrorTypes.MEDIA_ERROR)h.recoverMediaError();}});"
                "}else if(v.canPlayType('application/vnd.apple.mpegurl')){"
                "  v.src=u;st.textContent='Native HLS playing';v.play().catch(()=>{});"
                "}else{"
                "  st.textContent='hls.js unavailable (offline?) — play /stream.m3u8 in mpv or vlc';"
                "}"
                "</script></body></html>"
            )
            return web.Response(text=page, content_type="text/html")

        async def handle_hls(request: Any) -> Any:
            fname = Path(request.match_info.get("name", "")).name
            peer = request.remote or "?"
            if not re.match(r"^[A-Za-z0-9._-]{1,64}\.(m3u8|ts)$", fname):
                return web.Response(status=404, text="Not found")
            fpath = hls_dir / fname
            if not fpath.is_file():
                self._http_hits.append(f"{peer} {request.method} /{fname} -> 404")
                if len(self._http_hits) > 30:
                    self._http_hits = self._http_hits[-30:]
                return web.Response(status=404, text="Not ready")
            self._http_hits.append(f"{peer} {request.method} /{fname} -> 200")
            if len(self._http_hits) > 30:
                self._http_hits = self._http_hits[-30:]
            if fname.endswith(".m3u8"):
                # Ensure RFC 8216 compliance for sub-second segments (TARGETDURATION >= 1)
                # and hint Apple AVPlayer to join right at the live edge (-0.5s).
                raw_m3u8 = fpath.read_text(encoding="utf-8", errors="ignore")
                raw_m3u8 = re.sub(r"^#EXT-X-TARGETDURATION:0\s*$", "#EXT-X-TARGETDURATION:1", raw_m3u8, flags=re.MULTILINE)
                if "#EXT-X-START:" not in raw_m3u8 and "#EXT-X-MEDIA-SEQUENCE:" in raw_m3u8:
                    raw_m3u8 = raw_m3u8.replace(
                        "#EXT-X-MEDIA-SEQUENCE:",
                        "#EXT-X-START:TIME-OFFSET=-0.5,PRECISE=YES\n#EXT-X-MEDIA-SEQUENCE:",
                        1,
                    )
                return web.Response(
                    text=raw_m3u8,
                    headers={
                        "Content-Type": "application/vnd.apple.mpegurl",
                        "Cache-Control": "no-cache, no-store, must-revalidate",
                        "Access-Control-Allow-Origin": "*",
                    },
                )
            return web.FileResponse(
                path=fpath,
                headers={
                    "Content-Type": "video/MP2T",
                    "Cache-Control": "no-cache, no-store, must-revalidate",
                    "Access-Control-Allow-Origin": "*",
                },
            )

        async def handle_snapshot(request: Any) -> Any:
            ffmpeg_bin = shutil.which("ffmpeg")
            if not ffmpeg_bin:
                return web.Response(status=503, text="ffmpeg unavailable")
            ts_files = sorted(
                (p for p in hls_dir.glob("*.ts") if p.is_file() and p.stat().st_size > 1024),
                key=lambda p: p.stat().st_mtime,
            )
            if not ts_files:
                return web.Response(status=404, text="No segments ready yet")
            latest_ts = ts_files[-1]
            proc = await asyncio.create_subprocess_exec(
                ffmpeg_bin,
                "-hide_banner",
                "-loglevel",
                "error",
                "-i",
                str(latest_ts),
                "-frames:v",
                "1",
                "-vf",
                "scale='min(960,iw)':-2",
                "-q:v",
                "4",
                "-f",
                "image2",
                "pipe:1",
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.DEVNULL,
            )
            try:
                jpg_bytes, _ = await asyncio.wait_for(proc.communicate(), timeout=3.0)
            except asyncio.TimeoutError:
                proc.kill()
                return web.Response(status=504, text="Snapshot timed out")
            if proc.returncode != 0 or not jpg_bytes:
                return web.Response(status=502, text="Snapshot decode failed")
            return web.Response(
                body=jpg_bytes,
                content_type="image/jpeg",
                headers={
                    "Cache-Control": "no-cache, no-store, must-revalidate",
                    "Access-Control-Allow-Origin": "*",
                },
            )

        app = web.Application()
        app.router.add_get("/", handle_preview)
        app.router.add_get("/preview", handle_preview)
        app.router.add_get("/snapshot.jpg", handle_snapshot)
        app.router.add_get("/{name}", handle_hls)
        runner = web.AppRunner(app, access_log=None)
        await runner.setup()
        site = web.TCPSite(runner, host="0.0.0.0", port=port, reuse_address=True)
        await site.start()
        self._runner = runner
        self._site = site
        return port

    async def _drain_stderr(self, stream: Any) -> None:
        try:
            while stream is not None:
                raw = await stream.readline()
                if not raw:
                    break
                line = raw.decode("utf-8", errors="replace").strip()
                if line:
                    self._gsr_err_lines.append(line)
                    if len(self._gsr_err_lines) > 20:
                        self._gsr_err_lines = self._gsr_err_lines[-20:]
        except Exception:
            pass

    async def start(
        self,
        *,
        target: str,
        label: str,
        atv_address: str,
        fps: int = 30,
        audio: bool = False,
        port: int = DEFAULT_CAST_PORT,
        source_meta: Optional[Dict[str, Any]] = None,
    ) -> Dict[str, Any]:
        gsr_bin = shutil.which("gpu-screen-recorder")
        ffmpeg_bin = shutil.which("ffmpeg")
        if not gsr_bin:
            raise RuntimeError("gpu-screen-recorder is not installed")
        if not ffmpeg_bin:
            raise RuntimeError("ffmpeg is not installed")

        valid_target = validate_cast_target(target)
        fps = 24 if fps <= 24 else (60 if fps >= 60 else 30)
        port = max(1024, min(65535, int(port or DEFAULT_CAST_PORT)))
        meta = dict(source_meta or {})
        src_type = sanitize_text(meta.get("source_type") or "", 32)
        src_name = sanitize_text(meta.get("source_name") or "", 96)
        src_class = sanitize_text(meta.get("app_class") or "", 48)
        src_mon = sanitize_text(meta.get("monitor") or "", 32)
        src_ws = sanitize_text(meta.get("workspace") or "", 24)
        src_res = sanitize_text(meta.get("resolution") or "", 32)

        # Interactive click-window / drag-region picker via slurp with Hyprland window/tile boxes
        if valid_target == "slurp":
            slurp_bin = shutil.which("slurp")
            if not slurp_bin:
                raise RuntimeError("slurp is not installed")
            boxes_stdin = _collect_visible_hyprland_boxes().encode("utf-8")
            slurp_proc = await asyncio.create_subprocess_exec(
                slurp_bin,
                "-d",
                "-B",
                "93c5aa22",
                "-c",
                "93c5aaff",
                "-w",
                "2",
                "-f",
                "%wx%h+%x+%y\t%l",
                stdin=asyncio.subprocess.PIPE,
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.PIPE,
            )
            try:
                s_out, s_err = await asyncio.wait_for(slurp_proc.communicate(input=boxes_stdin), timeout=60.0)
            except asyncio.TimeoutError:
                slurp_proc.kill()
                raise RuntimeError("Window/region selection timed out")
            if slurp_proc.returncode != 0:
                raise RuntimeError("Window/region selection cancelled")
            raw_line = s_out.decode("utf-8", errors="replace").strip()
            parts = raw_line.split("\t", 1)
            raw_region = parts[0].strip()
            picked_meta = parts[1].strip() if len(parts) > 1 and parts[1].strip() else ""
            m_reg = re.match(r"^(\d+)x(\d+)\+(-?\d+)\+(-?\d+)$", raw_region)
            if not m_reg:
                raise RuntimeError(f"Invalid selection: {raw_region!r}")
            rw = _even_dim(int(m_reg.group(1)))
            rh = _even_dim(int(m_reg.group(2)))
            rx = int(m_reg.group(3))
            ry = int(m_reg.group(4))
            valid_target = f"{rw}x{rh}+{rx}+{ry}"
            src_res = f"{rw}×{rh}"
            if picked_meta and "|" in picked_meta:
                mp = picked_meta.split("|")
                src_type = sanitize_text(mp[0] if len(mp) > 0 else "Window", 32)
                src_class = sanitize_text(mp[1] if len(mp) > 1 else "", 48)
                src_name = sanitize_text(mp[2] if len(mp) > 2 else "", 96) or src_class or valid_target
                src_mon = sanitize_text(mp[3] if len(mp) > 3 else "", 32)
                src_ws = sanitize_text(mp[4] if len(mp) > 4 else "", 24)
                label = f"{src_type} · {src_name} · {src_res}"
            else:
                src_type = "Custom Region"
                src_name = picked_meta or f"Region {valid_target}"
                label = f"{src_type} · {src_res} ({valid_target})"
        else:
            if not src_type:
                if valid_target == "portal":
                    src_type = "Portal"
                elif re.match(r"^\d+x\d+\+", valid_target):
                    src_type = "Window"
                else:
                    src_type = "Monitor"
            if not src_name:
                src_name = sanitize_text(label or valid_target, 96)
            if not src_res:
                m_dim = re.match(r"^(\d+)x(\d+)\+", valid_target)
                if m_dim:
                    src_res = f"{m_dim.group(1)}×{m_dim.group(2)}"

        await self.stop()
        self._clean_hls_dir()
        self._gsr_err_lines = []
        self._http_hits = []

        lan_ip = detect_local_lan_ip(atv_address)
        if lan_ip.startswith("127."):
            raise RuntimeError(f"Could not determine a LAN IP reachable from {atv_address}")

        await self._start_http_server(port)

        r_fd, w_fd = os.pipe()
        gsr_cmd = [
            gsr_bin,
            "-w",
            valid_target,
            "-f",
            str(fps),
            "-fm",
            "cfr",
            "-k",
            "h264",
            "-tune",
            "performance",
            "-keyint",
            "0.5",
            "-c",
            "mpegts",
            "-cursor",
            "yes",
            "-fallback-cpu-encoding",
            "yes",
        ]
        if audio:
            gsr_cmd.extend(["-a", "default_output", "-ac", "aac"])
        gsr_cmd.extend(["-o", "/dev/stdout"])

        playlist_path = self.hls_dir / "stream.m3u8"
        if audio:
            ffmpeg_cmd = [
                ffmpeg_bin,
                "-hide_banner",
                "-loglevel",
                "error",
                "-fflags",
                "nobuffer+flush_packets",
                "-flags",
                "low_delay",
                "-probesize",
                "32768",
                "-analyzeduration",
                "100000",
                "-f",
                "mpegts",
                "-i",
                "pipe:0",
                "-c",
                "copy",
                "-muxdelay",
                "0",
                "-muxpreload",
                "0",
                "-flush_packets",
                "1",
                "-f",
                "hls",
                "-hls_time",
                "0.5",
                "-hls_list_size",
                "6",
                "-hls_delete_threshold",
                "3",
                "-hls_flags",
                "delete_segments+omit_endlist+temp_file+independent_segments",
                str(playlist_path),
            ]
        else:
            # Synthesize a lightweight silent stereo 44.1kHz AAC audio track so tvOS AVPlayer
            # has an audio clock reference and never hangs on the loading spinner.
            ffmpeg_cmd = [
                ffmpeg_bin,
                "-hide_banner",
                "-loglevel",
                "error",
                "-fflags",
                "nobuffer+genpts+flush_packets",
                "-flags",
                "low_delay",
                "-probesize",
                "32768",
                "-analyzeduration",
                "100000",
                "-f",
                "mpegts",
                "-i",
                "pipe:0",
                "-f",
                "lavfi",
                "-i",
                "anullsrc=channel_layout=stereo:sample_rate=44100",
                "-map",
                "0:v:0",
                "-map",
                "1:a:0",
                "-c:v",
                "copy",
                "-c:a",
                "aac",
                "-b:a",
                "64k",
                "-shortest",
                "-avoid_negative_ts",
                "make_zero",
                "-muxdelay",
                "0",
                "-muxpreload",
                "0",
                "-flush_packets",
                "1",
                "-f",
                "hls",
                "-hls_time",
                "0.5",
                "-hls_list_size",
                "6",
                "-hls_delete_threshold",
                "3",
                "-hls_flags",
                "delete_segments+omit_endlist+temp_file+independent_segments",
                str(playlist_path),
            ]

        try:
            self._gsr_proc = await asyncio.create_subprocess_exec(
                *gsr_cmd,
                stdin=asyncio.subprocess.DEVNULL,
                stdout=w_fd,
                stderr=asyncio.subprocess.PIPE,
            )
            self._ffmpeg_proc = await asyncio.create_subprocess_exec(
                *ffmpeg_cmd,
                stdin=r_fd,
                stdout=asyncio.subprocess.DEVNULL,
                stderr=asyncio.subprocess.PIPE,
            )
        finally:
            try:
                os.close(r_fd)
            except OSError:
                pass
            try:
                os.close(w_fd)
            except OSError:
                pass

        self._stderr_task = asyncio.create_task(self._drain_stderr(self._gsr_proc.stderr))

        # Wait until HLS playlist has at least one .ts segment (longer timeout for interactive Portal picker)
        wait_sec = 60.0 if valid_target == "portal" else 12.0
        deadline = asyncio.get_running_loop().time() + wait_sec
        ready = False
        while asyncio.get_running_loop().time() < deadline:
            if self._gsr_proc.returncode is not None:
                err_tail = " | ".join(self._gsr_err_lines[-3:]) or f"exit code {self._gsr_proc.returncode}"
                await self.stop()
                raise RuntimeError(f"Capture ended before streaming started: {err_tail}")
            if self._ffmpeg_proc.returncode is not None:
                await self.stop()
                raise RuntimeError(f"HLS encoder exited early (code {self._ffmpeg_proc.returncode})")
            if playlist_path.is_file():
                try:
                    txt = playlist_path.read_text(encoding="utf-8", errors="ignore")
                    if txt.count(".ts") >= 2:
                        ready = True
                        break
                except Exception:
                    pass
            await asyncio.sleep(0.25)

        if not ready:
            err_tail = " | ".join(self._gsr_err_lines[-3:]) or "timed out waiting for HLS segments"
            await self.stop()
            raise RuntimeError(f"AirPlay cast did not start: {err_tail}")

        # Auto-probe actual encoded resolution (fills in resolution for Portal & Monitor casts)
        if not src_res:
            ffprobe_bin = shutil.which("ffprobe")
            if ffprobe_bin:
                ts_files = sorted(
                    (p for p in self.hls_dir.glob("*.ts") if p.is_file() and p.stat().st_size > 1024),
                    key=lambda p: p.stat().st_mtime,
                )
                if ts_files:
                    try:
                        p_probe = await asyncio.create_subprocess_exec(
                            ffprobe_bin,
                            "-v",
                            "error",
                            "-select_streams",
                            "v:0",
                            "-show_entries",
                            "stream=width,height",
                            "-of",
                            "csv=p=0:s=x",
                            str(ts_files[-1]),
                            stdout=asyncio.subprocess.PIPE,
                            stderr=asyncio.subprocess.DEVNULL,
                        )
                        p_out, _ = await asyncio.wait_for(p_probe.communicate(), timeout=2.0)
                        dim_txt = p_out.decode("utf-8", errors="ignore").strip().splitlines()
                        if dim_txt and re.match(r"^\d+x\d+$", dim_txt[0].strip()):
                            pw, ph = dim_txt[0].strip().split("x", 1)
                            src_res = f"{pw}×{ph}"
                    except Exception:
                        pass

        self.active = True
        self.target = valid_target
        self.label = sanitize_text(label or valid_target, 96)
        self.source_type = src_type
        self.source_name = src_name
        self.app_class = src_class
        self.monitor = src_mon
        self.workspace = src_ws
        self.resolution = src_res
        self.fps = fps
        self.audio = bool(audio)
        self.port = port
        self.stream_url = f"http://{lan_ip}:{port}/stream.m3u8"
        self.preview_url = f"http://{lan_ip}:{port}/preview"
        self.snapshot_url = f"http://{lan_ip}:{port}/snapshot.jpg"
        return self.state()

    async def stop(self) -> Dict[str, Any]:
        self.active = False
        if self._stderr_task is not None:
            self._stderr_task.cancel()
            self._stderr_task = None
        for proc in (self._gsr_proc, self._ffmpeg_proc):
            if proc is not None and proc.returncode is None:
                try:
                    proc.terminate()
                except Exception:
                    pass
        for proc in (self._gsr_proc, self._ffmpeg_proc):
            if proc is not None and proc.returncode is None:
                try:
                    await asyncio.wait_for(proc.wait(), timeout=2.0)
                except Exception:
                    try:
                        proc.kill()
                    except Exception:
                        pass
        self._gsr_proc = None
        self._ffmpeg_proc = None
        if self._runner is not None:
            try:
                await self._runner.cleanup()
            except Exception:
                pass
            self._runner = None
            self._site = None
        self._clean_hls_dir()
        self.target = ""
        self.label = ""
        self.source_type = ""
        self.source_name = ""
        self.app_class = ""
        self.monitor = ""
        self.workspace = ""
        self.resolution = ""
        self.stream_url = ""
        self.preview_url = ""
        self.snapshot_url = ""
        return self.state()
MAX_URL_LEN = 2048
MAX_HOSTS = 32
HOST_RE = re.compile(r"^[A-Za-z0-9._:\-\[\]]{1,253}$")
SAFE_BUNDLE_RE = re.compile(r"^[A-Za-z0-9._:/?&=+%#@~\-]{1,512}$")


APPLE_TV_SPECS_BY_RAW: Dict[str, Dict[str, Any]] = {
    "AppleTV1,1": {
        "generation": "Apple TV (1st Gen)",
        "model_number": "A1218",
        "family": "legacy",
        "year": "2007",
        "chip": "Intel Pentium M (1.0 GHz)",
        "video": "720p HD",
        "memory": "256 MB RAM",
        "storage": "40 / 160 GB HDD",
        "protocols_note": "DMAP / AirPlay (Legacy)",
        "supports_tvos_companion": False,
        "supports_multi_user": False,
        "supports_proximity_signin": False,
    },
    "AppleTV2,1": {
        "generation": "Apple TV (2nd Gen)",
        "model_number": "A1378",
        "family": "legacy",
        "year": "2010",
        "chip": "Apple A4",
        "video": "720p HD",
        "memory": "256 MB RAM",
        "storage": "8 GB Flash",
        "protocols_note": "DMAP, AirPlay, RAOP",
        "supports_tvos_companion": False,
        "supports_multi_user": False,
        "supports_proximity_signin": False,
    },
    "AppleTV3,1": {
        "generation": "Apple TV (3rd Gen)",
        "model_number": "A1427",
        "family": "legacy",
        "year": "2012",
        "chip": "Apple A5 (single-core)",
        "video": "1080p HD",
        "memory": "512 MB RAM",
        "storage": "8 GB Flash",
        "protocols_note": "DMAP, AirPlay, RAOP",
        "supports_tvos_companion": False,
        "supports_multi_user": False,
        "supports_proximity_signin": False,
    },
    "AppleTV3,2": {
        "generation": "Apple TV (3rd Gen · Rev A)",
        "model_number": "A1469",
        "family": "legacy",
        "year": "2013",
        "chip": "Apple A5 (32nm single-core)",
        "video": "1080p HD",
        "memory": "512 MB RAM",
        "storage": "8 GB Flash",
        "protocols_note": "DMAP, AirPlay, RAOP",
        "supports_tvos_companion": False,
        "supports_multi_user": False,
        "supports_proximity_signin": False,
    },
    "AppleTV5,3": {
        "generation": "Apple TV HD (4th Gen)",
        "model_number": "A1625",
        "family": "tvos_hd",
        "year": "2015",
        "chip": "Apple A8 (64-bit)",
        "video": "1080p HD",
        "memory": "2 GB RAM",
        "storage": "32 / 64 GB",
        "protocols_note": "Companion, AirPlay, RAOP",
        "supports_tvos_companion": True,
        "supports_multi_user": True,
        "supports_proximity_signin": True,
    },
    "AppleTV6,2": {
        "generation": "Apple TV 4K (1st Gen)",
        "model_number": "A1842",
        "family": "tvos_4k",
        "year": "2017",
        "chip": "Apple A10X Fusion",
        "video": "4K HDR10 / Dolby Vision",
        "memory": "3 GB RAM",
        "storage": "32 / 64 GB",
        "protocols_note": "Companion, AirPlay, RAOP",
        "supports_tvos_companion": True,
        "supports_multi_user": True,
        "supports_proximity_signin": True,
    },
    "AppleTV11,1": {
        "generation": "Apple TV 4K (2nd Gen)",
        "model_number": "A2169",
        "family": "tvos_4k",
        "year": "2021",
        "chip": "Apple A12 Bionic",
        "video": "4K 60fps HDR10 / Dolby Vision",
        "memory": "3 GB RAM",
        "storage": "32 / 64 GB",
        "protocols_note": "Companion, AirPlay, RAOP, Thread",
        "supports_tvos_companion": True,
        "supports_multi_user": True,
        "supports_proximity_signin": True,
    },
    "AppleTV14,1": {
        "generation": "Apple TV 4K (3rd Gen)",
        "model_number": "A2737 (Wi-Fi) / A2843 (Wi-Fi + Ethernet)",
        "short_gen": "4K Gen 3",
        "category": "apple_tv",
        "family": "tvos_4k",
        "year": "2022",
        "chip": "Apple A15 Bionic",
        "video": "4K HDR10+ / Dolby Vision",
        "memory": "4 GB RAM",
        "storage": "64 / 128 GB",
        "protocols_note": "Companion, AirPlay, RAOP, Wi-Fi 6",
        "supports_tvos_companion": True,
        "supports_multi_user": True,
        "supports_proximity_signin": True,
    },
    "AudioAccessory1,1": {
        "generation": "HomePod (1st Gen)",
        "model_number": "A1639",
        "short_gen": "HomePod",
        "category": "homepod",
        "family": "audio",
        "year": "2018",
        "chip": "Apple A8",
        "video": "Audio Only",
        "memory": "1 GB RAM",
        "storage": "16 GB",
        "protocols_note": "AirPlay 2, RAOP",
        "supports_tvos_companion": False,
        "supports_multi_user": True,
        "supports_proximity_signin": True,
    },
    "AudioAccessory5,1": {
        "generation": "HomePod mini",
        "model_number": "A2374",
        "short_gen": "HomePod mini",
        "category": "homepod",
        "family": "audio",
        "year": "2020",
        "chip": "Apple S5",
        "video": "Audio Only",
        "memory": "1 GB RAM",
        "storage": "16 GB",
        "protocols_note": "AirPlay 2, RAOP, Thread",
        "supports_tvos_companion": False,
        "supports_multi_user": True,
        "supports_proximity_signin": True,
    },
    "AudioAccessory6,1": {
        "generation": "HomePod (2nd Gen)",
        "model_number": "A2825",
        "short_gen": "HomePod 2",
        "category": "homepod",
        "family": "audio",
        "year": "2023",
        "chip": "Apple S7",
        "video": "Audio Only",
        "memory": "1 GB RAM",
        "storage": "32 GB",
        "protocols_note": "AirPlay 2, RAOP, Thread",
        "supports_tvos_companion": False,
        "supports_multi_user": True,
        "supports_proximity_signin": True,
    },
}

APPLE_TV_MODEL_ENUM_FALLBACK: Dict[str, str] = {
    "AppleTVGen1": "AppleTV1,1",
    "Gen2": "AppleTV2,1",
    "Gen3": "AppleTV3,1",
    "Gen4": "AppleTV5,3",
    "Gen4K": "AppleTV6,2",
    "AppleTV4KGen2": "AppleTV11,1",
    "AppleTV4KGen3": "AppleTV14,1",
    "HomePod": "AudioAccessory1,1",
    "HomePodMini": "AudioAccessory5,1",
    "HomePodGen2": "AudioAccessory6,1",
}

SHORT_GEN_BY_RAW: Dict[str, str] = {
    "AppleTV1,1": "Gen 1",
    "AppleTV2,1": "Gen 2",
    "AppleTV3,1": "Gen 3",
    "AppleTV3,2": "Gen 3",
    "AppleTV5,3": "HD (4th)",
    "AppleTV6,2": "4K Gen 1",
    "AppleTV11,1": "4K Gen 2",
    "AppleTV14,1": "4K Gen 3",
    "AudioAccessory1,1": "HomePod",
    "AudioAccessory5,1": "HomePod mini",
    "AudioAccessory6,1": "HomePod 2",
}


def resolve_device_specs(raw_model: str, model_enum: str, model_str: str, os_name: str, version: str) -> Dict[str, Any]:
    raw_clean = sanitize_text(raw_model, 64).strip()
    entry = APPLE_TV_SPECS_BY_RAW.get(raw_clean)
    matched_raw = raw_clean
    if entry is None:
        fallback_raw = APPLE_TV_MODEL_ENUM_FALLBACK.get(sanitize_text(model_enum, 64).strip())
        if fallback_raw:
            entry = APPLE_TV_SPECS_BY_RAW.get(fallback_raw)
            matched_raw = fallback_raw

    os_label = f"{os_name} {version}".strip() if version else (os_name or "Unknown OS")
    if entry is not None:
        summary_parts = [entry["generation"], entry["year"], entry["chip"], entry["video"], entry["memory"], os_label]
        category = entry.get("category") or ("apple_tv" if matched_raw.startswith("AppleTV") else "airplay")
        type_label = "Apple TV" if category == "apple_tv" else ("HomePod" if category == "homepod" else "AirPlay")
        short_gen = entry.get("short_gen") or SHORT_GEN_BY_RAW.get(matched_raw, entry["generation"])
        return {
            **entry,
            "category": category,
            "type_label": type_label,
            "short_gen": short_gen,
            "raw_model": raw_clean or model_enum,
            "os_label": os_label,
            "summary": " · ".join(p for p in summary_parts if p),
        }

    # Unknown or non-Apple-TV AirPlay device (e.g. MacBook, AirPort, Smart TV)
    raw_lower = raw_clean.lower()
    if raw_lower.startswith("appletv") or "apple tv" in (model_str or "").lower():
        category = "apple_tv"
        type_label = "Apple TV"
    elif raw_lower.startswith("audioaccessory") or "homepod" in (model_str or "").lower():
        category = "homepod"
        type_label = "HomePod"
    elif raw_lower.startswith(("macbook", "mac", "imac")) or os_name == "MacOS":
        category = "mac"
        type_label = "Mac"
    else:
        category = "airplay"
        type_label = "AirPlay"
    family = "tvos_4k" if os_name == "TvOS" else ("legacy" if os_name == "Legacy" else "unknown")
    gen = model_str or model_enum or raw_clean or "AirPlay Device"
    if category == "mac" and raw_clean.lower().startswith("macbookpro"):
        gen = "MacBook Pro"
    elif category == "mac" and raw_clean.lower().startswith("macbookair"):
        gen = "MacBook Air"
    elif category == "mac" and raw_clean.lower().startswith("macmini"):
        gen = "Mac mini"
    elif category == "mac" and raw_clean.lower().startswith("macstudio"):
        gen = "Mac Studio"
    summary_parts = [gen, raw_clean, os_label]
    return {
        "generation": gen,
        "short_gen": gen,
        "category": category,
        "type_label": type_label,
        "family": family,
        "year": "",
        "chip": "",
        "video": "",
        "memory": "",
        "storage": "",
        "protocols_note": "",
        "supports_tvos_companion": os_name == "TvOS",
        "supports_multi_user": os_name == "TvOS",
        "supports_proximity_signin": os_name == "TvOS",
        "raw_model": raw_clean,
        "os_label": os_label,
        "summary": " · ".join(p for p in summary_parts if p),
    }


AVAHI_SERVICE_TYPES = (
    "_airplay._tcp",
    "_appletv-v2._tcp",
    "_companion-link._tcp",
    "_mediaremotetv._tcp",
    "_raop._tcp",
)


def parse_avahi_browse_records(output: str) -> Dict[str, Dict[str, str]]:
    """Extract resolved IPv4 addresses + TXT hints (model, osvers, deviceid) from `avahi-browse -r -t -p`."""
    records: Dict[str, Dict[str, str]] = {}
    for line in output.splitlines():
        if not line.startswith("="):
            continue
        fields = line.split(";")
        if len(fields) < 8:
            continue
        addr = fields[7].strip()
        try:
            ip_obj = ipaddress.ip_address(addr)
            if not isinstance(ip_obj, ipaddress.IPv4Address) or ip_obj.is_loopback:
                continue
            ip_str = str(ip_obj)
        except ValueError:
            continue

        entry = records.setdefault(ip_str, {})
        txt = ";".join(fields[9:]) if len(fields) > 9 else ""
        for token in re.findall(r'"([^"]+)"', txt):
            if "=" not in token:
                continue
            k, v = token.split("=", 1)
            k_low = k.strip().lower()
            v_clean = v.strip()
            if k_low in ("model", "am", "rpmd") and v_clean and not entry.get("raw_model"):
                entry["raw_model"] = v_clean
            elif k_low in ("osvers", "ov") and v_clean and not entry.get("version"):
                entry["version"] = v_clean
            elif k_low == "deviceid" and v_clean and not entry.get("mac"):
                entry["mac"] = v_clean
    return records


def parse_avahi_browse_ips(output: str) -> List[str]:
    """Extract resolved IPv4 addresses from `avahi-browse -r -t -p` output."""
    return list(parse_avahi_browse_records(output).keys())


async def discover_avahi_devices(timeout: float = 2.5) -> Dict[str, Dict[str, str]]:
    """Use Avahi (Linux mDNS daemon) to discover all online Apple TV / AirPlay hosts and TXT hints."""
    avahi_bin = shutil.which("avahi-browse")
    if not avahi_bin:
        return {}

    async def _query(service_type: str) -> Dict[str, Dict[str, str]]:
        try:
            proc = await asyncio.create_subprocess_exec(
                avahi_bin, "-r", "-t", "-p", service_type,
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.DEVNULL,
            )
            try:
                stdout, _ = await asyncio.wait_for(proc.communicate(), timeout=timeout)
            except asyncio.TimeoutError:
                proc.kill()
                await proc.communicate()
                return {}
            return parse_avahi_browse_records(stdout.decode("utf-8", errors="replace"))
        except Exception:
            return {}

    results = await asyncio.gather(*(_query(svc) for svc in AVAHI_SERVICE_TYPES), return_exceptions=True)
    merged: Dict[str, Dict[str, str]] = {}
    for item in results:
        if isinstance(item, dict):
            for ip, hints in item.items():
                dest = merged.setdefault(ip, {})
                for k, v in hints.items():
                    if v and not dest.get(k):
                        dest[k] = v
    return merged


async def discover_avahi_hosts(timeout: float = 2.5) -> List[str]:
    return list((await discover_avahi_devices(timeout=timeout)).keys())


async def probe_airplay_http_info(address: str, port: int = 7000, timeout: float = 1.5) -> Dict[str, Any]:
    """Query AirPlay HTTP /server-info and /info plists on a LAN IP for extra telemetry (build number, serial, etc.)."""
    if aiohttp is None:
        return {}
    valid_ip = validate_host(address)
    if not valid_ip:
        return {}
    extra: Dict[str, Any] = {}
    try:
        client_timeout = aiohttp.ClientTimeout(total=timeout)
        async with aiohttp.ClientSession(timeout=client_timeout) as session:
            for endpoint in ("/server-info", "/info"):
                try:
                    async with session.get(f"http://{valid_ip}:{int(port)}{endpoint}") as resp:
                        if resp.status != 200:
                            continue
                        raw = await resp.content.read(65536)
                        if not raw:
                            continue
                        pl = plistlib.loads(raw)
                        if not isinstance(pl, dict):
                            continue
                        if pl.get("serialNumber") and not extra.get("serial_number"):
                            extra["serial_number"] = sanitize_text(pl["serialNumber"], 64)
                        if pl.get("osBuildVersion") and not extra.get("build_number"):
                            extra["build_number"] = sanitize_text(pl["osBuildVersion"], 64)
                        if (pl.get("sourceVersion") or pl.get("srcvers")) and not extra.get("source_version"):
                            extra["source_version"] = sanitize_text(pl.get("sourceVersion") or pl.get("srcvers"), 64)
                        if (pl.get("protocolVersion") or pl.get("protovers")) and not extra.get("protocol_version"):
                            extra["protocol_version"] = sanitize_text(pl.get("protocolVersion") or pl.get("protovers"), 32)
                        if pl.get("vv") is not None and "vv" not in extra:
                            extra["vv"] = sanitize_text(pl["vv"], 16)
                        if pl.get("statusFlags") is not None and "status_flags" not in extra:
                            sf = pl["statusFlags"]
                            extra["status_flags"] = hex(sf) if isinstance(sf, int) else sanitize_text(sf, 32)
                        if pl.get("keepAliveLowPower") is not None:
                            extra["keep_alive_low_power"] = bool(pl["keepAliveLowPower"])
                        if isinstance(pl.get("displays"), list) and pl["displays"]:
                            d0 = pl["displays"][0]
                            if isinstance(d0, dict):
                                w = d0.get("widthPixels") or d0.get("width")
                                h = d0.get("heightPixels") or d0.get("height")
                                if w and h:
                                    extra["display_resolution"] = f"{w}×{h}"
                except Exception:
                    continue
    except Exception:
        return {}
    return extra


def sanitize_text(value: Any, max_len: int = MAX_TEXT_LEN) -> str:
    if value is None:
        return ""
    text = str(value).replace("\x00", "")
    if len(text) > max_len:
        return text[:max_len]
    return text


def validate_host(host: str) -> Optional[str]:
    cleaned = sanitize_text(host, 253).strip()
    if not cleaned or not HOST_RE.match(cleaned):
        return None
    return cleaned


def validate_url(url: str) -> Optional[str]:
    cleaned = sanitize_text(url, MAX_URL_LEN).strip()
    if not cleaned:
        return None
    parsed = urlparse(cleaned)
    if parsed.scheme.lower() not in ("http", "https") or not parsed.netloc:
        return None
    return cleaned


def resolve_artwork_dir() -> Path:
    """Resolve disposable artwork cache directory following DIL temp policy when available."""
    dil_temp = os.environ.get("DIL_TEMP_ROOT", "").strip()
    if dil_temp:
        path = Path(dil_temp) / "omatvmote" / "artwork"
        path.mkdir(parents=True, exist_ok=True)
        return path

    # Try config_tool if available on PATH without hard-coding paths
    try:
        res = subprocess.run(
            ["config_tool", "resolve", "--key", "dil.path.temp"],
            capture_output=True,
            text=True,
            timeout=2,
            check=False,
        )
        if res.returncode == 0:
            resolved = res.stdout.strip()
            if resolved:
                path = Path(resolved) / "omatvmote" / "artwork"
                path.mkdir(parents=True, exist_ok=True)
                return path
    except Exception:
        pass

    xdg_cache = os.environ.get("XDG_CACHE_HOME", "").strip()
    base = Path(xdg_cache) if xdg_cache else Path.home() / ".cache"
    path = base / "omatvmote" / "artwork"
    path.mkdir(parents=True, exist_ok=True)
    return path


def enum_name(value: Any, default: str = "Unknown") -> str:
    if value is None:
        return default
    name = getattr(value, "name", None)
    return str(name) if name is not None else str(value)


def _run_cmd_short(argv: List[str], cwd: Optional[Path] = None, timeout: float = 2.0) -> Optional[str]:
    try:
        res = subprocess.run(
            argv,
            cwd=str(cwd) if cwd else None,
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
        if res.returncode == 0:
            return res.stdout.strip()
    except Exception:
        pass
    return None


def _strip_inline_md(text: str) -> str:
    s = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", text)
    s = re.sub(r"\*\*([^*]+)\*\*", r"\1", s)
    s = re.sub(r"`([^`]+)`", r"\1", s)
    return s.strip()


def parse_readme_blocks(markdown_text: str) -> List[Dict[str, Any]]:
    """Parse README.md into safe plain-text structural blocks for QML rendering."""
    blocks: List[Dict[str, Any]] = []
    lines = markdown_text.splitlines()
    i = 0
    n = len(lines)
    while i < n:
        raw = lines[i]
        stripped = raw.strip()
        if not stripped:
            i += 1
            continue
        if stripped.startswith("```"):
            lang = stripped[3:].strip()
            code_lines: List[str] = []
            i += 1
            while i < n and not lines[i].strip().startswith("```"):
                code_lines.append(lines[i])
                i += 1
            if i < n:
                i += 1
            blocks.append({"kind": "code", "lang": lang, "text": "\n".join(code_lines)})
            continue
        if stripped in ("---", "***", "___"):
            blocks.append({"kind": "hr", "text": ""})
            i += 1
            continue
        m_hdr = re.match(r"^(#{1,4})\s+(.+)$", stripped)
        if m_hdr:
            level = len(m_hdr.group(1))
            blocks.append({"kind": f"h{level}", "text": _strip_inline_md(m_hdr.group(2))})
            i += 1
            continue
        if stripped.startswith(">"):
            quote_lines: List[str] = []
            while i < n and lines[i].strip().startswith(">"):
                quote_lines.append(_strip_inline_md(lines[i].strip().lstrip(">").strip()))
                i += 1
            blocks.append({"kind": "quote", "text": " ".join(q for q in quote_lines if q)})
            continue
        if stripped.startswith("|") and i + 1 < n and re.match(r"^\|[\s:|-]+\|?$", lines[i + 1].strip()):
            headers = [_strip_inline_md(c) for c in stripped.strip("|").split("|")]
            rows: List[List[str]] = []
            i += 2
            while i < n and lines[i].strip().startswith("|"):
                cells = [_strip_inline_md(c) for c in lines[i].strip().strip("|").split("|")]
                rows.append(cells)
                i += 1
            blocks.append({"kind": "table", "headers": headers, "rows": rows})
            continue
        m_bul = re.match(r"^(\s*)[-*]\s+(.+)$", raw)
        if m_bul:
            indent = len(m_bul.group(1)) // 2
            blocks.append({"kind": "bullet", "indent": indent, "text": _strip_inline_md(m_bul.group(2))})
            i += 1
            continue
        para_lines = [_strip_inline_md(stripped)]
        i += 1
        while i < n:
            nxt = lines[i].strip()
            if (
                not nxt
                or nxt.startswith("#")
                or nxt.startswith("```")
                or nxt.startswith(">")
                or nxt.startswith("|")
                or nxt in ("---", "***", "___")
                or re.match(r"^\s*[-*]\s+", lines[i])
            ):
                break
            para_lines.append(_strip_inline_md(nxt))
            i += 1
        blocks.append({"kind": "p", "text": " ".join(para_lines)})
    return blocks


def collect_readme_info(plugin_root: Optional[Path] = None) -> Dict[str, Any]:
    """Read README.md directly from the plugin root for live in-app rendering."""
    root = (plugin_root or Path(__file__).resolve().parent.parent).resolve()
    readme_path = root / "README.md"
    try:
        markdown = readme_path.read_text(encoding="utf-8")
    except Exception as exc:
        return {
            "path": str(readme_path),
            "exists": False,
            "markdown": "",
            "blocks": [],
            "lines": 0,
            "bytes": 0,
            "error": str(exc),
        }
    return {
        "path": str(readme_path),
        "exists": True,
        "markdown": markdown,
        "blocks": parse_readme_blocks(markdown),
        "lines": len(markdown.splitlines()),
        "bytes": len(markdown.encode("utf-8")),
        "error": "",
    }


def collect_about_info(plugin_root: Optional[Path] = None) -> Dict[str, Any]:
    """Gather live plugin manifest, author, git repo/commit info, and runtime dependencies."""
    root = (plugin_root or Path(__file__).resolve().parent.parent).resolve()
    manifest: Dict[str, Any] = {}
    manifest_path = root / "manifest.json"
    try:
        if manifest_path.is_file():
            manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    except Exception:
        manifest = {}

    # Git repository inspection
    git_info: Dict[str, Any] = {
        "is_repo": False,
        "repo_path": str(root),
        "branch": "",
        "commit_count": 0,
        "commit_short": "",
        "commit_full": "",
        "commit_date": "",
        "commit_subject": "",
        "dirty": False,
        "dirty_count": 0,
        "remotes": [],
    }
    git_bin = shutil.which("git")
    if git_bin and _run_cmd_short([git_bin, "rev-parse", "--is-inside-work-tree"], cwd=root) == "true":
        git_info["is_repo"] = True
        git_info["branch"] = _run_cmd_short([git_bin, "rev-parse", "--abbrev-ref", "HEAD"], cwd=root) or ""
        cnt_raw = _run_cmd_short([git_bin, "rev-list", "--count", "HEAD"], cwd=root)
        if cnt_raw and cnt_raw.isdigit():
            git_info["commit_count"] = int(cnt_raw)
        git_info["commit_short"] = _run_cmd_short([git_bin, "rev-parse", "--short", "HEAD"], cwd=root) or ""
        git_info["commit_full"] = _run_cmd_short([git_bin, "rev-parse", "HEAD"], cwd=root) or ""
        git_info["commit_date"] = _run_cmd_short([git_bin, "show", "-s", "--format=%ci", "HEAD"], cwd=root) or ""
        git_info["commit_subject"] = sanitize_text(
            _run_cmd_short([git_bin, "show", "-s", "--format=%s", "HEAD"], cwd=root) or "", 200
        )
        porcelain = _run_cmd_short([git_bin, "status", "--porcelain"], cwd=root) or ""
        dirty_lines = [ln for ln in porcelain.splitlines() if ln.strip()]
        git_info["dirty"] = len(dirty_lines) > 0
        git_info["dirty_count"] = len(dirty_lines)

        remotes_raw = _run_cmd_short([git_bin, "remote", "-v"], cwd=root) or ""
        seen_remotes = set()
        remotes_list = []
        for ln in remotes_raw.splitlines():
            parts = ln.split()
            if len(parts) >= 2:
                key = (parts[0], parts[1])
                if key not in seen_remotes:
                    seen_remotes.add(key)
                    remotes_list.append({"name": parts[0], "url": sanitize_text(parts[1], 256)})
        git_info["remotes"] = remotes_list

    # Python & key library dependencies
    py_deps: List[Dict[str, str]] = []
    for pkg in (
        "pyatv",
        "aiohttp",
        "zeroconf",
        "cryptography",
        "protobuf",
        "pydantic",
        "srptools",
        "chacha20poly1305-reuseable",
        "miniaudio",
        "requests",
    ):
        try:
            ver = importlib.metadata.version(pkg)
            py_deps.append({"name": pkg, "version": sanitize_text(ver, 64), "status": "installed"})
        except importlib.metadata.PackageNotFoundError:
            py_deps.append({"name": pkg, "version": "", "status": "missing"})

    # System / Omarchy CLI dependencies
    sys_deps: List[Dict[str, str]] = []
    for tool_name, ver_args, role in (
        ("atvremote", ["--version"], "pyatv CLI & isolated Python 3.12 runtime"),
        ("avahi-browse", ["--version"], "Linux mDNS / LAN Apple TV & HomePod discovery"),
        ("quickshell", ["--version"], "Omarchy Qt Quick plugin shell host"),
        ("hyprctl", ["version"], "Hyprland floating window management"),
    ):
        found_path = shutil.which(tool_name)
        ver_str = ""
        if found_path:
            out = _run_cmd_short([found_path, *ver_args]) or ""
            ver_str = sanitize_text(out.splitlines()[0] if out else "", 96)
        sys_deps.append({
            "name": tool_name,
            "role": role,
            "available": bool(found_path),
            "path": sanitize_text(found_path or "", 256),
            "version": ver_str,
        })

    dil_task_id = sanitize_text(manifest.get("dilTaskId") or "DIL-A3731", 64)
    dil_task_url = ""
    url_tool_bin = shutil.which("url_tool")
    if url_tool_bin and dil_task_id:
        raw_url = _run_cmd_short([url_tool_bin, "ticket", dil_task_id]) or ""
        m = re.search(r"(https://[^\s)\]]+)", raw_url)
        if m:
            dil_task_url = m.group(1)

    return {
        "name": sanitize_text(manifest.get("name", "OmaTVMote"), 128),
        "id": sanitize_text(manifest.get("id", "moo.omatvmote"), 128),
        "version": sanitize_text(manifest.get("version", "0.1.0"), 64),
        "author": sanitize_text(manifest.get("author", "Jason Benjamin Ziegler Sr"), 128),
        "license": sanitize_text(manifest.get("license", "Apache-2.0"), 64),
        "dil_task_id": dil_task_id,
        "dil_task_url": dil_task_url,
        "description": sanitize_text(manifest.get("description", ""), 512),
        "plugin_path": str(root),
        "python_version": platform.python_version(),
        "python_executable": sys.executable,
        "pyatv_version": getattr(const, "__version__", "") if PYATV_AVAILABLE else "",
        "git": git_info,
        "python_dependencies": py_deps,
        "system_dependencies": sys_deps,
    }


def parse_input_action(name: str) -> Any:
    if not PYATV_AVAILABLE:
        return None
    mapping = {
        "singletap": const.InputAction.SingleTap,
        "single_tap": const.InputAction.SingleTap,
        "tap": const.InputAction.SingleTap,
        "doubletap": const.InputAction.DoubleTap,
        "double_tap": const.InputAction.DoubleTap,
        "hold": const.InputAction.Hold,
    }
    return mapping.get(sanitize_text(name, 32).strip().lower(), const.InputAction.SingleTap)


def parse_touch_action(name: str) -> Any:
    if not PYATV_AVAILABLE:
        return None
    mapping = {
        "press": const.TouchAction.Press,
        "hold": const.TouchAction.Hold,
        "release": const.TouchAction.Release,
        "click": const.TouchAction.Click,
    }
    return mapping.get(sanitize_text(name, 32).strip().lower(), const.TouchAction.Click)


def parse_repeat_state(name: str) -> Any:
    if not PYATV_AVAILABLE:
        return None
    mapping = {
        "off": const.RepeatState.Off,
        "track": const.RepeatState.Track,
        "all": const.RepeatState.All,
    }
    return mapping.get(sanitize_text(name, 16).strip().lower())


def parse_shuffle_state(name: str) -> Any:
    if not PYATV_AVAILABLE:
        return None
    mapping = {
        "off": const.ShuffleState.Off,
        "albums": const.ShuffleState.Albums,
        "songs": const.ShuffleState.Songs,
    }
    return mapping.get(sanitize_text(name, 16).strip().lower())


def parse_protocol(name: Optional[str]) -> Any:
    if not PYATV_AVAILABLE or not name:
        return None
    mapping = {
        "dmap": const.Protocol.DMAP,
        "mrp": const.Protocol.MRP,
        "airplay": const.Protocol.AirPlay,
        "companion": const.Protocol.Companion,
        "raop": const.Protocol.RAOP,
    }
    return mapping.get(sanitize_text(name, 32).strip().lower())


def serialize_config(
    cfg: Any,
    hints: Optional[Dict[str, str]] = None,
    http_info: Optional[Dict[str, Any]] = None,
) -> Dict[str, Any]:
    dev_info = getattr(cfg, "device_info", None)
    services = []
    merged_props: Dict[str, str] = {}
    for svc in getattr(cfg, "services", []) or []:
        proto_name = enum_name(getattr(svc, "protocol", None))
        raw_props = getattr(svc, "properties", None) or {}
        clean_props: Dict[str, str] = {}
        for pk, pv in raw_props.items():
            k_str = sanitize_text(pk, 64)
            v_str = sanitize_text(pv, 256)
            clean_props[k_str] = v_str
            merged_props.setdefault(k_str.lower(), v_str)
        services.append({
            "protocol": proto_name,
            "port": int(getattr(svc, "port", 0) or 0),
            "paired": bool(getattr(svc, "credentials", None)),
            "pairing": enum_name(getattr(svc, "pairing", None)),
            "requires_password": bool(getattr(svc, "requires_password", False)),
            "enabled": bool(getattr(svc, "enabled", True)),
            "properties": clean_props,
        })
    hints = hints or {}
    http_info = http_info or {}
    model_enum = enum_name(getattr(dev_info, "model", None)) if dev_info else "Unknown"
    model_str = sanitize_text(getattr(dev_info, "model_str", ""), 128) if dev_info else ""
    raw_model = sanitize_text(getattr(dev_info, "raw_model", ""), 128) if dev_info else ""
    if not raw_model and hints.get("raw_model"):
        raw_model = sanitize_text(hints["raw_model"], 128)
    os_name = enum_name(getattr(dev_info, "operating_system", None)) if dev_info else "Unknown"
    version = sanitize_text(getattr(dev_info, "version", ""), 64) if dev_info else ""
    if not version and hints.get("version"):
        version = sanitize_text(hints["version"], 64)
    mac = sanitize_text(getattr(dev_info, "mac", ""), 64) if dev_info else ""
    if not mac and hints.get("mac"):
        mac = sanitize_text(hints["mac"], 64)
    build_number = sanitize_text(getattr(dev_info, "build_number", ""), 64) if dev_info else ""
    if not build_number and http_info.get("build_number"):
        build_number = sanitize_text(http_info["build_number"], 64)
    specs = resolve_device_specs(raw_model, model_enum, model_str, os_name, version)
    if (not model_str or model_str == "Unknown") and specs.get("generation"):
        model_str = str(specs["generation"])

    details = {
        "serial_number": sanitize_text(http_info.get("serial_number", ""), 64),
        "model_number": sanitize_text(specs.get("model_number", ""), 64),
        "build_number": build_number,
        "source_version": sanitize_text(http_info.get("source_version") or merged_props.get("srcvers") or merged_props.get("vs", ""), 64),
        "protocol_version": sanitize_text(http_info.get("protocol_version") or merged_props.get("protovers", ""), 32),
        "airplay_vv": sanitize_text(http_info.get("vv") or merged_props.get("vv", ""), 16),
        "rapport_version": sanitize_text(merged_props.get("rpvr", ""), 32),
        "dmap_server_version": sanitize_text(merged_props.get("atsv", ""), 32),
        "dmap_protocol_version": sanitize_text(merged_props.get("prvs", ""), 32),
        "dmap_dbid": sanitize_text(merged_props.get("dbid", ""), 64),
        "bluetooth_mac": sanitize_text(merged_props.get("btaddr") or merged_props.get("rpba", ""), 64),
        "airplay_features": sanitize_text(merged_props.get("features") or merged_props.get("ft", ""), 64),
        "status_flags": sanitize_text(http_info.get("status_flags") or merged_props.get("flags") or merged_props.get("sf", ""), 32),
        "pairing_id": sanitize_text(merged_props.get("pi", ""), 64),
        "group_id": sanitize_text(merged_props.get("gid", ""), 128),
        "display_resolution": sanitize_text(http_info.get("display_resolution", ""), 32),
        "keep_alive_low_power": http_info.get("keep_alive_low_power"),
    }

    return {
        "name": sanitize_text(getattr(cfg, "name", "Apple TV"), 128),
        "address": sanitize_text(getattr(cfg, "address", ""), 128),
        "identifier": sanitize_text(getattr(cfg, "identifier", ""), 128),
        "all_identifiers": [
            sanitize_text(ident, 128)
            for ident in (getattr(cfg, "all_identifiers", None) or [])
        ],
        "deep_sleep": bool(getattr(cfg, "deep_sleep", False)),
        "model": model_enum,
        "model_str": model_str,
        "raw_model": raw_model,
        "os": os_name,
        "version": version,
        "build_number": build_number,
        "mac": mac,
        "output_device_id": sanitize_text(getattr(dev_info, "output_device_id", ""), 128) if dev_info else "",
        "services": services,
        "specs": specs,
        "details": details,
        "category": specs.get("category", "airplay"),
        "type_label": specs.get("type_label", "AirPlay"),
        "short_gen": specs.get("short_gen", model_str or model_enum),
        "online": True,
    }


def serialize_playing(playing: Any, app_info: Any = None) -> Dict[str, Any]:
    if playing is None:
        return {
            "media_type": "Unknown",
            "device_state": "Idle",
            "title": "",
            "artist": "",
            "album": "",
            "genre": "",
            "series_name": "",
            "season_number": None,
            "episode_number": None,
            "position": 0,
            "total_time": 0,
            "repeat": "Off",
            "shuffle": "Off",
            "hash": "",
            "app_name": sanitize_text(getattr(app_info, "name", ""), 128) if app_info else "",
            "app_id": sanitize_text(getattr(app_info, "identifier", ""), 128) if app_info else "",
        }
    return {
        "media_type": enum_name(getattr(playing, "media_type", None)),
        "device_state": enum_name(getattr(playing, "device_state", None), "Idle"),
        "title": sanitize_text(getattr(playing, "title", ""), 256),
        "artist": sanitize_text(getattr(playing, "artist", ""), 256),
        "album": sanitize_text(getattr(playing, "album", ""), 256),
        "genre": sanitize_text(getattr(playing, "genre", ""), 128),
        "series_name": sanitize_text(getattr(playing, "series_name", ""), 256),
        "season_number": getattr(playing, "season_number", None),
        "episode_number": getattr(playing, "episode_number", None),
        "position": int(getattr(playing, "position", 0) or 0),
        "total_time": int(getattr(playing, "total_time", 0) or 0),
        "repeat": enum_name(getattr(playing, "repeat", None), "Off"),
        "shuffle": enum_name(getattr(playing, "shuffle", None), "Off"),
        "hash": sanitize_text(getattr(playing, "hash", ""), 128),
        "app_name": sanitize_text(getattr(app_info, "name", ""), 128) if app_info else "",
        "app_id": sanitize_text(getattr(app_info, "identifier", ""), 128) if app_info else "",
    }


def serialize_features(features_obj: Any) -> Dict[str, str]:
    if features_obj is None:
        return {}
    result: Dict[str, str] = {}
    all_feat = features_obj.all_features(include_unsupported=True)
    for feat_name, feat_info in all_feat.items():
        result[enum_name(feat_name)] = enum_name(getattr(feat_info, "state", None), "Unsupported")
    return result


class _PushListener:
    def __init__(self, worker: "OmaTvMoteWorker") -> None:
        self._worker = worker

    def playstatus_update(self, updater: Any, playstatus: Any) -> None:
        self._worker.schedule_task(self._worker.handle_playstatus_update(playstatus))

    def playstatus_error(self, updater: Any, exception: Exception) -> None:
        self._worker.emit({
            "type": "event",
            "event": "push_error",
            "error": sanitize_text(exception, 256),
        })


class _AudioListener:
    def __init__(self, worker: "OmaTvMoteWorker") -> None:
        self._worker = worker

    def volume_update(self, old_level: float, new_level: float) -> None:
        self._worker.emit({
            "type": "event",
            "event": "volume",
            "volume": round(float(new_level), 1),
        })

    def outputdevices_update(self, old_devices: List[Any], new_devices: List[Any]) -> None:
        self._worker.emit({
            "type": "event",
            "event": "output_devices",
            "output_devices": [
                {
                    "name": sanitize_text(getattr(d, "name", ""), 128),
                    "identifier": sanitize_text(getattr(d, "identifier", ""), 128),
                }
                for d in (new_devices or [])
            ],
        })


class _PowerListener:
    def __init__(self, worker: "OmaTvMoteWorker") -> None:
        self._worker = worker

    def powerstate_update(self, old_state: Any, new_state: Any) -> None:
        self._worker.emit({
            "type": "event",
            "event": "power",
            "power_state": enum_name(new_state),
        })


class _KeyboardListener:
    def __init__(self, worker: "OmaTvMoteWorker") -> None:
        self._worker = worker

    def focusstate_update(self, old_state: Any, new_state: Any) -> None:
        self._worker.emit({
            "type": "event",
            "event": "keyboard_focus",
            "focus_state": enum_name(new_state),
        })


class _DeviceListener:
    def __init__(self, worker: "OmaTvMoteWorker") -> None:
        self._worker = worker

    def connection_lost(self, exception: Exception) -> None:
        self._worker.emit({
            "type": "event",
            "event": "disconnected",
            "reason": sanitize_text(exception, 256) or "Connection lost",
        })

    def connection_closed(self) -> None:
        self._worker.emit({
            "type": "event",
            "event": "disconnected",
            "reason": "Connection closed",
        })


class OmaTvMoteWorker:
    def __init__(self, loop: asyncio.AbstractEventLoop, emit_fn=None) -> None:
        self.loop = loop
        self._emit_fn = emit_fn
        self.storage: Any = None
        self.atv: Any = None
        self.active_config: Any = None
        self.discovered: Dict[str, Any] = {}
        self.avahi_hints: Dict[str, Dict[str, str]] = {}
        self.pairing: Any = None
        self.pairing_meta: Dict[str, Any] = {}
        self.last_artwork_id: Optional[str] = None
        self.artwork_dir: Path = resolve_artwork_dir()
        self.caster: AirPlayCastManager = AirPlayCastManager()
        self.fw_gate: UfwAuthGateManager = UfwAuthGateManager()
        self._cast_play_task: Optional[asyncio.Task[Any]] = None
        self._bg_tasks: set[asyncio.Task[Any]] = set()

    def emit(self, payload: Dict[str, Any]) -> None:
        if self._emit_fn is not None:
            self._emit_fn(payload)
            return
        sys.stdout.write(json.dumps(payload, separators=(",", ":"), ensure_ascii=False) + "\n")
        sys.stdout.flush()

    def schedule_task(self, coro: Any) -> None:
        task = self.loop.create_task(coro)
        self._bg_tasks.add(task)
        task.add_done_callback(self._bg_tasks.discard)

    async def ensure_storage(self) -> Any:
        if not PYATV_AVAILABLE:
            raise RuntimeError(f"pyatv is not available: {PYATV_IMPORT_ERROR}")
        if self.storage is None:
            self.storage = FileStorage.default_storage(self.loop)
            await self.storage.load()
        return self.storage

    async def handle_playstatus_update(self, playstatus: Any) -> None:
        if not self.atv:
            return
        app_info = None
        try:
            app_info = self.atv.metadata.app
        except Exception:
            pass
        self.emit({
            "type": "event",
            "event": "playing",
            "playing": serialize_playing(playstatus, app_info),
        })
        await self._maybe_fetch_artwork()

    async def _maybe_fetch_artwork(self, force: bool = False) -> Optional[str]:
        if not self.atv:
            return None
        try:
            feat = self.atv.features.get_feature(const.FeatureName.Artwork)
            if feat.state == const.FeatureState.Unsupported:
                return None
            art_id = getattr(self.atv.metadata, "artwork_id", None)
            if not force and art_id and art_id == self.last_artwork_id:
                return None
            artwork = await self.atv.metadata.artwork(width=256)
            if not artwork or not getattr(artwork, "bytes", None):
                if self.last_artwork_id is not None:
                    self.last_artwork_id = None
                    self.emit({"type": "event", "event": "artwork", "path": ""})
                return ""
            digest = hashlib.sha256(artwork.bytes).hexdigest()[:16]
            mime = sanitize_text(getattr(artwork, "mimetype", "image/png"), 64).lower()
            ext = ".jpg" if "jpeg" in mime or "jpg" in mime else ".png"
            out_path = self.artwork_dir / f"artwork_{digest}{ext}"
            if not out_path.exists():
                out_path.write_bytes(artwork.bytes)
            self.last_artwork_id = art_id or digest
            path_str = str(out_path)
            self.emit({"type": "event", "event": "artwork", "path": path_str})
            return path_str
        except Exception:
            return None

    async def cmd_about(self, req: Dict[str, Any]) -> Dict[str, Any]:
        return collect_about_info()

    async def cmd_readme(self, req: Dict[str, Any]) -> Dict[str, Any]:
        return collect_readme_info()

    async def cmd_ping(self, req: Dict[str, Any]) -> Dict[str, Any]:
        return {
            "pyatv_available": PYATV_AVAILABLE,
            "pyatv_version": getattr(const, "__version__", "") if PYATV_AVAILABLE else "",
            "connected": self.atv is not None,
            "device": serialize_config(self.active_config) if self.active_config else None,
        }

    async def cmd_scan(self, req: Dict[str, Any]) -> Dict[str, Any]:
        storage = await self.ensure_storage()
        raw_hosts = req.get("hosts") or []
        clean_hosts: List[str] = []
        for h in raw_hosts[:MAX_HOSTS]:
            valid = validate_host(str(h))
            if valid and valid not in clean_hosts:
                clean_hosts.append(valid)
        timeout = max(1, min(10, int(req.get("timeout") or 3)))

        # Use Avahi on Linux to discover all live LAN Apple TV / HomePod / AirPlay IPs + TXT hints
        avahi_hosts: List[str] = []
        if req.get("mdns", True):
            avahi_map = await discover_avahi_devices(timeout=min(3.0, float(timeout)))
            if avahi_map:
                self.avahi_hints = dict(avahi_map)
            avahi_hosts = list(avahi_map.keys())
            for ip in avahi_hosts:
                if ip not in clean_hosts and len(clean_hosts) < MAX_HOSTS:
                    clean_hosts.append(ip)

        found: List[Any] = []
        # Unicast scan every saved + Avahi-discovered host (bypasses multicast firewall issues)
        if clean_hosts:
            try:
                host_found = await pyatv.scan(
                    self.loop, timeout=timeout, hosts=clean_hosts, storage=storage
                )
                found.extend(host_found)
            except Exception:
                pass

        # Fallback to pyatv's built-in mDNS scan if Avahi wasn't available or returned nothing
        if req.get("mdns", True) and not avahi_hosts:
            try:
                mdns_found = await pyatv.scan(self.loop, timeout=timeout, storage=storage)
                found.extend(mdns_found)
            except Exception:
                pass

        active_addr = str(getattr(self.active_config, "address", "")) if self.active_config is not None else ""
        active_ident = str(getattr(self.active_config, "identifier", "")) if self.active_config is not None else ""
        dedup: Dict[str, Any] = {}
        for cfg in found:
            key = str(getattr(cfg, "identifier", "") or getattr(cfg, "address", ""))
            if not key:
                continue
            dedup[key] = cfg
            self.discovered[key] = cfg
            addr_key = str(getattr(cfg, "address", ""))
            if addr_key:
                self.discovered[addr_key] = cfg
            if self.active_config is not None and (
                (active_addr and addr_key == active_addr)
                or (active_ident and key == active_ident)
            ):
                self.active_config = cfg

        category_rank = {"apple_tv": 0, "homepod": 1, "mac": 2, "airplay": 3}
        devices = [
            serialize_config(c, self.avahi_hints.get(str(getattr(c, "address", ""))))
            for c in dedup.values()
        ]
        devices.sort(key=lambda d: (
            category_rank.get(d.get("category", "airplay"), 3),
            d.get("name", "").lower(),
            d.get("address", ""),
        ))
        return {"devices": devices, "avahi_hosts": avahi_hosts}

    async def _resolve_config(self, req: Dict[str, Any]) -> Any:
        storage = await self.ensure_storage()
        address = validate_host(str(req.get("address") or ""))
        identifier = sanitize_text(req.get("identifier") or "", 128).strip()

        if identifier and identifier in self.discovered:
            return self.discovered[identifier]
        if address and address in self.discovered:
            return self.discovered[address]

        scan_kwargs: Dict[str, Any] = {"timeout": 4, "storage": storage}
        if address:
            scan_kwargs["hosts"] = [address]
        if identifier:
            scan_kwargs["identifier"] = identifier

        configs = await pyatv.scan(self.loop, **scan_kwargs)
        if not configs:
            target = address or identifier or "device"
            raise RuntimeError(f"Apple TV not found at {target}")
        cfg = configs[0]
        if getattr(cfg, "identifier", None):
            self.discovered[str(cfg.identifier)] = cfg
        if getattr(cfg, "address", None):
            self.discovered[str(cfg.address)] = cfg
        return cfg

    async def _stop_cast_play_task(self) -> None:
        task = self._cast_play_task
        self._cast_play_task = None
        if task is not None and not task.done():
            task.cancel()
            try:
                await asyncio.wait_for(task, timeout=2.0)
            except (asyncio.CancelledError, Exception):
                pass

    async def _close_active(self) -> None:
        await self._stop_cast_play_task()
        if self.caster.active:
            try:
                await self.caster.stop()
            except Exception:
                pass
        if self.atv is not None:
            try:
                if getattr(self.atv, "push_updater", None):
                    self.atv.push_updater.stop()
            except Exception:
                pass
            try:
                res = self.atv.close()
                if asyncio.iscoroutine(res):
                    await res
                elif isinstance(res, set):
                    await asyncio.gather(*res, return_exceptions=True)
            except Exception:
                pass
            self.atv = None
            self.active_config = None
            self.last_artwork_id = None

    async def cmd_disconnect(self, req: Dict[str, Any]) -> Dict[str, Any]:
        await self._close_active()
        return {"connected": False}

    async def _collect_state(self) -> Dict[str, Any]:
        assert self.atv is not None
        features = serialize_features(self.atv.features)

        playing_data = serialize_playing(None)
        try:
            playing = await self.atv.metadata.playing()
            app_info = None
            try:
                app_info = self.atv.metadata.app
            except Exception:
                pass
            playing_data = serialize_playing(playing, app_info)
        except Exception:
            pass

        volume = None
        output_devices: List[Dict[str, str]] = []
        try:
            if features.get("Volume") in ("Available", "Unknown"):
                volume = round(float(self.atv.audio.volume), 1)
        except Exception:
            pass
        try:
            if features.get("OutputDevices") in ("Available", "Unknown"):
                output_devices = [
                    {
                        "name": sanitize_text(getattr(d, "name", ""), 128),
                        "identifier": sanitize_text(getattr(d, "identifier", ""), 128),
                    }
                    for d in (self.atv.audio.output_devices or [])
                ]
        except Exception:
            pass

        power_state = "Unknown"
        try:
            if features.get("PowerState") in ("Available", "Unknown"):
                power_state = enum_name(self.atv.power.power_state)
        except Exception:
            pass

        keyboard_focus = "Unknown"
        keyboard_text = ""
        keyboard_transport = self._detect_keyboard_transport(features)
        try:
            if features.get("TextFocusState") in ("Available", "Unknown"):
                keyboard_focus = enum_name(self.atv.keyboard.text_focus_state)
            if features.get("TextGet") in ("Available", "Unknown"):
                txt = await self.atv.keyboard.text_get()
                keyboard_text = sanitize_text(txt, MAX_TEXT_LEN) if txt is not None else ""
        except Exception:
            pass

        artwork_path = await self._maybe_fetch_artwork(force=True) or ""

        http_info: Dict[str, Any] = {}
        try:
            addr = str(getattr(self.active_config, "address", "") or "")
            airplay_port = 7000
            for svc in getattr(self.active_config, "services", []) or []:
                if enum_name(getattr(svc, "protocol", None)) == "AirPlay" and getattr(svc, "port", None):
                    airplay_port = int(svc.port)
                    break
            if addr:
                http_info = await probe_airplay_http_info(addr, port=airplay_port, timeout=1.5)
        except Exception:
            http_info = {}

        return {
            "connected": True,
            "device": serialize_config(
                self.active_config,
                self.avahi_hints.get(str(getattr(self.active_config, "address", ""))),
                http_info=http_info,
            ),
            "features": features,
            "playing": playing_data,
            "artwork": artwork_path,
            "volume": volume,
            "output_devices": output_devices,
            "power_state": power_state,
            "keyboard_focus": keyboard_focus,
            "keyboard_text": keyboard_text,
            "keyboard_transport": keyboard_transport,
        }

    async def cmd_connect(self, req: Dict[str, Any]) -> Dict[str, Any]:
        storage = await self.ensure_storage()
        await storage.load()
        await self._close_active()

        cfg = await self._resolve_config(req)
        # Ensure stored credentials (e.g. freshly paired AirPlay/Companion) are applied to cfg
        try:
            settings = await storage.get_settings(cfg)
            cfg.apply(settings)
        except Exception:
            pass
        protocol = parse_protocol(req.get("protocol"))
        atv = await pyatv.connect(cfg, self.loop, protocol=protocol, storage=storage)
        self.atv = atv
        self.active_config = cfg

        # Attach live listeners
        try:
            atv.listener = _DeviceListener(self)
        except Exception:
            pass
        try:
            atv.audio.listener = _AudioListener(self)
        except Exception:
            pass
        try:
            atv.power.listener = _PowerListener(self)
        except Exception:
            pass
        try:
            atv.keyboard.listener = _KeyboardListener(self)
        except Exception:
            pass
        try:
            if atv.features.in_state(
                [const.FeatureState.Available, const.FeatureState.Unknown],
                const.FeatureName.PushUpdates,
            ):
                atv.push_updater.listener = _PushListener(self)
                atv.push_updater.start()
        except Exception:
            pass

        return await self._collect_state()

    async def cmd_refresh(self, req: Dict[str, Any]) -> Dict[str, Any]:
        if not self.atv:
            return {"connected": False}
        # Refresh mDNS/Avahi name & config for the active host so renames (About -> Name) appear immediately
        if self.active_config is not None:
            addr = str(getattr(self.active_config, "address", "") or "")
            if addr:
                try:
                    storage = await self.ensure_storage()
                    avahi_map = await discover_avahi_devices(timeout=1.5)
                    if addr in avahi_map:
                        self.avahi_hints[addr] = avahi_map[addr]
                    fresh = await pyatv.scan(self.loop, timeout=2, hosts=[addr], storage=storage)
                    if fresh:
                        self.active_config = fresh[0]
                        self.discovered[addr] = fresh[0]
                        ident = str(getattr(fresh[0], "identifier", "") or "")
                        if ident:
                            self.discovered[ident] = fresh[0]
                except Exception:
                    pass
        return await self._collect_state()

    def _require_connected(self) -> Any:
        if not self.atv:
            raise RuntimeError("Not connected to an Apple TV")
        return self.atv

    async def cmd_remote(self, req: Dict[str, Any]) -> Dict[str, Any]:
        atv = self._require_connected()
        action = sanitize_text(req.get("action") or "", 64).strip().lower()
        input_action = parse_input_action(str(req.get("input_action") or "SingleTap"))
        rc = atv.remote_control

        action_with_input = {
            "up": rc.up,
            "down": rc.down,
            "left": rc.left,
            "right": rc.right,
            "select": rc.select,
            "menu": rc.menu,
            "home": rc.home,
        }
        simple_actions = {
            "home_hold": rc.home_hold,
            "top_menu": rc.top_menu,
            "control_center": rc.control_center,
            "guide": rc.guide,
            "screensaver": rc.screensaver,
            "channel_up": rc.channel_up,
            "channel_down": rc.channel_down,
            "play": rc.play,
            "pause": rc.pause,
            "play_pause": rc.play_pause,
            "stop": rc.stop,
            "next": rc.next,
            "previous": rc.previous,
        }

        if action in action_with_input:
            await action_with_input[action](action=input_action)
        elif action in simple_actions:
            await simple_actions[action]()
        elif action == "skip_forward":
            seconds = float(req.get("seconds") or 0.0)
            await rc.skip_forward(time_interval=max(0.0, min(600.0, seconds)))
        elif action == "skip_backward":
            seconds = float(req.get("seconds") or 0.0)
            await rc.skip_backward(time_interval=max(0.0, min(600.0, seconds)))
        elif action == "set_position":
            pos = max(0, int(req.get("position") or 0))
            await rc.set_position(pos)
        elif action == "set_repeat":
            state = parse_repeat_state(str(req.get("repeat") or ""))
            if state is None:
                raise ValueError("Invalid repeat state (use Off, Track, All)")
            await rc.set_repeat(state)
        elif action == "set_shuffle":
            state = parse_shuffle_state(str(req.get("shuffle") or ""))
            if state is None:
                raise ValueError("Invalid shuffle state (use Off, Albums, Songs)")
            await rc.set_shuffle(state)
        elif action == "volume_up":
            await self._step_volume(+5.0)
        elif action == "volume_down":
            await self._step_volume(-5.0)
        else:
            raise ValueError(f"Unsupported remote action: {action}")

        return {"action": action}

    async def _step_volume(self, delta: float) -> Optional[float]:
        atv = self._require_connected()
        audio = atv.audio
        rc = atv.remote_control
        step_fn = audio.volume_up if delta > 0 else audio.volume_down
        rc_fn = rc.volume_up if delta > 0 else rc.volume_down
        feat_name = const.FeatureName.VolumeUp if delta > 0 else const.FeatureName.VolumeDown

        try:
            feat = atv.features.get_feature(feat_name)
            if feat.state in (const.FeatureState.Available, const.FeatureState.Unknown):
                await step_fn()
                try:
                    return round(float(audio.volume), 1)
                except Exception:
                    return None
        except Exception:
            pass

        # Fallback: step via SetVolume when discrete VolumeUp/Down is unavailable (e.g. Apple TV 3)
        try:
            set_feat = atv.features.get_feature(const.FeatureName.SetVolume)
            if set_feat.state in (const.FeatureState.Available, const.FeatureState.Unknown):
                current = float(audio.volume)
                target = max(0.0, min(100.0, round(current + delta, 1)))
                await audio.set_volume(target)
                self.emit({"type": "event", "event": "volume", "volume": target})
                return target
        except Exception:
            pass

        await rc_fn()
        return None

    async def cmd_audio(self, req: Dict[str, Any]) -> Dict[str, Any]:
        atv = self._require_connected()
        op = sanitize_text(req.get("op") or "get", 32).strip().lower()
        audio = atv.audio
        if op == "set_volume":
            level = max(0.0, min(100.0, float(req.get("level") or 0.0)))
            await audio.set_volume(level)
            self.emit({"type": "event", "event": "volume", "volume": round(level, 1)})
        elif op == "volume_up":
            await self._step_volume(+5.0)
        elif op == "volume_down":
            await self._step_volume(-5.0)
        elif op == "add_output":
            devices = [sanitize_text(d, 128) for d in (req.get("devices") or []) if str(d).strip()]
            if not devices:
                raise ValueError("No output devices provided")
            await audio.add_output_devices(*devices)
        elif op == "remove_output":
            devices = [sanitize_text(d, 128) for d in (req.get("devices") or []) if str(d).strip()]
            if not devices:
                raise ValueError("No output devices provided")
            await audio.remove_output_devices(*devices)
        elif op == "set_output":
            devices = [sanitize_text(d, 128) for d in (req.get("devices") or []) if str(d).strip()]
            if not devices:
                raise ValueError("No output devices provided")
            await audio.set_output_devices(*devices)
        elif op != "get":
            raise ValueError(f"Unsupported audio op: {op}")

        vol = None
        try:
            vol = round(float(audio.volume), 1)
        except Exception:
            pass
        out_devs = []
        try:
            out_devs = [
                {
                    "name": sanitize_text(getattr(d, "name", ""), 128),
                    "identifier": sanitize_text(getattr(d, "identifier", ""), 128),
                }
                for d in (audio.output_devices or [])
            ]
        except Exception:
            pass
        return {"volume": vol, "output_devices": out_devs}

    async def cmd_power(self, req: Dict[str, Any]) -> Dict[str, Any]:
        atv = self._require_connected()
        op = sanitize_text(req.get("op") or "get", 32).strip().lower()
        if op == "turn_on":
            await atv.power.turn_on(await_new_state=False)
        elif op == "turn_off":
            await atv.power.turn_off(await_new_state=False)
        elif op != "get":
            raise ValueError(f"Unsupported power op: {op}")
        state = "Unknown"
        try:
            state = enum_name(atv.power.power_state)
        except Exception:
            pass
        return {"power_state": state}

    def _find_dmap_apple_tv(self, atv: Any) -> Any:
        """Locate underlying BaseDmapAppleTV from pyatv facade when connected via DMAP (Gen 2/3)."""
        rc = getattr(atv, "remote_control", None)
        if rc is None:
            return None
        direct = getattr(rc, "apple_tv", None)
        if direct is not None and hasattr(direct, "daap"):
            return direct
        # Facade wraps protocol implementations in _interfaces
        interfaces = getattr(rc, "_interfaces", None)
        if isinstance(interfaces, dict):
            for impl in interfaces.values():
                cand = getattr(impl, "apple_tv", None)
                if cand is not None and hasattr(cand, "daap"):
                    return cand
        return None

    def _detect_keyboard_transport(self, features: Dict[str, str]) -> str:
        if features.get("TextSet") in ("Available", "Unknown") or features.get("TextAppend") in ("Available", "Unknown"):
            return "companion"
        if self.atv is not None and self._find_dmap_apple_tv(self.atv) is not None and dmap_tags is not None:
            return "dacp_experimental"
        return "unavailable"

    async def _dmap_send_text(self, dmap_atv: Any, text: str, submit: bool = False) -> None:
        if dmap_tags is None:
            raise RuntimeError("DMAP tag encoder unavailable")
        payload = dmap_tags.string_tag("cmte", text)
        await dmap_atv.controlprompt_data(payload)
        if submit:
            await dmap_atv.controlprompt_cmd("select")

    async def cmd_keyboard(self, req: Dict[str, Any]) -> Dict[str, Any]:
        atv = self._require_connected()
        op = sanitize_text(req.get("op") or "get", 32).strip().lower()
        text = sanitize_text(req.get("text") or "", MAX_TEXT_LEN)
        features = serialize_features(atv.features)
        transport = self._detect_keyboard_transport(features)
        kb = atv.keyboard

        if transport == "companion":
            if op == "append":
                await kb.text_append(text)
            elif op == "set":
                await kb.text_set(text)
            elif op == "clear":
                await kb.text_clear()
            elif op == "submit":
                await kb.text_set(text)
                try:
                    await atv.remote_control.select()
                except Exception:
                    pass
            elif op != "get":
                raise ValueError(f"Unsupported keyboard op: {op}")

            current_text = ""
            focus_state = "Unknown"
            try:
                focus_state = enum_name(kb.text_focus_state)
            except Exception:
                pass
            try:
                got = await kb.text_get()
                current_text = sanitize_text(got, MAX_TEXT_LEN) if got is not None else ""
            except Exception:
                pass
            return {
                "keyboard_focus": focus_state,
                "keyboard_text": current_text,
                "keyboard_transport": transport,
            }

        if transport == "dacp_experimental":
            dmap_atv = self._find_dmap_apple_tv(atv)
            if dmap_atv is None:
                raise RuntimeError("DMAP session unavailable")
            if op in ("set", "append"):
                await self._dmap_send_text(dmap_atv, text, submit=False)
            elif op == "submit":
                await self._dmap_send_text(dmap_atv, text, submit=True)
            elif op == "clear":
                await self._dmap_send_text(dmap_atv, "", submit=False)
            elif op != "get":
                raise ValueError(f"Unsupported keyboard op: {op}")
            return {
                "keyboard_focus": "Unknown",
                "keyboard_text": text if op in ("set", "append", "submit") else "",
                "keyboard_transport": transport,
            }

        raise RuntimeError(
            "Virtual keyboard unavailable on this device. For Apple TV HD/4K, pair the Companion protocol under Config or Devices & Pair."
        )

    async def cmd_touch(self, req: Dict[str, Any]) -> Dict[str, Any]:
        atv = self._require_connected()
        op = sanitize_text(req.get("op") or "click", 32).strip().lower()
        touch = atv.touch
        if op == "swipe":
            sx = max(0, min(1000, int(req.get("start_x", 500))))
            sy = max(0, min(1000, int(req.get("start_y", 500))))
            ex = max(0, min(1000, int(req.get("end_x", 500))))
            ey = max(0, min(1000, int(req.get("end_y", 500))))
            dur = max(20, min(3000, int(req.get("duration_ms", 200))))
            await touch.swipe(sx, sy, ex, ey, dur)
        elif op == "click":
            ia = parse_input_action(str(req.get("input_action") or "SingleTap"))
            await touch.click(ia)
        elif op == "action":
            x = max(0, min(1000, int(req.get("x", 500))))
            y = max(0, min(1000, int(req.get("y", 500))))
            mode = parse_touch_action(str(req.get("mode") or "Click"))
            await touch.action(x, y, mode)
        else:
            raise ValueError(f"Unsupported touch op: {op}")
        return {"op": op}

    async def cmd_apps(self, req: Dict[str, Any]) -> Dict[str, Any]:
        atv = self._require_connected()
        op = sanitize_text(req.get("op") or "list", 32).strip().lower()
        if op == "list":
            apps = await atv.apps.app_list()
            items = [
                {
                    "name": sanitize_text(getattr(a, "name", ""), 128),
                    "identifier": sanitize_text(getattr(a, "identifier", ""), 256),
                }
                for a in (apps or [])
            ]
            items.sort(key=lambda x: x["name"].lower())
            return {"apps": items}
        if op == "launch":
            target = sanitize_text(req.get("target") or "", 512).strip()
            if not target or not SAFE_BUNDLE_RE.match(target):
                raise ValueError("Invalid app bundle ID or URL")
            await atv.apps.launch_app(target)
            return {"launched": target}
        raise ValueError(f"Unsupported apps op: {op}")

    async def cmd_accounts(self, req: Dict[str, Any]) -> Dict[str, Any]:
        atv = self._require_connected()
        op = sanitize_text(req.get("op") or "list", 32).strip().lower()
        if op == "list":
            accounts = await atv.user_accounts.account_list()
            items = [
                {
                    "name": sanitize_text(getattr(a, "name", ""), 128),
                    "identifier": sanitize_text(getattr(a, "identifier", ""), 256),
                }
                for a in (accounts or [])
            ]
            return {"accounts": items}
        if op == "switch":
            account_id = sanitize_text(req.get("account_id") or "", 256).strip()
            if not account_id:
                raise ValueError("Account ID is required")
            await atv.user_accounts.switch_account(account_id)
            return {"switched": account_id}
        raise ValueError(f"Unsupported accounts op: {op}")

    async def cmd_stream(self, req: Dict[str, Any]) -> Dict[str, Any]:
        atv = self._require_connected()
        op = sanitize_text(req.get("op") or "", 32).strip().lower()
        if op == "play_url":
            url = validate_url(str(req.get("url") or ""))
            if not url:
                raise ValueError("Valid http:// or https:// URL is required")
            kwargs: Dict[str, Any] = {}
            if req.get("position") is not None:
                kwargs["position"] = max(0, int(req["position"]))
            await self._stop_cast_play_task()
            play_task = asyncio.create_task(atv.stream.play_url(url, **kwargs))
            self._cast_play_task = play_task
            done, _ = await asyncio.wait({play_task}, timeout=2.0)
            if play_task in done:
                self._cast_play_task = None
                exc = play_task.exception() if not play_task.cancelled() else None
                if exc is not None:
                    raise exc
            return {"streaming": url}
        if op == "stream_file":
            file_path = sanitize_text(req.get("file_path") or "", 1024).strip()
            p = Path(file_path).expanduser()
            if not file_path or not p.is_file():
                raise ValueError("Local file does not exist")
            await self._stop_cast_play_task()
            play_task = asyncio.create_task(atv.stream.stream_file(str(p)))
            self._cast_play_task = play_task
            done, _ = await asyncio.wait({play_task}, timeout=1.5)
            if play_task in done:
                self._cast_play_task = None
                exc = play_task.exception() if not play_task.cancelled() else None
                if exc is not None:
                    raise exc
            return {"streaming": str(p)}
        if op == "close":
            await self._stop_cast_play_task()
            await atv.stream.close()
            return {"closed": True}
        raise ValueError(f"Unsupported stream op: {op}")

    async def _close_pairing(self) -> None:
        if self.pairing is not None:
            try:
                await self.pairing.close()
            except Exception:
                pass
            self.pairing = None
            self.pairing_meta = {}

    async def cmd_pair_begin(self, req: Dict[str, Any]) -> Dict[str, Any]:
        storage = await self.ensure_storage()
        await self._close_pairing()

        cfg = await self._resolve_config(req)
        protocol = parse_protocol(req.get("protocol"))
        if protocol is None:
            raise ValueError("Protocol is required (DMAP, Companion, AirPlay, MRP, RAOP)")

        remote_name = sanitize_text(req.get("remote_name") or "OmaTVMote", 64).strip() or "OmaTVMote"
        pairing = await pyatv.pair(
            cfg, protocol, self.loop, storage=storage, name=remote_name
        )
        await pairing.begin()
        self.pairing = pairing
        self.pairing_meta = {
            "address": sanitize_text(getattr(cfg, "address", ""), 128),
            "name": sanitize_text(getattr(cfg, "name", ""), 128),
            "protocol": enum_name(protocol),
            "device_provides_pin": bool(pairing.device_provides_pin),
        }
        result = dict(self.pairing_meta)
        if not pairing.device_provides_pin:
            # For DMAP / host-provided PIN, choose a clean 4-digit PIN for user to enter on Apple TV
            pin_code = sanitize_text(req.get("pin") or "1234", 8).strip()
            if not re.match(r"^\d{4}$", pin_code):
                pin_code = "1234"
            pairing.pin(int(pin_code))
            result["generated_pin"] = pin_code
        return result

    async def cmd_pair_finish(self, req: Dict[str, Any]) -> Dict[str, Any]:
        storage = await self.ensure_storage()
        if self.pairing is None:
            raise RuntimeError("No active pairing session")
        try:
            if self.pairing.device_provides_pin:
                pin_raw = sanitize_text(req.get("pin") or "", 16).strip()
                if not re.match(r"^\d{4,6}$", pin_raw):
                    raise ValueError("Enter the 4-digit PIN displayed on your Apple TV")
                self.pairing.pin(int(pin_raw))
            await self.pairing.finish()
            paired = bool(self.pairing.has_paired)
            if paired:
                await storage.save()
                await storage.load()
                # Clear cached discovered configs so next connect loads fresh stored credentials
                self.discovered.clear()
            meta = dict(self.pairing_meta)
            meta["paired"] = paired
            return meta
        finally:
            await self._close_pairing()

    async def cmd_pair_cancel(self, req: Dict[str, Any]) -> Dict[str, Any]:
        await self._close_pairing()
        return {"cancelled": True}

    async def cmd_forget_device(self, req: Dict[str, Any]) -> Dict[str, Any]:
        storage = await self.ensure_storage()
        cfg = self.active_config
        if cfg is None or (req.get("address") and str(getattr(cfg, "address", "")) != str(req.get("address"))):
            cfg = await self._resolve_config(req)
        settings = await storage.get_settings(cfg)
        removed = bool(await storage.remove_settings(settings))
        await storage.save()
        addr = sanitize_text(getattr(cfg, "address", ""), 128)
        name = sanitize_text(getattr(cfg, "name", ""), 128)
        if self.active_config is not None and str(getattr(self.active_config, "address", "")) == addr:
            await self._close_active()
        return {"removed": removed, "address": addr, "name": name}

    async def cmd_cast_sources(self, req: Dict[str, Any]) -> Dict[str, Any]:
        addr = str(getattr(self.active_config, "address", "") or "") if self.active_config else ""
        port = int(req.get("port") or DEFAULT_CAST_PORT)
        data = list_hyprland_cast_sources(target_ip=addr, port=port)
        data["firewall"]["authorized"] = self.fw_gate.is_alive()
        data["cast"] = self.caster.state()
        return data

    async def cmd_firewall_status(self, req: Dict[str, Any]) -> Dict[str, Any]:
        addr = str(getattr(self.active_config, "address", "") or "") if self.active_config else ""
        lan_ip = detect_local_lan_ip(addr or "10.0.1.1")
        port = int(req.get("port") or DEFAULT_CAST_PORT)
        return {"firewall": self.fw_gate.state(lan_ip=lan_ip, port=port)}

    async def cmd_firewall_auth(self, req: Dict[str, Any]) -> Dict[str, Any]:
        addr = str(getattr(self.active_config, "address", "") or "") if self.active_config else ""
        lan_ip = detect_local_lan_ip(addr or "10.0.1.1")
        subnet = str(req.get("subnet") or (".".join(lan_ip.split(".")[:3]) + ".0/24"))
        port = int(req.get("port") or DEFAULT_CAST_PORT)
        fw = await self.fw_gate.authorize(subnet=subnet, port=port)
        return {"firewall": fw}

    async def cmd_firewall_open(self, req: Dict[str, Any]) -> Dict[str, Any]:
        fw = await self.fw_gate.apply_open()
        return {"firewall": fw}

    async def cmd_firewall_cancel(self, req: Dict[str, Any]) -> Dict[str, Any]:
        fw = await self.fw_gate.cancel()
        fw["authorized"] = False
        return {"firewall": fw}

    async def cmd_cast_status(self, req: Dict[str, Any]) -> Dict[str, Any]:
        return {"cast": self.caster.state()}

    async def cmd_cast_start(self, req: Dict[str, Any]) -> Dict[str, Any]:
        atv = self._require_connected()
        addr = str(getattr(self.active_config, "address", "") or "") if self.active_config else ""
        target = str(req.get("target") or "portal")
        label = str(req.get("label") or target)
        fps = int(req.get("fps") or 30)
        audio = bool(req.get("audio", False))
        port = int(req.get("port") or DEFAULT_CAST_PORT)

        await self._stop_cast_play_task()
        cast_state = await self.caster.start(
            target=target,
            label=label,
            atv_address=addr or "10.0.1.1",
            fps=fps,
            audio=audio,
            port=port,
            source_meta=req.get("source_meta") if isinstance(req.get("source_meta"), dict) else None,
        )

        # pyatv's play_url() stays open for the entire playback duration; run it in the background
        # while waiting briefly to catch any immediate auth/connection errors.
        async def _run_play() -> None:
            await atv.stream.play_url(cast_state["stream_url"], position=0)

        play_task = asyncio.create_task(_run_play())
        self._cast_play_task = play_task

        done, _ = await asyncio.wait({play_task}, timeout=2.0)
        if play_task in done:
            self._cast_play_task = None
            exc = play_task.exception() if not play_task.cancelled() else None
            await self.caster.stop()
            if exc is not None:
                raise RuntimeError(
                    f"Apple TV rejected AirPlay stream URL ({exc}). "
                    f"Make sure AirPlay is paired and TCP port {port} is open from your LAN."
                ) from exc
            raise RuntimeError(
                f"Apple TV closed the AirPlay stream immediately — check that LAN TCP port {port} is open in UFW."
            )

        def _on_play_done(t: asyncio.Task[Any]) -> None:
            if self._cast_play_task is t:
                self._cast_play_task = None
            err_msg = ""
            if not t.cancelled():
                try:
                    exc = t.exception()
                    if exc is not None:
                        err_msg = sanitize_text(exc, 240)
                except Exception:
                    pass
            async def _cleanup() -> None:
                st = await self.caster.stop()
                self.emit({"type": "event", "event": "cast", "cast": st, "error": err_msg})
            self.schedule_task(_cleanup())

        play_task.add_done_callback(_on_play_done)
        self.emit({"type": "event", "event": "cast", "cast": cast_state})
        return {"cast": cast_state}

    async def cmd_cast_stop(self, req: Dict[str, Any]) -> Dict[str, Any]:
        await self._stop_cast_play_task()
        cast_state = await self.caster.stop()
        if self.atv is not None:
            try:
                await self.atv.stream.close()
            except Exception:
                pass
        self.emit({"type": "event", "event": "cast", "cast": cast_state})
        return {"cast": cast_state}

    async def dispatch(self, req: Dict[str, Any]) -> Dict[str, Any]:
        req_id = req.get("id")
        cmd = sanitize_text(req.get("cmd") or "", 64).strip().lower()
        handlers = {
            "ping": self.cmd_ping,
            "about": self.cmd_about,
            "readme": self.cmd_readme,
            "scan": self.cmd_scan,
            "connect": self.cmd_connect,
            "disconnect": self.cmd_disconnect,
            "refresh": self.cmd_refresh,
            "remote": self.cmd_remote,
            "audio": self.cmd_audio,
            "power": self.cmd_power,
            "keyboard": self.cmd_keyboard,
            "touch": self.cmd_touch,
            "apps": self.cmd_apps,
            "accounts": self.cmd_accounts,
            "stream": self.cmd_stream,
            "cast_sources": self.cmd_cast_sources,
            "cast_start": self.cmd_cast_start,
            "cast_stop": self.cmd_cast_stop,
            "cast_status": self.cmd_cast_status,
            "firewall_status": self.cmd_firewall_status,
            "firewall_auth": self.cmd_firewall_auth,
            "firewall_open": self.cmd_firewall_open,
            "firewall_cancel": self.cmd_firewall_cancel,
            "pair_begin": self.cmd_pair_begin,
            "pair_finish": self.cmd_pair_finish,
            "pair_cancel": self.cmd_pair_cancel,
            "forget_device": self.cmd_forget_device,
        }
        handler = handlers.get(cmd)
        if handler is None:
            return {
                "type": "response",
                "id": req_id,
                "cmd": cmd,
                "ok": False,
                "error": f"Unknown command: {cmd}",
            }
        try:
            data = await handler(req)
            return {
                "type": "response",
                "id": req_id,
                "cmd": cmd,
                "ok": True,
                "data": data,
            }
        except Exception as exc:
            return {
                "type": "response",
                "id": req_id,
                "cmd": cmd,
                "ok": False,
                "error": sanitize_text(exc, 400) or exc.__class__.__name__,
            }

    async def shutdown(self) -> None:
        await self.fw_gate.cancel()
        await self.caster.stop()
        await self._close_pairing()
        await self._close_active()


async def serve_stdio() -> int:
    loop = asyncio.get_running_loop()
    # Suppress noisy background task tracebacks from pyatv's internal knock/mDNS probes
    loop.set_exception_handler(lambda _loop, _ctx: None)
    worker = OmaTvMoteWorker(loop)
    worker.emit({
        "type": "ready",
        "pyatv_available": PYATV_AVAILABLE,
        "pyatv_version": getattr(const, "__version__", "") if PYATV_AVAILABLE else "",
        "error": PYATV_IMPORT_ERROR,
    })

    reader = asyncio.StreamReader()
    protocol = asyncio.StreamReaderProtocol(reader)
    await loop.connect_read_pipe(lambda: protocol, sys.stdin)

    try:
        while True:
            raw = await reader.readline()
            if not raw:
                break
            line = raw.decode("utf-8", errors="replace").strip()
            if not line:
                continue
            try:
                req = json.loads(line)
                if not isinstance(req, dict):
                    raise ValueError("Request must be a JSON object")
            except Exception as exc:
                worker.emit({
                    "type": "response",
                    "id": None,
                    "cmd": "",
                    "ok": False,
                    "error": f"Invalid JSON: {exc}",
                })
                continue

            if req.get("cmd") == "quit":
                worker.emit({"type": "response", "id": req.get("id"), "cmd": "quit", "ok": True, "data": {}})
                break

            resp = await worker.dispatch(req)
            worker.emit(resp)
    finally:
        await worker.shutdown()
    return 0


async def run_once(raw_json: str) -> int:
    loop = asyncio.get_running_loop()
    loop.set_exception_handler(lambda _loop, _ctx: None)
    worker = OmaTvMoteWorker(loop)
    try:
        req = json.loads(raw_json)
        if not isinstance(req, dict):
            raise ValueError("Payload must be a JSON object")
        resp = await worker.dispatch(req)
        worker.emit(resp)
        return 0 if resp.get("ok") else 1
    except Exception as exc:
        worker.emit({"type": "response", "id": None, "cmd": "", "ok": False, "error": str(exc)})
        return 1
    finally:
        await worker.shutdown()


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="OmaTVMote pyatv worker")
    parser.add_argument("--once", metavar="JSON", help="Execute one JSON command and exit")
    parser.add_argument("--serve", action="store_true", help="Serve NDJSON over stdin/stdout (default)")
    args = parser.parse_args(argv)

    try:
        if args.once:
            return asyncio.run(run_once(args.once))
        return asyncio.run(serve_stdio())
    except KeyboardInterrupt:
        return 0
    except Exception:
        traceback.print_exc(file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
