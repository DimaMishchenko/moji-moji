# Emoji Dictionary

- Edit `data/entries/<locale>.tsv` in catalog order, one row per base emoji. Separate alternatives with `|`. Regional tables extend the base language.
- Keep text symbols and their localized labels in `data/symbols/names.tsv` and section titles in `groups.tsv`. The other tables in that folder group related glyphs by search term. List the best match first. Put notation shared across languages in `shared` and localized alternatives in each language column.
- Search both catalogs by default, with emoji first. Use `npm run search -- --scope symbols cmd` or `--scope emoji` to check either catalog separately.
- Cite emoji use in `data/usage.tsv` and terminology in `data/references.tsv`. Keep sensitive terms in `data/colloquial/` for exact input only.
- Keep ranking general and `tests/queries.tsv` independent of tuning.
- Run `npm run build` then `npm run build-swift`. Append `-- en` to each for English-only edits. Rebuild all languages after shared changes. Include the Swift resources for offline SwiftPM builds.
- Link `EmojiDictionarySearch` for search alone. For editorial notes, link `EmojiDictionary` and import `EmojiDictionaryDescriptions` for `loadDescriptions()`.
- Verify with `npm run check` and, on macOS, `npm run check-swift`.

## Refreshing sources

- Run `python3 tools/fetch.py` then `python3 tools/import_sources.py`. Use `fetch.py --lock` when changing pins. Review digests and licenses.
- After building English, review `python3 tools/associations.py --download` output in `build/ranking/` against `data/ranking/`. Reproduce `pages.tsv` with `cargo run --quiet --locked --manifest-path tools/ift/Cargo.toml`.
