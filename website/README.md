# Moji Moji website

The static site contains a homepage, a blog index and one [launch article](posts/introducing-moji-moji/en.json) in each of 23 locales. Simplified and Traditional Chinese share one of the app’s 22 offline dictionaries. All pages work from a subdirectory on GitHub Pages.

Orbit uses a single background of system emoji. The name and Download button sit at the center on the opening screen. The emoji move out of the way for the two pickers, frame the keyboard and AI examples, then move toward the edges for longer reading. The screen reader skips this decorative layer.

The hands in the Moji Moji name reveal a heart once on arrival. Clicking, tapping or pressing Enter or Space on the name cycles through the four emoji in the app icon. With reduced motion the first reveal waits for activation and each choice stays still.

The whole page uses native scrolling. The comparison and keyboard demo have their own sections, so visitors can stop between them. The background and active link follow the section in view. A short section stays active until its midpoint scrolls past the top. The header and navigation dots link to sections directly. “How it works” (`#shortcut`) shows the keyboard sequence. “Features” (`#features`) opens the gallery. Browsers with scroll-driven animation support ease the pickers and keycaps into view. Reduced motion keeps the same layout.

Every 3.45 seconds the two pickers erase the current query and type the next of five measured searches together. Results appear only for complete queries. Two emoji in the surrounding orbit follow the leading Moji Moji results. Choosing an example holds it until you press Play. The shortcut loops with the same phrase and top result. Each demo has its own pause control.

The AI section illustrates two situations from the app’s onboarding. These examples are written for the site and make no provider requests. Each of the 22 languages has a sample phrase and three offline matches. The center card shows the selection, with adjacent languages in list order on wider screens. Click a side card, pick a language or use the arrow keys in the list. The build looks up the results and puts them directly in the HTML. The selected-text example uses those same results. The typo, shortcode and Unicode examples in Features also come from the offline dictionary at build time. The browser never loads a dictionary or accepts typed searches.

The first Features card pairs each of the three `kaomojiQueries` in a locale with its top emoji and kaomoji. Choose phrases that return both with sensitive matches disabled. The build reads the face count and the picker’s jump symbol from the kaomoji dictionary and inserts them into the card and FAQ.

## Try it locally

Use Node.js 22 or newer and run these commands from this folder.

```sh
npm ci --ignore-scripts
npm run preview
```

Open [the local preview](preview/index.html) in a browser. Navigation, language switching, comparisons, the launch article and the document reader work offline. The app download and external links require a connection.

For the hosted output, run `npm run build`. This rebuilds the dictionaries and writes the public files into `build/`. To work on copy or design with existing packs, run `npm run render`. Run `node scripts/preview.mjs` after rendering to refresh the file preview. Both output folders are disposable. The root [index.html](index.html) is a local launcher, and [scripts/home.html](scripts/home.html) is the homepage template.

## Check a change

```sh
npm run build
npx playwright install chromium webkit firefox
npm run test:all
```

`npm test` runs the Chromium suite, accessibility checks and publishing checks. The browser tests serve the generated files locally and intercept external requests. They cover the interactive name, the five result sets, automatic rotation, the language gallery, direct downloads, wheel distance, touch and keyboard navigation, quick changes of direction, shortcut playback, blog navigation, the document reader, reduced motion and script-free pages. Publishing checks follow local links and fragments, compare structured data to visible answers and validate every alternate, social card, Atom feed and sitemap URL.

Review the layouts and translation quality separately. Include long queries, narrow screens, right-to-left text and both system appearances. Run `scripts/check` from the repository root as well.

## Publish to GitHub Pages

