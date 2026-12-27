import argparse
import collections
import gzip
import hashlib
import json
import math
import re
import subprocess
import zipfile

from fetch import CACHE, ROOT

URL = "https://media.githubusercontent.com/media/abushoeb/EmoTag/37d27757d90965d9a9b8a4ff712fe6533e9bb544/data/emotag-cooccurrence-frequencies.csv.zip"
SHA256 = "4eba18bb962a2208471863ce3c4c4c9257b7f34a54232292f907b5b9fdb070f9"
ARCHIVE = CACHE / "emotag-cooccurrence.zip"


def prepare(download):
    CACHE.mkdir(exist_ok=True)
    if download and not ARCHIVE.exists():
        subprocess.run(["curl", "-fsSL", "--max-time", "300", URL, "-o", ARCHIVE], check=True)
    digest = hashlib.sha256()
    with ARCHIVE.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    if digest.hexdigest() != SHA256:
        raise ValueError("Check the EmoTag aggregate archive")


def compute(terms):
    catalog = (ROOT / "data/unicode/catalog.tsv").read_text(encoding="utf-8").splitlines()
    glyphs = [row.split("\t")[0] for row in catalog]
    singles = {f"{ord(bare):x}".encode(): g for g in glyphs if len(bare := g.replace("\ufe0f", "")) == 1}
    totals = collections.Counter()
    words = collections.Counter()
    pairs = collections.defaultdict(list)
    token = re.compile(b"[a-z]{2,20}").fullmatch
    with zipfile.ZipFile(ARCHIVE) as archive, archive.open("word-emo-and-emo-emo-count.csv") as data:
        next(data)
        for line in data:
            fields = line.rstrip().rsplit(b",", 2)
            if len(fields) != 3:
                continue
            word, code, raw = fields
            if code not in singles or not token(word) or not raw.isdigit():
                continue
            count = int(raw)
            glyph = singles[code]
            totals[glyph] += count
            words[word] += count
            if count >= 75 and word in terms.get(glyph, ()):
                pairs[glyph].append((word, count))
    population = sum(totals.values())
    for glyph in glyphs:
        if glyph not in totals:
            continue
        scores = []
        for word, count in pairs[glyph]:
            expected = totals[glyph] * words[word] / population
            lift = (count + 1) / (expected + 1)
            if lift >= 3 and words[word] >= 500:
                scores.append((math.log(lift) * math.log(count), word.decode(), count, round(lift, 2)))
        yield glyph, totals[glyph], sorted(scores, reverse=True)


def established_terms():
    with gzip.open(ROOT / "build/en.entries.json.gz") as source:
        entries = json.load(source)["details"]
    return {
        glyph: {word.lower().encode() for group in fields.values() for word in group}
        for glyph, fields in entries.items()
    }


def main():
    parser = argparse.ArgumentParser(description="Prepare candidate ranking data for review.")
    parser.add_argument("--download", action="store_true")
    args = parser.parse_args()
    terms = established_terms()
    prepare(args.download)
    out = ROOT / "build/ranking"
    out.mkdir(exist_ok=True)
    with (
        (out / "exposure.tsv").open("w", encoding="utf-8") as exposure,
        (out / "support.tsv").open("w", encoding="utf-8") as support,
    ):
        for glyph, total, scores in compute(terms):
            print(glyph, total, sep="\t", file=exposure)
            for _, word, count, lift in scores:
                print(glyph, word, count, lift, sep="\t", file=support)


if __name__ == "__main__":
    main()
