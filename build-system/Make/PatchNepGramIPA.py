"""Post-build fixups for the NepGram fork's IPA.

The upstream build produces an app that still looks like stock Telegram:
  * CFBundleDisplayName/CFBundleName come out as "Telegram" (the AppStoreLLC
    xcconfig historically set APP_NAME=Telegram);
  * the home screen icon is rendered from the Telegram.icon composer into
    Assets.car, and CFBundlePrimaryIcon carries CFBundleIconName pointing at
    that compiled asset.

Running this on the freshly built .ipa rewrites it in place:
  * display/bundle names become "NepGram" everywhere they were exactly
    "Telegram" (main app + extensions);
  * CFBundleIconName is dropped so iOS falls back to the loose PNGs named by
    CFBundleIconFiles;
  * those PNGs (Telegram60x60@2x.png, Telegram76x76@2x~ipad.png) are replaced
    with the NepGram (Neptune) artwork from DefaultAppIcon.xcassets.

Usage: python3 build-system/Make/PatchNepGramIPA.py path/to/Telegram.ipa
Idempotent: safe to run on an already-patched IPA.
"""
import io
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
import zipfile

try:
    from PIL import Image
except ImportError:  # Pillow may be absent on CI runners; fall back to sips.
    Image = None

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
ICON_SOURCE = os.path.join(
    REPO_ROOT,
    "Telegram",
    "Telegram-iOS",
    "DefaultAppIcon.xcassets",
    "AppIconLLC.appiconset",
    "Simple-iTunesArtwork.png",
)
ICON_TARGETS = {
    "Payload/Telegram.app/Telegram60x60@2x.png": (120, 120),
    "Payload/Telegram.app/Telegram76x76@2x~ipad.png": (152, 152),
}


def _resize_with_pillow(w, h):
    img = Image.open(ICON_SOURCE).convert("RGBA")
    buf = io.BytesIO()
    img.resize((w, h), Image.LANCZOS).save(buf, "PNG")
    return buf.getvalue()


def _resize_with_sips(w, h):
    # macOS built-in image tool; used when Pillow is unavailable.
    fd, tmp_out = tempfile.mkstemp(suffix=".png")
    os.close(fd)
    try:
        subprocess.check_call(["sips", "-z", str(h), str(w), ICON_SOURCE, "--out", tmp_out])
        with open(tmp_out, "rb") as fh:
            return fh.read()
    finally:
        if os.path.exists(tmp_out):
            os.unlink(tmp_out)


def prepare_icons():
    icons = {}
    for path, (w, h) in ICON_TARGETS.items():
        if Image is not None:
            icons[path] = _resize_with_pillow(w, h)
        else:
            icons[path] = _resize_with_sips(w, h)
    return icons


def _rebrand_strings(obj):
    """Rewrite the App Store bundle id to NepGram's own so the sideloaded build does not collide
    with an installed official Telegram (same id => iOS refuses to install). Covers the bundle id,
    the derived URL schemes (…refresh/…compatibility/…ton) and app-group names."""
    if isinstance(obj, dict):
        return {k: _rebrand_strings(v) for k, v in obj.items()}
    if isinstance(obj, list):
        return [_rebrand_strings(v) for v in obj]
    if isinstance(obj, str):
        return obj.replace("ph.telegra.Telegraph", "com.nepgram.Telegram")
    return obj


def patch_plist(data, filename):
    try:
        pl = plistlib.loads(data)
    except Exception:
        return data, False
    if not isinstance(pl, dict):
        return data, False
    changed = False
    if pl.get("CFBundleDisplayName") == "Telegram":
        pl["CFBundleDisplayName"] = "NepGram"
        changed = True
    if filename == "Payload/Telegram.app/Info.plist":
        if pl.get("CFBundleName") == "Telegram":
            pl["CFBundleName"] = "NepGram"
            changed = True
        primary = pl.get("CFBundleIcons", {}).get("CFBundlePrimaryIcon")
        if primary and "CFBundleIconName" in primary:
            del primary["CFBundleIconName"]
            changed = True
    before = plistlib.dumps(pl, fmt=plistlib.FMT_BINARY)
    pl = _rebrand_strings(pl)
    after = plistlib.dumps(pl, fmt=plistlib.FMT_BINARY)
    if before != after:
        changed = True
        data = after
    if not changed:
        return data, False
    return plistlib.dumps(pl, fmt=plistlib.FMT_BINARY), True


def main():
    if len(sys.argv) != 2:
        print("usage: PatchNepGramIPA.py <ipa>", file=sys.stderr)
        return 2
    ipa_path = sys.argv[1]
    if not os.path.exists(ipa_path):
        print("ipa not found: %s" % ipa_path, file=sys.stderr)
        return 1

    icons = prepare_icons()
    tmp_path = ipa_path + ".tmp"
    patched_plists = 0
    replaced_icons = 0
    with zipfile.ZipFile(ipa_path) as zin, zipfile.ZipFile(tmp_path, "w", zipfile.ZIP_DEFLATED) as zout:
        for item in zin.infolist():
            data = zin.read(item.filename)
            if item.filename in icons:
                data = icons[item.filename]
                replaced_icons += 1
            elif item.filename.endswith("Info.plist"):
                data, changed = patch_plist(data, item.filename)
                if changed:
                    patched_plists += 1
            zout.writestr(item, data)
    shutil.move(tmp_path, ipa_path)
    print(
        "PatchNepGramIPA: %s: %d icons replaced, %d plists patched"
        % (ipa_path, replaced_icons, patched_plists)
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
