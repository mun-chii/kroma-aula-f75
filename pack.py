import pathlib
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent
OUT = ROOT / "aula-f75.kroma"
FILES = [
    "plugin.toml",
    "keymap.toml",
    "driver.rhai",
    "aula_f75_mask.png",
    "aula_f75_glow.png",
    "aula_f75_keycaps.png",
    "locales/ru.toml",
]

with zipfile.ZipFile(OUT, "w", compression=zipfile.ZIP_DEFLATED) as zf:
    for name in FILES:
        p = ROOT / name
        if p.is_file():
            zf.write(p, arcname=name)

print(f"Packed {OUT} ({OUT.stat().st_size:,} bytes)")
