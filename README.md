# OmaTVMote (`moo.omatvmote`)

A floating **Apple TV & AirPlay remote control surface** for the [Omarchy](https://omarchy.org/) desktop shell (`bar-widget` + `panel` + `service`), powered by [`pyatv`](https://pyatv.dev/).

Built as a **moolab / DIL** project (`DIL-A3731`) by Jason Benjamin Ziegler Sr, OmaTVMote brings full physical-remote parity, live computer-to-TV keyboard passthrough, multi-device LAN discovery, AirPlay streaming, hardware telemetry, and scriptable `omarchy-shell` IPC control into a single theme-following Quickshell window.

---

## What It Is For

Controlling Apple TVs (from legacy Apple TV 2nd/3rd Gen up through Apple TV 4K 3rd Gen) and AirPlay audio devices (HomePod / HomePod mini) directly from your Omarchy Linux desktop — using your mouse, keyboard (`Arrow` or `Vi` navigation), your PC keyboard for Apple TV text fields, or automated shell/agent commands via `omarchy-shell`.

---

## Tested Apple TV & AirPlay Models

Models verified live against `pyatv 0.18.0` on a local LAN (`10.0.1.0/24`):

| Model | Model ID | OS Tested | Protocols Tested | Verified Capabilities |
|---|---|---|---|---|
| **Apple TV 3rd Gen (Rev A)** | `AppleTV3,2` | Legacy `8.4.4` (Build `12H1006`) | DMAP (paired), AirPlay, RAOP | Full Apple Remote Gen 2/3 profile, D-Pad (`Up`/`Down`/`Left`/`Right`/`Select`), `Menu`/`TopMenu`, Volume/`SetVolume` step fallback, AirPlay `PlayUrl`/`StreamFile`, live hardware/build telemetry, experimental DACP `cmte` keyboard fallback |
| **Apple TV 4K (2nd Gen)** | `AppleTV11,1` | `tvOS 27.2.1` | Companion (paired), AirPlay (paired), RAOP | Full 2-step Companion & AirPlay PIN pairing (`srptools<2` + compat shim), Siri Remote (2nd Gen) profile, 68 features, Power (`On`/`Off`), D-Pad & Touchpad, Control Center, App Switcher, Apps/Accounts, Live Keyboard Passthrough (`keyboardTransport: companion`, **Append** mode confirmed live), Live Hyprland Window/Monitor AirPlay HLS Casting (tvOS 26/27+ PTP + RCS `POST /command` play-queue), Device Info JSON |
| **Apple TV 4K (3rd Gen)** | `AppleTV14,1` | `tvOS 27.2.1` | Companion, AirPlay, RAOP | Avahi + `pyatv` LAN discovery, hardware specs/model identification (`Siri Remote 3rd Gen` profile), AirPlay telemetry; ready for 2-step Companion PIN pairing |
| **HomePod (1st Gen)** | `AudioAccessory1,1` | `tvOS 27.2.1` | AirPlay, Companion, RAOP | LAN discovery, amber HomePod differentiation badge, HomePod Audio Mode (hides TV Clickpad) |
| **HomePod mini** | `AudioAccessory5,1` | `tvOS 27.2.1` | AirPlay, Companion, RAOP | LAN discovery, amber HomePod differentiation badge, HomePod Audio Mode |

> **Untested / Supported by Profile:** Apple TV 2nd Gen (`AppleTV2,1`), Apple TV 3rd Gen (`AppleTV3,1`), Apple TV HD 4th Gen (`AppleTV5,3`), and Apple TV 4K 1st Gen (`AppleTV6,2`) have full hardware spec entries and dedicated remote profiles (`Apple Remote` / `Siri Remote 1st Gen`), awaiting live hardware verification.

---

## What It Does

### Top Bar & Global Header
- **Bar Widget (`moo.omatvmote`):** Shows live connection & playback status in the Omarchy top bar; click to toggle the floating window.
- **Quick Device Selector Dropdown:** Switch between discovered LAN devices with color-coded hardware badges (**Apple TV**, **HomePod**, **Mac / AirPlay**) and online counts.
- **Hardware Specs Subtitle + Click-to-Copy:** Displays the active device's generation, release year, SoC, video/HDR capability, RAM, OS version, model ID, and MAC address with a standardized click-to-copy icon (`󰆏` → green `󰄬` for 1.5s via `Quickshell.clipboardText`).
- **Live Keyboard Passthrough (`Type to TV` / `Shift+T`):** Captures your computer keystrokes and streams them straight into Apple TV text fields (iTunes/Apple Account sign-in, search bars, custom device names) just like the iOS Apple TV Remote app:
  - **Apple TV HD (4th Gen) & 4K (1st–3rd Gen):** Full tvOS Companion RTI keyboard with automatic focus detection (`keyboardFocus: Focused`) that pops open the Live Type bar automatically.
  - **Apple TV 2nd / 3rd Gen (Legacy DMAP):** Experimental DACP `cmte` text-prompt passthrough fallback.
- **Header Quick Actions:** `Scan`, `Type to TV`, `Keys ON/OFF` (remote keyboard capture toggle), `Wake/Sleep`, `Refresh`, `Connect/Disconnect`, and UI zoom (`−`/`+`, `75%–150%`).

### Top-Level Tabs (`Controls` | `Config` | `About` | `Readme`)

#### 1. `Controls` Tab
- **`Remote` Subtab — Generation-Accurate Physical Remote Profiles:**
  - **Apple TV 2nd / 3rd Gen** (`AppleTV2,1`, `AppleTV3,1`, `AppleTV3,2`): `Apple Remote · Gen 2/3 (DMAP)` — solid D-Pad arrows (`▲▼◀▶`), `Menu` + `Main Menu`, classic rewind/fast-forward skip, hides unsupported tvOS-only buttons.
  - **Apple TV HD (4th Gen) & 4K (1st Gen)** (`AppleTV5,3`, `AppleTV6,2`): `Siri Remote (1st Gen) · tvOS` — D-Pad + Touchpad toggle, `Menu` key icon matching the black-glass remote, `TV / Home`, `Control Ctr`, `Power`, `Switcher`, `Guide`, `Saver`, numbered skip icons.
  - **Apple TV 4K (2nd Gen & 3rd Gen+)** (`AppleTV11,1`, `AppleTV14,1`): `Siri Remote (2nd/3rd Gen) · tvOS` — Clickpad ring chevrons + Touchpad swipe/click surface, `<` `Back / Menu`, `TV / Home`, `Control Ctr`, `Wake/Sleep TV`, `Switcher`, `Guide`, `Saver`, `⏯` Play/Pause, numbered `10`/`15`/`30` skip icons, and diagonal-slash `Mute`.
  - **HomePod / HomePod mini:** Automatically switches to **HomePod Audio Mode** (hides the TV Clickpad column, keeps Playback & Transport, Audio & Volume, Repeat/Shuffle).
  - **Inline Companion Pairing Prompt:** When an unpaired tvOS Apple TV is selected, an inline banner offers 1-click **Pair Companion Now** + 4-digit PIN entry and auto-reconnects once paired to unlock full Siri Remote, Power, Apps, and Live Keyboard controls.
  - **Live Now Playing Strip:** Real-time `PushUpdater` metadata, artwork thumbnail, and interactive seek bar.
- **`Apps & Input` Subtab:**
  - Full Virtual Keyboard Studio (`Read`, `Append`, `Set`, `Submit`, `Clear`) with focus indicator.
  - Installed tvOS Apps browser with live filter (`/`), app launcher (`launch_app`), and deep-link URL support.
  - tvOS User Account switcher (`account_list`, `switch_account`).
- **`AirPlay` Subtab:**
  - **Cast Hyprland Window / Monitor (AirPlay HLS):** Capture any Hyprland window/tile/region via **`Click Window / Drag Region`** (`slurp` with live Hyprland tile & floating-window boxes, including `WebcamTuner`) or native `xdg-desktop-portal-hyprland` (**Pick Window (Portal)**), encode H.264 + AAC via `gpu-screen-recorder` → `ffmpeg` 2s HLS v3 segments served on LAN port `8765`, with optional desktop audio, `24`/`30`/`60` FPS, built-in 2-step UFW LAN firewall unlock, modern tvOS 18/26/27+ AirPlay 2 PTP + RCS play-queue compatibility, and a split **`Tab | Inline`** preview button (left half opens `http://<lan-ip>:8765/preview` in Chromium; right half toggles an embedded `QtMultimedia` live preview directly below the firewall bar with Mute/Reload/Close and a copyable `/snapshot.jpg` endpoint for human & agent inspection).
  - Inline **1-click Pair AirPlay** callout (also surfaced on **Remote** once Companion is paired) to unlock MRP-over-AirPlay2 Now Playing, Artwork, Volume, and casting.
  - Stream any `http://` or `https://` media URL with optional start timestamp (`play_url`), stream local media files (`stream_file`), and close active streams.
- **`Devices & Pair` Subtab:**
  - Avahi + `pyatv` LAN scanner with category filters (`All`, `Apple TV`, `HomePod`, `Other`), saved/manual host chips, protocol pairing status badges, and an interactive 2-step Pairing Wizard (`Companion`, `AirPlay`, `DMAP`, `MRP`, `RAOP`) sharing credentials with `~/.pyatv.conf`.
- **`Device Info` Subtab:**
  - Deep hardware & firmware telemetry (model ID, model number, serial number / AirPlay `/info` & `/server-info` probe, release year, SoC, HDR/video, RAM/storage, OS & build, AirPlay/Rapport versions, MAC/IP, protocol services, and full color-coded `pyatv` feature matrix).
  - Standardized **`Copy JSON`** click-to-copy button exporting the complete structured device telemetry object.

#### 2. `Config` Tab
- Selected device hardware/network specs summary.
- **Apple ID / Apple Account Association Assistant** tailored to the selected generation (Legacy Gen 2/3 `<password><6-digit-2FA-code>` workflow vs tvOS iPhone Proximity/QR, Companion check, PC keyboard email entry, and tvOS Account Switcher).
- **Apple TV Factory Reset Assistant** (guided generation-specific steps + quick remote navigation actions).
- **Local Plugin Reset** (forget device credentials in `~/.pyatv.conf` or reset local OmaTVMote preferences).

#### 3. `About` Tab
- Live repository metadata (branch, total commit count, current commit SHA, source path, DIL task `DIL-A3731`, author, license) and runtime dependency versions (`pyatv`, Python, Quickshell, `avahi-browse`).

#### 4. `Readme` Tab
- Live rendered view of this `README.md` directly inside OmaTVMote (read from disk, always in sync), complete with **Copy Markdown** and **Refresh** actions and full Arrow/Vi scrolling.

---

## Keyboard & Vi Navigation

All tabs support full keyboard and Vi-style navigation when `Keys ON` is enabled:

| Scope | Keys | Action |
|---|---|---|
| **Global Tabs** | `Alt+1` / `Alt+2` / `Alt+3` / `Alt+4` | Switch top tabs (`Controls` / `Config` / `About` / `Readme`) |
| **Subtabs** | `1`–`5` | Jump to `Remote`, `AirPlay`, `Devices & Pair`, `Apps & Input`, `Device Info` |
| **Tab Cycle** | `Tab` / `Shift+Tab`, `Shift+H` / `Shift+L`, `Ctrl+h` / `Ctrl+l` | Cycle active tabs |
| **Live Type** | `Shift+T` | Toggle Live Keyboard Passthrough (`Type to TV`) |
| **Media & UI** | `Space` / `+`,`-` / `[`,`]` / `Ctrl++`,`Ctrl+-` | Play/Pause · Volume · Skip back/forward · UI Scale |
| **Scrolling** | `Ctrl+d` / `Ctrl+u`, `PgDn` / `PgUp`, `g` / `Shift+G` | Scroll active tab |
| **Dismiss** | `Esc` / `q` | Blur active text input, close Live Type bar, or hide window |
| **Remote Tab** | `↑↓←→` / `h j k l`, `Enter`/`o`, `Backspace`/`u`, `t`, `m`, `c`, `p`, `i` | D-Pad · Select · Back/Menu · TV/Home · Top Menu · Control Ctr · Toggle Touchpad · Quick Type |
| **Apps Tab** | `↑↓←→` / `h j k l`, `Enter`, `/`, `i`, `r` | Select app/account · Launch/Switch · Filter · Virtual Keyboard · Reload |
| **Devices Tab** | `↑↓` / `j k`, `Enter`, `←→` / `h l`, `s`, `i`, `p` | Select device · Connect · Cycle pair protocol · Scan · Add host · Pair |

---

## Installation & Setup (Humans)

### 1. Install `pyatv` (Python 3.12 + `srptools<2`)
> **Important:** `pyatv 0.18.0` requires **Python 3.12** (Python 3.14 removed implicit `asyncio.get_event_loop()`) and **`srptools<2`** (`srptools 2.0.0` made `SRPClientSession.__init__(..., *, private='')` keyword-only, breaking HAP Companion/AirPlay pairing). `omatvmote_worker.py` also includes a defensive runtime shim, but pinning `srptools<2` keeps `atvremote` CLI working too:

```bash
uv tool install --reinstall --python 3.12 --with 'srptools<2' pyatv
```

Optional for LAN mDNS discovery on Linux (recommended):
```bash
# Arch / Omarchy: avahi provides avahi-browse
sudo pacman -S --needed avahi
```

### 2. Symlink & Enable the Plugin in Omarchy
```bash
ln -sfn "$HOME/dil/plugins/omatvmote" "$HOME/.config/omarchy/plugins/moo.omatvmote"
"$HOME/dil/plugins/omatvmote/bin/install-titlebar-icon"
omarchy plugin enable moo.omatvmote
omarchy bar put moo.omatvmote --section right
omarchy restart shell
```

### 3. Optional: Omarchy Menu & Hyprland Shortcut
- **Omarchy Launcher Menu (`~/.config/omarchy/extensions/omarchy-menu.jsonc`):** Register a trigger calling `omarchy-shell moo.omatvmote toggle`.
- **Hyprland Keybinding (`~/.config/hypr/bindings.lua`):**
  ```lua
  -- Example: Super+Shift+T to toggle OmaTVMote
  { "SUPER SHIFT", "T", { exec = "omarchy-shell moo.omatvmote toggle" }, desc = "Toggle OmaTVMote" }
  ```

---

## Agentic Use via the `omarchy` Skill

This section is designed for AI agents operating on an Omarchy desktop with the `omarchy` skill.

### Quick Discovery
Always start by discovering live IPC methods or checking current state (all read methods return clean single-line JSON):

```bash
# Machine-readable catalog of every supported IPC command & argument schema
omarchy-shell moo.omatvmote help

# Live connection, active device, remote profile, Companion pairing & keyboard state
omarchy-shell moo.omatvmote status

# List all discovered Apple TVs, HomePods, Macs & AirPlay devices on the LAN
omarchy-shell moo.omatvmote devices

# Full hardware/software telemetry & pyatv feature matrix for the active device
omarchy-shell moo.omatvmote deviceInfo
```

### Full `omarchy-shell moo.omatvmote` IPC Reference

| Command | Arguments | Returns | Notes |
|---|---|---|---|
| `help` | *(none)* | JSON | Full command catalog & headless fallback path |
| `status` | *(none)* | JSON | Includes `connected`, `deviceName`, `deviceAddress`, `remoteProfile`, `companionPaired`, `deviceState`, `volume`, `powerState`, `keyboardFocus`, `keyboardTransport` |
| `devices` | *(none)* | JSON | All discovered LAN targets with `category`, `generation`, `protocols`, `pairedProtocols` |
| `deviceInfo` | *(none)* | JSON | Active device specs, AirPlay/Rapport versions, MAC/IP, and complete `features` map |
| `open` / `close` / `toggle` | *(none)* | void | Show, hide, or toggle the floating remote window |
| `tab` | `remote` \| `apps` \| `stream` \| `devices` \| `info` \| `config` \| `about` \| `readme` | void | Open window and jump directly to a tab/subtab |
| `scan` | *(none)* | void | Trigger fresh Avahi + `pyatv` LAN scan |
| `connect` | `<ip-or-hostname>` | void | Connect to a target (e.g. `10.0.1.67` or `10.0.1.182`) |
| `disconnect` | *(none)* | void | Disconnect active session |
| `send` | `<action>` | void | `SingleTap` remote key: `up`, `down`, `left`, `right`, `select`, `menu`, `top_menu`, `home`, `home_hold`, `control_center`, `play_pause`, `play`, `pause`, `stop`, `next`, `previous`, `skip_backward`, `skip_forward`, `guide`, `screensaver`, `channel_up`, `channel_down` |
| `sendAction` | `<action>` `<mode>` | void | Explicit press mode: `SingleTap`, `DoubleTap`, or `Hold` (e.g. `sendAction home DoubleTap` for App Switcher) |
| `volume` | `<0-100>` | void | Set volume percentage (`0` mutes) |
| `power` | `turn_on` \| `turn_off` | void | Wake or sleep Apple TV (requires `companionPaired: true`) |
| `typeText` | `<text>` | void | Replace text in the active Apple TV text input field |
| `submitText` | `<text>` | void | Enter text and submit (`Enter`/Select) on the Apple TV |
| `clearText` | *(none)* | void | Clear the active Apple TV text field |
| `launchApp` | `<bundle-id-or-url>` | void | Launch tvOS app (e.g. `com.google.ios.youtube`, `com.netflix.Netflix`, `com.apple.TVSettings`) |
| `playUrl` | `<http(s)-url>` | void | Stream an HTTP/HTTPS video/audio URL via AirPlay |
| `streamFile` | `<absolute-path>` | void | Stream a local media file via AirPlay |
| `closeStream` | *(none)* | void | Stop active AirPlay stream |
| `refresh` | *(none)* | void | Full refresh of connected device (mDNS/Avahi name, telemetry, state, apps/accounts) and LAN list |
| `castSources` | *(none)* | JSON | List Hyprland windows/monitors, local LAN IP/port, UFW command, and active cast state |
| `castPortal` | *(none)* | void | Cast a Hyprland window via native portal picker (AirPlay HLS) |
| `castTarget` | `<portal\|monitor\|WxH+X+Y>` `[label]` | void | Cast a specific Hyprland monitor or window region via AirPlay HLS |
| `stopCast` | *(none)* | void | Stop active AirPlay HLS cast and clean up temp segments |

### Agent Recipes

**1. Pause or control a specific Apple TV by name:**
```bash
# 1. Inspect discovered devices to find the IP
omarchy-shell moo.omatvmote devices
# 2. Connect (wait ~2-3s and poll status until connected=true)
omarchy-shell moo.omatvmote connect 10.0.1.67
sleep 3
omarchy-shell moo.omatvmote status
# 3. Send remote command
omarchy-shell moo.omatvmote send play_pause
```

**2. Check Companion pairing before tvOS-only actions (`power`, `launchApp`, `typeText`):**
```bash
# Inspect status -> check "companionPaired": true and "keyboardTransport": "companion"
omarchy-shell moo.omatvmote status
# If companionPaired is false on a tvOS device, open the Remote tab so the user can enter the 4-digit TV PIN:
omarchy-shell moo.omatvmote tab remote
```

**3. Type text into a focused Apple TV text field (e.g. search or sign-in):**
```bash
omarchy-shell moo.omatvmote submitText "Planet Earth"
```

**4. Manage bar placement via the `omarchy` CLI (per the `omarchy` skill):**
```bash
omarchy bar move moo.omatvmote --section right
omarchy bar put moo.omatvmote --section right
omarchy bar remove moo.omatvmote
omarchy plugin list
```

**5. Headless Backend Fallback (no GUI / `omarchy-shell` not running):**
Every backend operation can also be executed one-shot via the worker CLI:
```bash
"$HOME/dil/plugins/omatvmote/bin/omatvmote_python.sh" --once '{"cmd":"scan"}'
"$HOME/dil/plugins/omatvmote/bin/omatvmote_python.sh" --once '{"cmd":"about"}'
```

### Critical Agent Gotchas
- **Validating the plugin (symlink rule):** `omarchy plugin validate ~/.config/omarchy/plugins/moo.omatvmote` fails because it is a symlink. Always resolve the real directory first:
  ```bash
  omarchy plugin validate "$(readlink -f "$HOME/.config/omarchy/plugins/moo.omatvmote")"
  ```
- **Reloading `ui/*.qml` edits:** Quickshell hot-reload (`omarchy-shell shell reloadPlugins`) does not reliably flush cached nested `ui/*.qml` imports. Always run `omarchy restart shell` (and wait ~3–4s) after editing files under `ui/`.
- **Never edit `/usr/share/omarchy/`:** Per the `omarchy` skill, read `/usr/share/omarchy/` freely, but make all edits inside `$HOME/dil/plugins/omatvmote` (symlinked at `~/.config/omarchy/plugins/moo.omatvmote`) or `~/.config/omarchy/`.
- **Pairing requires human PIN entry:** Companion and AirPlay pairing display a 4-digit PIN on the physical TV screen. Agents should never guess PINs; open `omarchy-shell moo.omatvmote tab remote` (or `tab devices`) and ask the user for the PIN shown on screen.
- **No pure-software Apple TV video mirroring:** Apple TV does not expose a network screen-mirroring/HDMI-out stream over LAN (AirPlay is inbound to Apple TV); `pyatv` only provides Now Playing metadata, artwork thumbnails, and remote/AirPlay control.

---

## Architecture & File Map

```text
$HOME/dil/plugins/omatvmote/                 # Git repo (symlinked to ~/.config/omarchy/plugins/moo.omatvmote)
├── manifest.json                            # Omarchy plugin manifest (id: moo.omatvmote, dilTaskId: DIL-A3731)
├── BarWidget.qml                            # Omarchy top-bar icon & live status tooltip
├── BarServiceBridge.js                      # Shared BarWidget <-> Service state bridge
├── Panel.qml                                # Omarchy panel entrypoint delegating to floating window
├── Service.qml                              # Background scope, OmaTvMoteWindow host, and IpcHandler ("moo.omatvmote")
├── bin/
│   ├── omatvmote_python.sh                  # Resolves pyatv venv Python (3.12) and runs omatvmote_worker.py
│   └── omatvmote_worker.py                  # Persistent NDJSON asyncio worker (pyatv, Avahi scan, AirPlay probe, hardware catalog)
├── ui/
│   ├── OmaTvMoteWindow.qml                  # Main floating window (Controls, Remote, Apps, AirPlay, Devices, Live Type)
│   ├── DeviceInfoPanel.qml                  # Device Info telemetry subtab + Copy JSON
│   ├── ConfigPanel.qml                      # Config tab (specs, Apple ID assistant, Factory Reset assistant, Local Reset)
│   ├── AboutPanel.qml                       # About tab (repo, commits, DIL task, dependencies)
│   ├── CopyButton.qml                       # Standardized click-to-copy (Revelator useCopy(1500) + Quickshell.clipboardText)
│   ├── RemoteButton.qml                     # Accessible action button with press/hold & feature dimming
│   ├── TabButton.qml                        # Top-level and subtab button component
│   └── PlainText.qml                        # Safe Text wrapper enforcing textFormat: Text.PlainText
├── i18n/en.json                             # UI string catalog
└── tests/test_omatvmote_worker.py           # Unit, protocol dispatch, QML safety, and UI regression tests
```

---

## Development & Verification

```bash
cd "$HOME/dil/plugins/omatvmote"

# 1. Validate Omarchy plugin manifest & structure (always pass real path, not symlink)
omarchy plugin validate "$HOME/dil/plugins/omatvmote"

# 2. Lint QML files
qmllint Service.qml BarWidget.qml Panel.qml ui/*.qml

# 3. Run Python & QML-safety unit tests (using the pyatv venv interpreter)
"$(head -n 1 "$(command -v atvremote)" | sed 's/^#!//')" -m unittest discover -s tests -v

# 4. Reload live shell and inspect via IPC
omarchy restart shell && sleep 4
omarchy-shell moo.omatvmote help
omarchy-shell moo.omatvmote status
```
