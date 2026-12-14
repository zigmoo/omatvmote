# OmaTVMote (`moo.omatvmote`)

Omarchy shell plugin (`bar-widget` + `panel` + `service`) providing a floating Apple TV remote control surface powered by `pyatv`.

## Features
- **Siri Clickpad & Touchpad:** D-Pad ring (`up`, `down`, `left`, `right`, `select`) with `SingleTap`, `DoubleTap`, and `Hold` press modes, plus a toggleable interactive **Touchpad** (`swipe`, `click`, with automatic D-Pad fallback on older Apple TVs).
- **System Navigation:** `menu`, `top_menu`, `home`, `home_hold`, `control_center`, `guide`, `screensaver`, `channel_up`, `channel_down`.
- **Playback & Live Now Playing:** Live `PushUpdater` metadata and artwork thumbnail, interactive seek bar (`set_position`), transport (`play`, `pause`, `play_pause`, `stop`, `next`, `previous`, configurable `skip_backward`/`skip_forward`), `set_repeat` (`Off`/`Track`/`All`), and `set_shuffle` (`Off`/`Albums`/`Songs`).
- **Audio & Multi-Room Outputs:** Volume slider (`set_volume`), `volume_up`/`volume_down` (with automatic `set_volume` step fallback on Apple TV 3), quick mute, and active AirPlay output device list.
- **Power Control:** `turn_on`, `turn_off`, and live `power_state`.
- **Virtual Keyboard:** Live focus indicator, read TV text field (`text_get`), `text_append`, `text_set`, and `text_clear` (both inline on the Remote tab and in the full Apps & Input studio).
- **Apps Launcher & User Accounts:** Browse and filter installed tvOS apps (`app_list`), launch apps or deep-link URLs (`launch_app`), and switch tvOS user profiles (`account_list`, `switch_account`).
- **AirPlay Streaming:** Stream HTTP/HTTPS media URLs (`play_url`) with optional start position, stream local files (`stream_file`), and close active streams.
- **Multi-Device Discovery & Interactive Pairing:** Combined mDNS + manual/saved host scanning (e.g. `10.0.1.182`), full device info & color-coded `pyatv` feature matrix, and an in-panel 2-step pairing wizard (`DMAP`, `Companion`, `AirPlay`, `MRP`, `RAOP`) sharing credentials with `~/.pyatv.conf`.
- **WebcamTuner-Style Top-Level Tabs (`Controls` | `Config`):**
  - **Controls tab:** Houses all remote controls (`Remote`, `Apps & Input`, `AirPlay`, `Devices & Pair`) plus the live Now Playing strip and persistent Selected Apple TV **Generation / Hardware Specs + IP** banner.
  - **Config tab:** Full Hardware & Network Specs card (Generation, Model ID, Year, SoC, Video/HDR, RAM/Storage, OS, IP, MAC, Protocol pairing status) plus a generation-aware **Apple ID / Apple Account Association Assistant** (2FA `<password><6-digit-code>` workflow + quick remote assist for Legacy Gen 2/3; iPhone Proximity/QR, Companion pairing check, direct PC-to-TV virtual keyboard email entry, Open TV Settings, and live tvOS Account switcher for Apple TV HD & 4K).
- **Keyboard & Vi Navigation (all tabs):**
  - **Global:** `Alt+1` / `Alt+2` (`Controls` / `Config`), `1`–`4` (`Remote`/`Apps`/`AirPlay`/`Devices`), `5` (`Config`), `Tab` / `Shift+Tab` / `Shift+H` / `Shift+L` / `Ctrl+h` / `Ctrl+l` cycle tabs; `Ctrl+d`/`Ctrl+u`/`PageDown`/`PageUp`/`Home`/`End`/`Shift+G` scroll; `Space` Play/Pause; `+`/`-` Volume; `[`/`]` Skip; `Ctrl++`/`Ctrl+-` UI Scale; `Esc` blurs a text field or closes the window (`q` also closes).
  - **Remote tab (`Keys ON`):** `↑↓←→` and `h`/`j`/`k`/`l` drive Apple TV D-Pad (with button flash), `Enter`/`o` = Select, `Backspace`/`u` = Menu, `t` = Home, `m` = Top Menu, `c` = Control Center, `p` = toggle D-Pad/Touchpad, `i` = quick text input.
  - **Apps & Input tab:** `↑↓←→` and `h`/`j`/`k`/`l` select apps/accounts, `Enter` launches/switches, `/` filters, `i` focuses Virtual Keyboard, `r` reloads.
  - **AirPlay tab:** `↑↓` / `j`/`k` select fields/actions, `←→` / `h`/`l` switch tabs, `Enter`/`i` edits or triggers.
  - **Devices & Pair tab:** `↑↓` / `j`/`k` select saved hosts/discovered devices and scroll, `Enter` connects, `←→` / `h`/`l` cycle pairing protocol, `s` scans, `i` adds host, `p` pairs.

## Installation (Symlinked from DIL)
```bash
ln -sfn "$HOME/dil/plugins/omatvmote" "$HOME/.config/omarchy/plugins/moo.omatvmote"
omarchy plugin enable moo.omatvmote
omarchy bar put moo.omatvmote --section right
```

## IPC Commands
```bash
omarchy-shell moo.omatvmote toggle
omarchy-shell moo.omatvmote status
omarchy-shell moo.omatvmote connect 10.0.1.182
omarchy-shell moo.omatvmote send menu
omarchy-shell moo.omatvmote tab devices
```

## Verification
```bash
$(head -n 1 "$(command -v atvremote)" | sed 's/^#!//') -m unittest discover -s tests -v
omarchy plugin validate ~/.config/omarchy/plugins/moo.omatvmote
omarchy agent look plugin ~/.config/omarchy/plugins/moo.omatvmote --set previewConnected=true --set previewDevice="Office Apple TV" --set previewState="Playing"
```