[Moji Moji](https://mojimoji.dimasike.com/) runs on GitHub Pages. The [Pages workflow](../.github/workflows/pages.yml) publishes pushes to `main` that change `website/` or the workflow itself. Run it manually on `main` to rebuild after a dictionary or app document update. The build tests the triggering commit with Chromium on Ubuntu and uploads only `website/build/`. The publish job uses the `github-pages` environment.

GitHub Pages uses GitHub Actions as its source and `mojimoji.dimasike.com` as its custom domain. Cloudflare’s `mojimoji` CNAME points to `dimamishchenko.github.io` in DNS-only mode. GitHub serves the certificate and enforces HTTPS. The default canonical URL is `https://mojimoji.dimasike.com/`. To test a different HTTPS URL or subdirectory, set `SITE_URL` for both the build and its tests.

Both Download buttons, the software metadata and the free offer point directly to the [latest DMG](https://github.com/DimaMishchenko/moji-moji/releases/latest/download/MojiMoji.dmg). Downloads work without JavaScript. Keep the public asset name `MojiMoji.dmg` across releases. GitHub resolves the latest release, so a new binary alone needs no website deployment. The workflow checks the public download before building.

After a deployment, check the signed-out download, a nested article, a localized comparison and the language gallery on the live site.

## Google Search Console

The [Search Console property](https://search.google.com/search-console?resource_id=https%3A%2F%2Fmojimoji.dimasike.com%2F) covers the HTTPS site in all languages. Keep [Google’s verification file](assets/google2e9659051dd31ae9.html) at the root of every deployment so Google can recheck ownership. The [sitemap](https://mojimoji.dimasike.com/sitemap.xml) lists the published pages across all locales.

## Website analytics

The shared [site script](site.js) loads Cloudflare Web Analytics once per page on `https://mojimoji.dimasike.com`. The dashboard lists the hostname under **Web Analytics** with **JS Snippet installation**. The public site identifier in the script belongs to this hostname. The local preview, test domain and other origins skip analytics. The browser test intercepts the production script request and never sends analytics to Cloudflare.

## Update the footer documents

The build reads the English Help, Privacy Policy, Terms of Use and the Sentry and Sparkle licenses directly from [the app’s resources](../app/Resources). The website adds a short hosting and analytics disclosure before the Mac privacy policy. The publishing checks compare the app text and downloadable notices with the original files.

The [document renderer](scripts/documents.mjs) converts Markdown to static HTML at build time. The app uses standalone bold lines as section headings. GitHub Pages serves one English page per document. The footer opens the text on demand in a dialog with localized controls. Each link also works directly or with scripting disabled. The offline preview includes the same content in templates because browsers restrict requests between local files.

The Licenses page includes the app’s Apache license, dictionary attribution, each data source’s terms, Sparkle and GitHub Octicons. The same texts are downloadable in `notices.txt`.

## Add an article

1. Create a lowercase, hyphenated directory under [posts](posts). Its name becomes the permanent URL slug. Keep drafts outside this directory. The build includes every article regardless of date.
2. Copy the [metadata](posts/introducing-moji-moji/post.json) and [English article](posts/introducing-moji-moji/en.json). Set the date as `YYYY-MM-DD` and choose a `launch` or `keys` cover. Write a descriptive title and a short description that stands alone in a search result.
3. Write plain text for the introduction, optional opening paragraph and sections. Give each section a stable ID. A `comparison` section can include the measured results with `"demo": "comparison"`.
4. Add a JSON file for each translation using the codes in [locales](locales), including `zh-Hans` and `zh-Hant`. English is required. Keep section IDs the same across translations to preserve deep links. Publish the launch article in every locale. Subsequent posts appear only in the languages available.
5. Rebuild and test. The blog layout adapts to additional posts. Article links, metadata, feeds and the sitemap update automatically.

## Search and discovery

The primary copy, FAQ answers and comparison table are present in HTML. The footer links to the localized blog. The homepage FAQ and its structured data share the same answers, including the supported languages and how to browse or hide kaomoji. The sitemap includes every published translation and the four document pages. The language switcher retains the current article and section. Each page declares its own canonical URL, available language alternatives, an English fallback, an Atom feed, a large social image and structured data. Filipino uses `fil` for the page and dictionary and `tl` for Google’s two-letter alternate. Both Chinese script variants are explicit.

After publication, submit the generated `sitemap.xml` in Google Search Console and Bing Webmaster Tools. Inspect a homepage, an article and a non-English URL. A crawler reads `robots.txt` at the **host root**. On a project URL, check the account’s root policy separately. The project copy cannot change that policy. On a dedicated domain the generated file allows crawling and advertises the sitemap. Check access for Googlebot, Bingbot and OAI-SearchBot at the host level.

Keep claims grounded in repeatable queries. The app is free and open source under Apache 2.0. The download labels link to the source and the FAQ explains potential charges from optional AI providers. The app metadata includes the free offer and links to the Licenses page. The launch article includes a byline, publication date and five side-by-side search results. Search ranking, rich results and AI citations depend on the receiving service. See [Google’s language guidance](https://developers.google.com/search/docs/specialty/international/localized-versions), [article markup](https://developers.google.com/search/docs/appearance/structured-data/article), [software listing requirements](https://developers.google.com/search/docs/appearance/structured-data/software-app), [sitemaps](https://developers.google.com/search/docs/crawling-indexing/sitemaps/build-sitemap), [robots scope](https://developers.google.com/search/docs/crawling-indexing/robots/create-robots-txt), [AI search guidance](https://developers.google.com/search/docs/fundamentals/ai-optimization-guide) and [OpenAI’s crawler reference](https://developers.openai.com/api/docs/bots).

## Refresh a comparison

Each [locale](locales) supplies its own five queries, responses for the shortcut demo and a local misspelling. The homepage and launch article share the same results. The table shows up to three emoji per picker. The homepage highlights the leading result and carries it into the keyboard demonstration.

1. Edit `examples` and `typo` in the locale’s JSON file. Use natural local phrasing and put a single word third. Each `apple` array records the ordered emoji returned by Apple. Only use an empty array after checking that exact query.
2. Run `swift scripts/check-apple.swift` from this folder on macOS. This development tool calls the system Character Picker’s private emoji search API once per query with the matching language. It first verifies that a local word for cat returns 🐱 with the correct language tag. A missing API, failed control, timeout or changed result fails the check. It requires no screenshots, simulated keystrokes or changes to language settings.
3. Run `npm run build`. The build uses the `emoji` scope of [that language’s offline dictionary](../dictionary/tools/load.mjs) with sensitive matches disabled. This keeps both sides of the comparison limited to emoji, even when the app also finds text symbols. Pick searches with at least three relevant matches that fit the grid. Check the reply against the first emoji.
4. Update the [launch article](posts/introducing-moji-moji) in that language. Its shortcut example uses the second query and the comparison discusses the third. The features section shows the local typo and the standard shortcode `:fire:`. Run `npm run test:all` and refresh the offline preview.

Apple’s emoji search returned no matches for the selected 115 queries on macOS 27.3.1 (26C91) on 28 December 2026. Other OS versions, input languages and Character Viewer’s additional symbol results can differ. The Mac check runs separately from the static build. Visitors receive only the examples and their results.

See [Artwork](Artwork.md) for asset provenance, render instructions and the wallpaper prompt. The site uses system fonts. The build includes the dictionary notices in `notices.txt`.
