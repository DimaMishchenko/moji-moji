import re
import subprocess
import sys
from pathlib import Path

APP = "Moji Moji.app"
POSITIONS = {APP: (151, 178), "Applications": (469, 178)}
WINDOW = ((250, 160), (620, 384))
ICON_SIZE = 114


def verify_layout(layout):
    root = layout["."]
    window = root["bwsp"]
    bounds = tuple(map(int, re.findall(r"-?\d+", window["WindowBounds"])))
    if (root["icvl"] != (b"type", b"icnv") or bounds[2:] != WINDOW[1] or
            window["ShowToolbar"] or window["ShowSidebar"] or window["ShowStatusBar"]):
        raise SystemExit("Incorrect Finder window.")
    view = root["icvp"]
    if (view["iconSize"] != ICON_SIZE or view["arrangeBy"] != "none" or
            any(layout[name]["Iloc"] != xy for name, xy in POSITIONS.items())):
        raise SystemExit("Incorrect Finder icon layout.")
    if view["backgroundType"] != 2 or not view.get("backgroundImageAlias"):
        raise SystemExit("Missing Finder background.")


def verify_contents(target, volume, artwork, icon):
    from ds_store import DSStore
    from mac_alias import Alias

    if {item.name for item in target.iterdir() if not item.name.startswith(".")} != set(POSITIONS):
        raise SystemExit("Unexpected items on the disk image.")
    if (target / "Applications").readlink() != Path("/Applications"):
        raise SystemExit("Incorrect Applications shortcut.")
    if (target / ".VolumeIcon.icns").read_bytes() != icon.read_bytes():
        raise SystemExit("Incorrect disk icon.")
    with DSStore.open(str(target / ".DS_Store"), "r") as layout:
        verify_layout(layout)
        alias = Alias.from_bytes(layout["."]["icvp"]["backgroundImageAlias"])
        background = target / ".background.tiff"
        if (alias.volume.name != volume or alias.target.posix_path != "/" + background.name or
                alias.target.cnid != background.stat().st_ino or
                background.read_bytes() != artwork.read_bytes()):
            raise SystemExit("Incorrect Finder background.")
    subprocess.run(["codesign", "--verify", "--deep", "--strict", target / APP], check=True)


def verify_image(dmg, volume, artwork, icon):
    target = dmg.parent / "mounted"
    subprocess.run(["diskutil", "image", "attach", "--readOnly", "--nobrowse",
                    "--mountPoint", target, dmg], check=True)
    try:
        verify_contents(target, volume, artwork, icon)
    finally:
        subprocess.run(["diskutil", "eject", target], check=True)


def package(version, app, artwork, dmg):
    from dmgbuild import build_dmg

    volume = f"Moji Moji {version}"
    icon = app / "Contents/Resources/AppIcon.icns"
    build_dmg(str(dmg), volume, settings={
        "format": "UDZO",
        "filesystem": "APFS",
        "files": [str(app)],
        "symlinks": {"Applications": "/Applications"},
        "icon": str(icon),
        "background": str(artwork),
        "window_rect": WINDOW,
        "icon_locations": POSITIONS,
        "icon_size": ICON_SIZE,
        "text_size": 14,
    }, lookForHiDPI=False)
    verify_image(dmg, volume, artwork, icon)
    print(f"Verified the Finder window, icons and background for {volume}.")


if __name__ == "__main__":
    package(sys.argv[1], *map(Path, sys.argv[2:]))
