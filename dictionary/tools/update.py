import gzip
import json
from pathlib import Path
import re
import subprocess
import sys
from collections import defaultdict

from fetch import LOCALES, RELEASE, RELEASES, ROOT, fetch, write_lock
from import_sources import OUT, annotations, catalog, key


def download(url):
    return subprocess.check_output(["curl", "-fsSL", "--max-time", "75", "--retry", "3", url])


def newer(current, candidate):
    def parts(value):
        return tuple(map(int, value.split(".")))

    return max(current, candidate, key=parts)


def latest():
    emoji = download("https://www.unicode.org/Public/emoji/latest/emoji-test.txt")
    version = re.search(rb"^# Version: ([0-9]+\.[0-9]+)\s*$", emoji, re.M)
    cldr = json.loads(download("https://api.github.com/repos/unicode-org/cldr-json/releases/latest"))
    if not version or cldr["draft"] or cldr["prerelease"] or not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", cldr["tag_name"]):
        raise ValueError("Expected stable Unicode Emoji and CLDR JSON releases")
    return {
        **RELEASE,
        "emoji": newer(RELEASE["emoji"], version[1].decode()),
        "cldr": newer(RELEASE["cldr"], cldr["tag_name"]),
    }


def attribution(release):
    emoji = release["emoji"]
    cldr = release["cldr"].removesuffix(".0")
    return f"Unicode Emoji {emoji}, Unihan {emoji} and CLDR {cldr}"


def section(title, rows):
    items = list(rows)
    if not items:
        return [f"**{title}** · 0", ""]
    lines = [f"### {title} ({len(items)})", ""]
    lines.extend(f"- {item}" for item in items[:50])
    if len(items) > 50:
        lines.append(f"- … and {len(items) - 50} more")
    return lines + [""]


def changes(records, locales, supplements):
    catalog_lines = (OUT / "catalog.tsv").read_text().splitlines()
    old = {row[0]: row[-1] for row in (line.split("\t") for line in catalog_lines)}
    added = [g for g in records if g not in old]
    names = [f"{g} {old[g]} → {row[-1]}" for g, row in records.items() if g in old and old[g] != row[-1]]
    missing = defaultdict(list)
    localized = []
    for tag in locales:
        fields = annotations(tag)
        with gzip.open(OUT / f"{tag}.tsv.gz", "rt", encoding="utf-8") as source:
            previous = {row[0]: row[1] for row in (line.rstrip("\n").split("\t") for line in source)}
        for glyph in records:
            titles = fields.get(key(glyph), {}).get("tts")
            if not titles:
                if (tag, glyph) not in supplements:
                    missing[glyph].append(tag)
                continue
            if glyph in previous and titles[0] != previous[glyph]:
                localized.append(f"{tag} {glyph} {previous[glyph]} → {titles[0]}")
    report = section("New emoji and variants", (f"{g} {records[g][-1]}" for g in added))
    report += section("Removed emoji", (f"{g} {name}" for g, name in old.items() if g not in records))
    report += section("Changed Unicode names", names)
    report += section("Changed localized names", localized)
    report += section("Missing translations", (f"{g} {records[g][-1]} — {', '.join(tags)}" for g, tags in missing.items()))
    bases = [g for g in added if records[g][0] == g]
    if bases:
        report += [f"Add original terms and usage notes for {' '.join(bases)} in all {len(locales)} languages.",
                   "Review regional notes, appearance and ranking data before merging.", ""]
    return report


def update(release, report):
    notice = ROOT / "NOTICE"
    text = notice.read_text()
    if text.count(attribution(RELEASE)) != 1:
        raise ValueError("Review Unicode attribution in NOTICE")
    emoji = release["emoji"] + ".0"
    sources = fetch(emoji, release["cldr"], refresh=True)
    records = catalog(emoji)
    release.update(entries=len(records), bases=sum(g == row[0] for g, row in records.items()))
    path = ROOT / "data/missing-names.tsv"
    supplements = {}
    for line in path.read_text().splitlines():
        tag, glyph, name = line.split("\t")
        if glyph in records and not annotations(tag).get(key(glyph), {}).get("tts"):
            supplements[tag, glyph] = name
    links = {
        "emoji": f"[Unicode Emoji](https://www.unicode.org/Public/{emoji}/emoji/emoji-test.txt)",
        "cldr": f"[CLDR JSON](https://github.com/unicode-org/cldr-json/releases/tag/{release['cldr']})",
    }
    lines = [f"- {label} {RELEASE[k]} → **{release[k]}**" for k, label in links.items() if release[k] != RELEASE[k]]
    lines += ["", f"{release['entries']:,} entries including {release['bases']:,} bases.", ""]
    lines += changes(records, LOCALES, supplements)
    write_lock(sources)
    RELEASES.write_text(json.dumps(release, indent=2) + "\n")
    notice.write_text(text.replace(attribution(RELEASE), attribution(release)))
    path.write_text("".join(f"{tag}\t{glyph}\t{name}\n" for (tag, glyph), name in supplements.items()))
    report.write_text("\n".join(lines) + "\n")


if __name__ == "__main__":
    target = latest()
    if target == RELEASE:
        print("Unicode Emoji and CLDR JSON are current.")
    else:
        update(target, Path(sys.argv[1]))
