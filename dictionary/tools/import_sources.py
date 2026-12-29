import argparse
import gzip
import hashlib
import json
import re
import sys
import zipfile

from fetch import CACHE, EMOJI, KAOMOJI, LOCALES, LOCK, RELEASE, ROOT, sections

OUT = ROOT / "data" / "unicode"
TONES = re.compile("[🏻-🏿]")
PLACE_LANGUAGES = [tag for tag in LOCALES if tag not in {"cs", "fil", "th"}]


def key(glyph):
    return glyph.replace("\ufe0f", "")


def catalog(emoji=EMOJI):
    source = (CACHE / "emoji-test.txt").read_text(encoding="utf-8")
    if f"# Version: {emoji.rsplit('.', 1)[0]}\n" not in source:
        raise ValueError("Unexpected Emoji version")
    records = {}
    bases = {}
    named = {}
    for line in source.splitlines():
        if line.startswith("# group: "):
            group = line.split(": ", 1)[1]
        elif line.startswith("# subgroup: "):
            subgroup = line.split(": ", 1)[1]
        elif line and not line.startswith("#"):
            raw, annotation = line.split("# ", 1)
            points, status = raw.split(";")
            if status.strip() not in ("fully-qualified", "component"):
                continue
            glyph, version, name = annotation.split(" ", 2)
            if glyph != "".join(chr(int(p, 16)) for p in points.split()) or glyph in records:
                raise ValueError(line)
            if status.strip() == "component" or not TONES.search(glyph):
                bases[key(glyph)] = glyph
                named[name] = glyph
            records[glyph] = (group, subgroup, version[1:], name)
    for glyph, record in records.items():
        bare = TONES.sub("", key(glyph)) if len(glyph) > 1 else key(glyph)
        base = bases.get(bare)
        if base is None:
            if len(TONES.findall(glyph)) != 2:
                raise ValueError(f"Unknown variant {glyph}")
            base = named[record[-1].split(":")[0]]
        records[glyph] = (base, *record)
    if len(records) != sum(int(n) for n in re.findall(r"^# (?:fully-qualified|component)\s*:\s*(\d+)", source, re.M)):
        raise ValueError("Inconsistent Unicode totals")
    return records


def annotations(tag):
    result = {}
    for _, kind in sections(tag):
        path = CACHE / f"{tag}.{kind}.json"
        tree = json.loads(path.read_bytes())[kind]
        if tree["identity"]["language"] != tag.split("-")[0]:
            raise ValueError(f"Check locale in {path.name}")
        result.update((key(g), fields) for g, fields in tree["annotations"].items())
    return result


def keywords(fields):
    return [t for t in fields.get("default", []) if not t.endswith(" undefined")]


def join_terms(terms):
    if any(not t or t.strip() != t or re.search(r"[|\t\r\n]|↑↑↑|∅∅∅", t) for t in terms):
        raise ValueError(terms)
    return "|".join(dict.fromkeys(terms))


def localized(tag, records, replacements):
    primary = annotations(tag)
    alternates = [annotations(region) for region in LOCALES[tag]]
    for glyph, (base, _, _, _, _) in records.items():
        fields = primary.get(key(glyph), {})
        names = fields.get("tts") or [replacements.pop((tag, glyph))]
        name, = names
        other = [mapping.get(key(glyph), {}) for mapping in alternates]
        regional = [n for o in other for n in o.get("tts", []) if n != name]
        main = [t for t in keywords(fields) if t != name] if base == glyph else []
        extra = []
        if glyph == base:
            taken = set(main + regional + [name])
            extra = [t for o in other for t in keywords(o) if t not in taken]
        yield (glyph, name, join_terms(main), join_terms(regional), join_terms(extra))


def label_tables(records):
    parents = json.loads((CACHE / "parentLocales.json").read_bytes())["supplemental"]["parentLocales"]["parentLocale"]
    inherited, labels = [], []
    for language, variants in LOCALES.items():
        if not variants:
            continue
        primary = annotations(language)
        resolved = {language: {g: primary[key(g)]["tts"][0] for g in records}}
        for tag in variants:
            parent = parents.get(tag, tag.rsplit("-", 1)[0])
            if parent == "und":
                parent = language
            base = resolved[parent]
            local = annotations(tag)
            names = base.copy()
            for glyph in records:
                titles = local.get(key(glyph), {}).get("tts")
                if not titles:
                    continue
                title, = titles
                if title != base[glyph]:
                    labels.append((tag, glyph, join_terms([title])))
                    names[glyph] = title
            resolved[tag] = names
            inherited.append((tag, parent))
        for tag, parent in parents.items():
            if tag in resolved or not tag.startswith(language + "-"):
                continue
            while parent != language and parent not in resolved and parent in parents:
                parent = parents[parent]
            if parent in variants:
                inherited.append((tag, parent))
    yield OUT / "parents.tsv", format_rows(inherited)
    yield OUT / "labels.tsv.gz", format_rows(labels)


def region_codes(records):
    return {
        "".join(chr(ord(c) - 0x1F1E6 + 65) for c in g): g
        for g, (_, _, group, _, _) in records.items() if group == "country-flag"
    }


