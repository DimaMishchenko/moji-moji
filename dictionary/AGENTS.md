# Emoji Dictionary

- Edit `data/entries/<locale>.tsv` in catalog order, one row per base emoji. Separate alternatives with `|`. Regional tables extend the base language.
- Keep text symbols and their localized labels in `data/symbols/names.tsv` and section titles in `groups.tsv`. The other tables in that folder group related glyphs by search term. List the best match first. Put notation shared across languages in `shared` and localized alternatives in each language column.
- Search both catalogs by default, with emoji first. Use `npm run search -- --scope symbols cmd` or `--scope emoji` to check either catalog separately.
- Cite emoji use in `data/usage.tsv` and terminology in `data/references.tsv`. Keep sensitive terms in `data/colloquial/` for exact input only.
- Keep ranking general and `tests/queries.tsv` independent of tuning.
- Run `npm run build` then `npm run build-swift`. Append `-- en` to each for English-only edits. Rebuild all languages after shared changes. Include the Swift resources for offline SwiftPM builds.
- Link `EmojiDictionarySearch` for search alone. For editorial notes, link `EmojiDictionary` and import `EmojiDictionaryDescriptions` for `loadDescriptions()`.
- Verify with `npm run check` and, on macOS, `npm run check-swift`.

## Kaomoji

- `KaomojiDictionary(locale:)` and `loadKaomoji(locale)` use one multilingual pack. Keep emoji search and emoticon shortcuts independent.
- Edit `data/kaomoji/faces.tsv` in display priority order. Columns are exact text, meaning IDs separated with `|` (primary first), browse placement (`face`, `all` for opening classics or `ascii`), width (`pair` or `wide`), source and visual aliases. Preserve intentional spaces, combining marks and character widths. Check rendering at the picker’s font size defined by `EmojiPickerMetrics.kaomojiFontSize`.
- In `concepts.tsv` use the ID, section, English label, related base emoji, keywords, phrases and slang. The optional final column lists related emoji whose exact-only colloquial terms apply to this meaning.
- In `sections.tsv` use the section ID, title and optional aliases. The opening row ends with the picker symbol taken from a face in that section. Match the combined row order in every `locales/<locale>.tsv` with ID, localized label and optional aliases. The compiler checks catalog aliases against exact emoji and text symbol phrases across languages.
- In `frames.tsv` use a language code, introductory phrases, ending phrases and optional filler words. Only include wording that can be removed without changing the intended emotion. Exact meanings take precedence.
- Keep each source pinned and credited. The face selection is curated by hand. Refreshing upstream sources verifies the input files and licenses without replacing editorial decisions. Rebuild both packs after changes.

## Refreshing sources

- Run `python3 tools/fetch.py` then `python3 tools/import_sources.py`. Use `fetch.py --lock` when changing pins. Review digests and licenses.
- After building English, review `python3 tools/associations.py --download` output in `build/ranking/` against `data/ranking/`. Reproduce `pages.tsv` with `cargo run --quiet --locked --manifest-path tools/ift/Cargo.toml`.
