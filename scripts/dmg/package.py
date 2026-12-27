import re
import stat
import subprocess
import sys
from pathlib import Path

APP = "Moji Moji.app"
ICON_ROW = 178
POSITIONS = {APP: (151, ICON_ROW), "Applications": (469, ICON_ROW)}
OFFSCREEN = {".background.tiff": (765, ICON_ROW), ".VolumeIcon.icns": (960, ICON_ROW)}
WINDOW = ((250, 160), (620, 384))
ICON_SIZE = 114


def verify_layout(root, positions):
    window = root["bwsp"]
    bounds = tuple(map(int, re.findall(r"-?\d+", window["WindowBounds"])))
    bars = ("ShowToolbar", "ShowSidebar", "ShowStatusBar", "ShowPathbar")
    if (root["icvl"] != (b"type", b"icnv") or bounds[2:] != WINDOW[1] or
            any(window[bar] for bar in bars)):
        raise SystemExit("Incorrect Finder window.")
    view = root["icvp"]
    if (view["iconSize"] != ICON_SIZE or view["arrangeBy"] != "none" or
            positions != POSITIONS | OFFSCREEN):
        raise SystemExit("Incorrect Finder icon layout.")
    if view["backgroundType"] != 2 or not view.get("backgroundImageAlias"):
        raise SystemExit("Missing Finder background.")


def verify_finder_files(target):
    for name in (".DS_Store", *OFFSCREEN):
        mode = (target / name).lstat().st_mode
        if not stat.S_ISREG(mode) or mode & 0o444 != 0o444:
            raise SystemExit(f"{name} must be a regular file readable by all users.")


def verify_contents(target, volume, artwork, icon):
    from ds_store import DSStore
    from mac_alias import Alias

    if {item.name for item in target.iterdir() if not item.name.startswith(".")} != set(POSITIONS):
        raise SystemExit("Unexpected items on the disk image.")
    if (target / "Applications").readlink() != Path("/Applications"):
        raise SystemExit("Incorrect Applications shortcut.")
    verify_finder_files(target)
    if (target / ".VolumeIcon.icns").read_bytes() != icon.read_bytes():
        raise SystemExit("Incorrect disk icon.")
    with DSStore.open(str(target / ".DS_Store"), "r") as layout:
        positions = {item.filename: item.value for item in layout if item.code == b"Iloc"}
        verify_layout(layout["."], positions)
        alias = Alias.from_bytes(layout["."]["icvp"]["backgroundImageAlias"])
        background = target / ".background.tiff"
        if (alias.volume.name != volume or alias.target.posix_path != "/" + background.name or
                alias.target.cnid != background.stat().st_ino or
                background.read_bytes() != artwork.read_bytes()):
            raise SystemExit("Incorrect Finder background.")
    subprocess.run(["codesign", "--verify", "--deep", "--strict", target / APP], check=True)


def verify_image(dmg, volume, artwork, icon):
    target = dmg.parent / "mounted"
    target.mkdir()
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
        "icon_locations": POSITIONS | OFFSCREEN,
        "icon_size": ICON_SIZE,
        "text_size": 14,
    }, lookForHiDPI=False)
    verify_image(dmg, volume, artwork, icon)
    print(f"Verified the Finder window, icons and background for {volume}.")


if __name__ == "__main__":
    package(sys.argv[1], *map(Path, sys.argv[2:]))
