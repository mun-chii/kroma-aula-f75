# kroma-aula-f75 (Reference Device Pack)

Complete standalone **Device Pack** for **AULA F75** compatible with **[kroma v2](https://github.com/mun-chii/kroma)**.

Starting with **kroma v2**, device drivers are no longer built into the app — this package contains the full working driver script (`driver.rhai`), manifest, keymap, images, default color, and Russian localization.

## Package Structure

```text
aula-f75/
├── plugin.toml          # Manifest, VID/PID, capabilities, default_color, effects, shortcuts, guide
├── driver.rhai          # Full Rhai HID driver (wired USB + 2.4 GHz CDev3632 + Music Sync)
├── keymap.toml          # 80 exact keycap coordinates & hardware LED indices (1536×640)
├── aula_f75_mask.png    # Top-view keyboard image (transparent cutouts for LEDs)
├── aula_f75_glow.png    # LED glow mask overlay
├── aula_f75_keycaps.png # Optional keycap overlay
├── locales/
│   └── ru.toml          # Russian translations for shortcuts & connection guide
└── pack.py              # Builds aula-f75.kroma
```

## Supported Features
- **Wired USB (`258A:010C`)** — 520-byte HID Feature Report `0x06` protocol (`read_profile`, `send_profile`, `set_color`, `set_key_colors`, `set_sleep`, `poll_sync`)
- **Wireless `2.4 GHz` (`3554:FA09`)** — CDev3632 20-byte protocol on `if=1 usage_page=0xFF02` (background `poll_sync` disabled on radio to prevent key sticking)
- **Live Music Sync (RAM streaming)** — `music_spec()` exposes the exact USB protocol header (`06 08 00 00 01 00 7A 01`, 520 bytes, ~20 fps) so kroma streams audio frames via a zero-allocation fast path without writing to flash
- **Default color** — `default_color = "#FFFFFF"` applied on first pack load
- **Per-pack localization** — `locales/ru.toml` for shortcuts and connection instructions

## Installing
1. Open **kroma v2** and click **`+ Add device`**, then choose `aula-f75.kroma`.
2. Or copy `aula-f75.kroma` into `%APPDATA%\kroma\plugins\`.

## Packaging

```bash
python pack.py
```

Generates `aula-f75.kroma` ready to import into kroma.