def territory_names(records):
    regions = region_codes(records)
    for locale, variants in LOCALES.items():
        names = {code: [] for code in regions}
        for tag in [locale, *variants]:
            path = CACHE / f"{tag}.territories.json"
            territories = json.loads(path.read_bytes())["main"][tag]["localeDisplayNames"]["territories"]
            for key, name in territories.items():
                code, separator, _ = key.partition("-alt-")
                if code in regions and separator:
                    names[code].append(name)
        for code, labels in names.items():
            if labels:
                yield locale, regions[code], join_terms(labels)


def han_pairs():
    simplified = {}
    traditional = {}
    tables = {"kSimplifiedVariant": simplified, "kTraditionalVariant": traditional}
    with zipfile.ZipFile(CACHE / "Unihan.zip") as archive:
        lines = archive.read("Unihan_Variants.txt").decode("utf-8").splitlines()
    for line in lines:
        if not line.startswith("U+"):
            continue
        code, key, values = line.split("\t")
        if key not in tables:
            continue
        character = chr(int(code[2:], 16))
        if not "\u4e00" <= character <= "\u9fff":
            continue
        options = [chr(int(value[2:], 16)) for value in values.split()]
        tables[key][character] = [c for c in options if "\u4e00" <= c <= "\u9fff"]
    for source, targets in sorted(simplified.items()):
        if len(targets) != 1:
            continue
        target = targets[0]
        inverse = set(traditional.get(target, [])) - {target}
        if source != target and inverse == {source} and source not in traditional:
            yield source, target


def nearby_places(records):
    places = json.loads((CACHE / "places.geojson").read_bytes())["features"]
    regions = region_codes(records)
    for feature in places:
        place = feature["properties"]
        if not place["FEATURECLA"].startswith("Admin-0") and place["POP_MAX"] < 2_000_000:
            continue
        if place["WIKIDATAID"] in {"Q40811", "Q614754", "Q47837", "Q168652", "Q1218"}:
            continue
        region = "XK" if place["WIKIDATAID"] == "Q25270" else place["ISO_A2"]
        if region not in regions:
            raise ValueError(f"Unmapped region {region}")
        labels = []
        for tag in PLACE_LANGUAGES:
            keys = ("NAME_ZH", "NAME_ZHT") if tag == "zh" else ("NAME_" + tag.upper(),)
            names = [place[k] for k in keys if place.get(k)]
            if (tag, region) in {("ja", "JP"), ("zh", "CN"), ("zh", "TW")}:
                suffixes = "市都" if tag == "ja" else "市"
                names += [n[:-1] for n in names if len(n) >= 3 and n[-1] in suffixes]
            labels.append(join_terms(names))
        yield (regions[region], str(place["NE_ID"]), *labels)


def format_rows(rows):
    return "".join("\t".join(row).rstrip("\t") + "\n" for row in rows).encode("utf-8")


def products():
    for name, metadata in json.loads(LOCK.read_bytes()).items():
        if hashlib.sha256((CACHE / name).read_bytes()).hexdigest() != metadata["sha256"]:
            raise ValueError(f"Source digest mismatch for {name}")
    for package in ("gemoji", "EmoTag", *(source[0] for source in KAOMOJI)):
        yield ROOT / "licenses" / f"{package}.txt", (CACHE / f"{package}-LICENSE.txt").read_bytes()
    yield ROOT / "licenses" / "CLDR.txt", (CACHE / "Unicode-LICENSE.txt").read_bytes()
    yield ROOT / "licenses" / "Unicode-Data.txt", (CACHE / "Unicode-Data.txt").read_bytes()
    records = catalog()
    if len(records) != RELEASE["entries"] or sum(g == row[0] for g, row in records.items()) != RELEASE["bases"]:
        raise ValueError("Unexpected catalog size for the pinned release")
    yield OUT / "catalog.tsv", format_rows((g, *record) for g, record in records.items())
    place_rows = [("emoji", "place", *PLACE_LANGUAGES), *sorted(nearby_places(records))]
    yield ROOT / "data" / "places.tsv", format_rows(place_rows)
    yield OUT / "territories.tsv", format_rows(territory_names(records))
    yield from label_tables(records)
    yield OUT / "han.tsv", format_rows(han_pairs())
    qualified = {key(glyph): glyph for glyph in records}
    shortcodes = json.loads((CACHE / "gemoji.json").read_bytes())
    yield ROOT / "data" / "shortcodes.tsv", format_rows(
        (qualified[key(row["emoji"])], join_terms(row["aliases"])) for row in shortcodes
    )
    missing = (ROOT / "data" / "missing-names.tsv").read_text(encoding="utf-8")
    replacements = {(tag, g): name for tag, g, name in (line.split("\t") for line in missing.splitlines())}
    for tag in LOCALES:
        yield OUT / f"{tag}.tsv.gz", format_rows(localized(tag, records, replacements))
    if replacements:
        raise ValueError(f"Remove obsolete name supplements {replacements}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Reproduce the offline source tables from verified releases.")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    for path, data in list(products()):
        if args.check:
            actual = path.read_bytes() if path.exists() else None
            if actual and path.suffix == ".gz":
                actual = gzip.decompress(actual)
            if actual != data:
                sys.exit(f"Changed output: {path}")
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(gzip.compress(data, mtime=0) if path.suffix == ".gz" else data)
    print(f"Verified Emoji {EMOJI} for {len(LOCALES)} languages")
