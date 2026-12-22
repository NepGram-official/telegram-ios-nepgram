"""Generates the NepGram settings icons (one per toggle) from assets/nepgram_round.png.

Each icon is a rounded square in the toggle's accent colour with the NepGram round
logo centred on it — the artwork is our own, only the palette varies, so nothing is
copied from any other client.

Writes 1x/2x/3x PNGs into submodules/TelegramUI/Images.xcassets/NepGram/<Name>.imageset
Usage: python make_nepgram_icons.py
"""
import os
from PIL import Image

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SOURCE = os.path.join(REPO, "..", "NepGram", "assets", "nepgram_round.png")
if not os.path.exists(SOURCE):
    SOURCE = os.path.join(REPO, "assets", "nepgram_round.png")
DEST_ROOT = os.path.join(REPO, "submodules", "TelegramUI", "Images.xcassets", "NepGram")

# image-set name -> accent colour of the rounded square
ICONS = {
    "GhostMode": (139, 92, 246),
    "HideOnline": (59, 130, 246),
    "AntiDelete": (239, 68, 68),
    "Badges": (245, 158, 11),
    "RoundIcon": (16, 185, 129),
    "Snow": (6, 182, 212),
}

SCALE_POINTS = 30  # the icon renders30pt tall in the list row
SCALES = {"": 1, "@2x": 2, "@3x": 3}

CONTENTS = {
    "images": [
        {"idiom": "universal", "filename": "icon.png", "scale": "1x"},
        {"idiom": "universal", "filename": "icon@2x.png", "scale": "2x"},
        {"idiom": "universal", "filename": "icon@3x.png", "scale": "3x"},
    ],
    "info": {"author": "xcode", "version": 1},
}


def rounded_mask(size, radius):
    mask = Image.new("L", (size, size), 0)
    from PIL import ImageDraw

    draw = ImageDraw.Draw(mask)
    draw.rounded_rectangle([0, 0, size - 1, size - 1], radius=radius, fill=255)
    return mask


def build_icon(logo, accent, side):
    # Rounded square in the accent colour.
    background = Image.new("RGBA", (side, side), accent + (255,))
    mask = rounded_mask(side, max(1, int(round(side * 0.22))))
    background.putalpha(mask)

    # The NepGram disc, centred and slightly inset so the corner colour shows.
    inner = max(1, int(round(side * 0.80)))
    disc = logo.resize((inner, inner), Image.LANCZOS)
    origin = (side - inner) // 2
    background.alpha_composite(disc, (origin, origin))
    return background


def main():
    if not os.path.exists(SOURCE):
        raise SystemExit("source icon not found: %s" % SOURCE)
    logo = Image.open(SOURCE).convert("RGBA")

    for name, accent in ICONS.items():
        folder = os.path.join(DEST_ROOT, name + ".imageset")
        os.makedirs(folder, exist_ok=True)
        for suffix, scale in SCALES.items():
            side = SCALE_POINTS * scale
            build_icon(logo, accent, side).save(os.path.join(folder, "icon%s.png" % suffix))
        import json

        with open(os.path.join(folder, "Contents.json"), "w", encoding="utf-8") as fh:
            json.dump(CONTENTS, fh, indent=2)
        print("wrote", folder)


if __name__ == "__main__":
    main()
