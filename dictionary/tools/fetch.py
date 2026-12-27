import argparse
import concurrent.futures
import hashlib
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / ".cache"
LOCK = ROOT / "data" / "sources.json"
EMOJI = "18.0.0"
CLDR = "49.0.0"
LOCALES = {
    "en": ["en-001", "en-GB", "en-IN", "en-AU"],
    "es": ["es-419", "es-MX"],
    "zh": ["zh-Hant", "zh-Hant-HK"],
    "hi": [],
    "fr": ["fr-CA"],
    "pt": ["pt-PT"],
    "ru": [],
    "id": [],
    "ja": [],
    "de": ["de-CH"],
    "bn": [],
    "uk": [],
    "cs": [],
    "ar": [],
    "fil": [],
    "it": [],
    "ko": [],
    "nl": [],
    "pl": [],
    "th": [],
    "tr": [],
    "vi": [],
}


def sections(tag):
    yield "annotations", "annotations"
    if tag != "en-GB":
        yield "annotations-derived", "annotationsDerived"


def sources():
    base = f"https://raw.githubusercontent.com/unicode-org/cldr-json/refs/tags/{CLDR}"
    yield "emoji-test.txt", f"https://unicode.org/Public/{EMOJI}/emoji/emoji-test.txt"
    yield "Unihan.zip", f"https://unicode.org/Public/{EMOJI}/ucd/Unihan.zip"
    yield "Unicode-Data.txt", "https://www.unicode.org/license.txt"
    yield "Unicode-LICENSE.txt", f"{base}/LICENSE"
    yield "parentLocales.json", f"{base}/cldr-json/cldr-core/supplemental/parentLocales.json"
    gemoji = "https://raw.githubusercontent.com/github/gemoji/5476a66d2794e0d1551b1f96e449afc72e9f7bec"
    emotag = "https://raw.githubusercontent.com/abushoeb/EmoTag/37d27757d90965d9a9b8a4ff712fe6533e9bb544"
    yield "gemoji.json", f"{gemoji}/db/emoji.json"
    yield "gemoji-LICENSE.txt", f"{gemoji}/LICENSE"
    yield "EmoTag-LICENSE.txt", f"{emotag}/LICENSE"
    yield "places.geojson", "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/ca96624a56bd078437bca8184e78163e5039ad19/geojson/ne_50m_populated_places.geojson"
    ift = "https://raw.githubusercontent.com/w3c/ift-encoder-data/a15cad060886e84073d48d3b7617ba4a7b7aca8a"
    yield "Script_emoji.riegeli", f"{ift}/data/unigram/Script_emoji.riegeli"
    for language, variants in LOCALES.items():
        for tag in [language, *variants]:
            yield f"{tag}.territories.json", f"{base}/cldr-json/cldr-localenames-full/main/{tag}/territories.json"
            for package, folder in sections(tag):
                yield f"{tag}.{folder}.json", f"{base}/cldr-json/cldr-{package}-full/{folder}/{tag}/annotations.json"


def download(source, lock, refresh):
    name, url = source
    path = CACHE / name
    prior = lock.get(name, {})
    if not path.exists() or (prior and prior["url"] != url) or (refresh and not prior):
        data = subprocess.check_output(["curl", "--max-time", "75", "--retry", "3", "-fsSL", url])
    else:
        data = path.read_bytes()
    record = {"url": url, "sha256": hashlib.sha256(data).hexdigest()}
    if not refresh and prior and record != prior:
        raise ValueError(f"{name} does not match the recorded release")
    if not data or data.startswith(b"version https://git-lfs."):
        raise ValueError(f"{name} did not return the source data")
    if name.endswith((".json", ".geojson")):
        if not data.strip().startswith((b"{", b"[")):
            raise ValueError(f"{name} returned {data[:80]!r}")
        json.loads(data)
    if not path.exists() or path.read_bytes() != data:
        path.write_bytes(data)
    return name, record


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--lock", action="store_true")
    args = parser.parse_args()
    CACHE.mkdir(exist_ok=True)
    lock = json.loads(LOCK.read_bytes()) if LOCK.exists() else {}
    if not args.lock and dict(sources()) != {k: v["url"] for k, v in lock.items()}:
        raise ValueError("Check the configured sources against the manifest")
    with concurrent.futures.ThreadPoolExecutor(5) as pool:
        records = dict(pool.map(lambda item: download(item, lock, args.lock), sources()))
    if args.lock:
        LOCK.write_text(json.dumps(records, indent=2, sort_keys=True) + "\n")
    print(f"{len(records)} project inputs ready")


if __name__ == "__main__":
    main()
