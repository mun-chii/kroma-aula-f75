# Kroma Plugin Guide (Example: AULA F75)

This repository documents how to build device plugins for **kroma** and includes the complete **AULA F75** plugin as a working reference example.

## Plugin Structure

A kroma plugin is a folder (or a `.kroma` / `.zip` archive containing those files):

```text
my-device/
├── plugin.toml          # Required: manifest, capabilities, effects, shortcuts, guide
├── keymap.toml          # Optional: per-key coordinates & hardware LED indices (keyboards)
├── device_mask.png      # Required: device top-view image (transparent keycap cutouts for glow)
└── device_glow.png      # Optional: alpha/luminance mask for LED glow overlay
```

## Installing a Plugin

- Open **kroma** and click **`+ Add device`**, then choose your `.kroma` (or `.zip`) file.
- Or copy the folder / `.kroma` file directly into `plugins/` — kroma detects and extracts it automatically within 2 seconds.

## `plugin.toml` Reference

```toml
id = "aula-f75"                 # Unique folder/plugin ID (kebab-case)
name = "AULA F75"               # Display name in UI
vendor = "AULA"
kind = "keyboard"               # "keyboard" | "mouse" | "headset" | "other"
vendor_id = 0x258A
product_ids = [0x010C]

# Optional wireless dongle IDs
wireless_vendor_id = 0x3554
wireless_product_ids = [0xFA09]

[capabilities]
brightness_min = 0
brightness_max = 9
static_color = true
speed_max = 4
# Optional wireless sleep timeout options (in seconds; 0 = Off)
sleep_options = [0, 60, 90, 120, 180, 240, 300, 600, 900, 1200]
reset_device = false

# Mouse-only optional fields:
# dpi_min = 200
# dpi_max = 8000
# dpi_step = 50
# polling_rates = [125, 250, 500, 1000]

[render]
base_image = "aula_f75_mask.png"
glow_map = "aula_f75_glow.png"

[[effects]]
id = 1
name = "Static"                 # English original (translations live in assets/locales/*.toml)
speed = false
colorful = true
color = true

[[shortcuts]]
keys = "Fn + ↑"
action = "Brightness +"

[[guide]]
title = "2.4 GHz Mode"
text = "Switch to 2.4G and plug in the USB receiver."
```

## `keymap.toml` Reference (Per-Key RGB)

Used for live spatial previews and the **Custom** per-key RGB editor:

```toml
ref_width = 1536
ref_height = 640

[[keys]]
id = 1
label = "Esc"
row = 0
led = 0          # Hardware LED index in the device protocol (e.g. AULA F75 column-major col*6+row)
x1 = 74
y1 = 60
x2 = 155
y2 = 144
```

## Packaging into `.kroma`

Run the included script to create `aula-f75.kroma`:

```bash
python pack.py
```

A `.kroma` file is simply a standard ZIP archive with `plugin.toml` at the root (or inside a single top-level folder).

## Reference Example: AULA F75

Included in this repository:
- [`plugin.toml`](plugin.toml) — complete wired manifest, 16 effects, sleep timeout options, shortcuts, and quick-start guide
- [`keymap.toml`](keymap.toml) — 80 exact keycap rectangles (`1536×640`) with official `KB.ini` LED indices
- `aula_f75_mask.png` & `aula_f75_glow.png` — base render and LED glow mask
- [`pack.py`](pack.py) — builds `aula-f75.kroma`
