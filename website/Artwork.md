# Moji Moji website artwork

## The two pickers

The Moji Moji examples show the [GIFs and stickers icon](../app/Resources/Assets.xcassets/OnlineStickers.imageset/OnlineStickers.svg) from the app next to Genmoji. Small comparison windows hide both controls to make room for the query. These are illustrations. The website makes no KLIPY requests.

[panels.mjs](scripts/panels.mjs) and [style.css](style.css) recreate the compact Character Viewer and Moji Moji as live layouts with matching queries in the page’s language. Both windows use the same bounds, field height, grid scale and category baseline. Apple’s field uses the full row. An empty result uses the site language’s translation of “No results”. Text and emoji use the visitor’s system fonts. The example and its ordered results come from [the localized examples](locales) and the [offline engine](../dictionary/tools/load.mjs). The [verification steps](README.md#refresh-a-comparison) require no photography or screen recording.

The same components draw the two comparison windows, the shortcut sequence and the browse example. The comparison uses the system emoji font and a single reusable [category strip](assets/studio/categories.webp). The [strip generator](artwork/categories.swift) uses AppKit to render the twelve full-size symbols used by the app. It fails if the authoring Mac lacks a symbol. Only the lossless WebP strip ships with the website. Both pickers use the same dark surface and white symbols. The [small Genmoji control](assets/studio/genmoji.png) appears only in Moji Moji views and comes from [the app catalog](https://github.com/DimaMishchenko/moji-moji/blob/v0.1.0/app/Resources/Assets.xcassets/NativeGenmojiResting.imageset/Genmoji-Resting-Dark@3x.png). The hand on the skin tone keycap is a native text glyph capped at 68 CSS pixels and 46 on high-density phones. This keeps it close to the built-in emoji font’s resolution. The surrounding messages and keycaps use text and CSS. The examples on other operating systems keep their Unicode values but can look different.

The AI section uses the app’s [ChatGPT mark](assets/chatgpt.svg), copied from [the release catalog](https://github.com/DimaMishchenko/moji-moji/blob/v0.1.0/app/Resources/Assets.xcassets/ChatGPTMark.imageset/chatgpt-button-black-21.svg), and the Anthropic path from [the onboarding provider list](https://github.com/DimaMishchenko/moji-moji/blob/v0.1.0/app/AppSources/Onboarding/Cloud/OnboardingCloudView.swift). Speech bubbles and the stack of language examples follow the corresponding onboarding steps. Both use system emoji.

The GitHub mark comes from [Octicons](https://github.com/primer/octicons/blob/main/icons/mark-github-24.svg). The build adds the [MIT license](assets/octicons-license.txt) to the published notices.

## Reaction loops

The GIF tab uses short excerpts from four animal clips on Wikimedia Commons. [Cat Jumpscare](https://commons.wikimedia.org/wiki/File:Cat_Jumpscare.webm), [Cute Colorful Bird on Walking on Ledge](https://commons.wikimedia.org/wiki/File:Cute_Colorful_Bird_on_Walking_on_Ledge.webm) and [Miss Oreo](https://commons.wikimedia.org/wiki/File:Miss_Oreo_%28O-Dog%29.webm) are CC0. [The owlet](https://commons.wikimedia.org/wiki/File:Owl_circling_its_head_repeatedly.gif) is public domain footage from the U.S. Geological Survey. The site includes [creator credits and changes](assets/reaction-credits.txt) in Licenses and the downloadable notices. KLIPY powers the Mac app’s search. The website ships its own examples and makes no KLIPY requests.

The [clip encoder](artwork/animal-clips.mjs) crops the footage for the two tile shapes, adjusts timing and color, and picks a still for each loop. To regenerate the WebP files, save the four originals in one folder using the filenames in the script. From the website folder, run `node artwork/animal-clips.mjs /path/to/originals` with FFmpeg built with libwebp.

The Stickers tab shows four animated stickers by [Fah Swe Tools](https://fahswetools.com/media/3d-stickers#license). The [credits](assets/reaction-credits.txt) link to each design and its separate license. For the [sticker encoder](artwork/stickers.mjs), download the WebM and PNG versions into one folder with the base names `mishu-cool`, `rumi-love-you`, `pakhi-rock-on` and `mishu-busy-typing`. Run `node artwork/stickers.mjs /path/to/originals` with FFmpeg built with libvpx and libwebp. The site uses transparent animated WebP files and matching stills for Pause and Reduce Motion.

The site build reads the finished files in [assets/reactions](assets/reactions). Run `npm run render` after changing either set.

## Presentation

The original landing page’s [interactive wordmark](wordmark.js) pairs two pointing hands with the four emoji in the app icon. They all use the visitor’s system emoji font. The build bundles the animation into the homepage script and skips the old individual PNGs.

The [onboarding views](https://github.com/DimaMishchenko/moji-moji/tree/v0.1.0/app/AppSources/Onboarding) inspire the keyboard sequence. The header, opening and footer share the [full app icon](assets/studio/icon.webp). [motion.js](motion.js) tracks the visible section and carries the selected example into the keyboard demonstration.

[Orbit](orbit.js) positions native emoji with separate layouts for wide and narrow screens. The build renders the first arrangement directly into the page. The same elements then move between sections, and two of them reflect the comparison’s current results. The background uses CSS for light, orbital paths and depth. Reduced motion keeps the section layouts and removes drift, pointer response and transitions.

The blog and launch article use the same dark palette, orbital paths and system emoji. Their cover shows [the local dictionary’s first six matches](scripts/site.mjs) for the example in that translation. HTML and CSS draw the picker and its leading emoji. The launch article also includes each locale’s five comparisons in a static table.

Each guide has an optional 1200 × 630 WebP illustration for the blog index. It can also appear beside the article title when that space has no interactive example. The first collection pairs illustrations built with CSS, vector shapes, system fonts and emoji with separate sharing images that include the headline and app identity. The title and summary remain text in HTML. The launch article keeps its localized picker.

## Article examples

Capture only Moji Moji windows from a disposable verification profile. Keep the search, result order and menu wording intact. The picker and shortcut setting come from the running Mac app. The English examples use captured context menus. Translated menu callouts use the labels and order read from the app’s actual menu items. The rocket on the slides comes from its transparent PNG export. The conversations, documents, slides, keyboard highlights and email subjects are illustrations written for the guides. They contain no personal messages or account data.

The silent walkthroughs use the app’s actual search view and result cells. Scripts enter the search, activate a result and apply it to a disposable Mac text field. The calendar, conversation, project table and mail layouts are sample documents. Keyboard cues are illustrations. No third-party service or live account is involved. Keep the answer and each action in the article text. Show the still until the reader starts playback. The other searches remain available through native controls with scripting disabled.

The [private review process](README.md#illustrate-a-guide) embeds the examples in the offline reader. Only the files used by a released article are copied into its public directory. Each guide has a localized 1200 × 630 JPEG for sharing previews and structured data. Other articles use the keyboard or site image.

## Earlier laptop artwork

The earlier laptop, ribbon and wallpaper stay in the source artwork only. The site build omits these assets.

[studio.py](artwork/studio.py) builds the silver laptop, screen, keyboard, camera and lighting. The original image was rendered using Blender 4.1.1 and Cycles on macOS with a transparent background. For a fresh render, run the following from the website directory on a Mac with Blender, cwebp, avifenc and Swift. The regular site build uses finished assets and needs none of these tools.

```sh
blender=/Applications/Blender.app/Contents/MacOS/Blender
"$blender" -b -t 5 --factory-startup --python-exit-code 1 --python artwork/studio.py -- --cpu
node artwork/encode.mjs
```

[encode.mjs](artwork/encode.mjs) converts one render into a [small WebP](assets/studio/small.webp), a [large AVIF](assets/studio/laptop.avif) and its [WebP fallback](assets/studio/laptop.webp). The same script produces the [small app icon](assets/studio/icon.webp), and refreshes the category strip. To update the Genmoji control, copy the dark 3× PNG from the linked app catalog to `assets/studio/genmoji.png`.

## Ribbon

[The Blender scene](artwork/ribbon.py) sweeps six rounded strips around one twisted path. The model uses an orthographic camera, softboxes and a transparent background. The earlier layout used an [AVIF](assets/studio/ribbon.avif) and [WebP fallback](assets/studio/ribbon.webp).

To reproduce the 2240-pixel artwork, run these commands from the website folder.

```sh
mkdir -p tmp
blender=/Applications/Blender.app/Contents/MacOS/Blender
"$blender" -b -t 5 --factory-startup --python-exit-code 1 --python artwork/ribbon.py -- --out tmp/ribbon.png
avifenc --yuv 444 -j 4 -q 60 --qalpha 83 -s 6 tmp/ribbon.png assets/studio/ribbon.avif
cwebp -quiet -q 81 -m 6 -sharp_yuv -alpha_q 90 tmp/ribbon.png -o assets/studio/ribbon.webp
```

## Wallpaper

The [valley wallpaper](assets/studio/valley.webp) is an original 1586 × 992 landscape made with OpenAI’s built-in image generation tool, `image_gen`. It was encoded with cwebp at quality 94. It appears only on the rendered laptop display. The source wallpaper stays out of the published site.

### Final generation prompt

```text
Create a single ultra high definition wide cinematic photograph to use as an original premium desktop wallpaper on a Mac. 16:10 landscape. A high vantage point in the Californian Sierra above a vast valley in blue hour just after sunset. An extraordinary luminous velvety cascade of smooth low fog flows like a river between sharply defined islets of dark pine forest, from a far opening at center toward the lower edge. At the distant left and right edges are warm coral-lit sculptural granite cliff faces, the right cliff is taller, a scattering of very fine tall black pines and ledges silhouetted around the lower corners. A thin long band of glowing apricot, coral and honey on the horizon, compelling ethereal fading mountain layers, and a rich deep ultramarine blue sky at the top fading through periwinkle, dusty pink and warm cream toward the horizon. Aim for an iconic, eye-wateringly beautiful, simple graphic landscape with real fine detail, spacious, natural photographic texture, rich dynamic range, soft rich colors and believable atmosphere. Emphasize strong diagonal shapes leading the eye into the mist. Keep the wide central and upper field simple and quiet, uncluttered for interface elements added later, most of the sunlit cliffs and texture should live toward the left/right edges. The horizon should be 48 percent down. Dark blue-black foreground extends across the bottom. Camera level. An art-directed professional long-exposure landscape photo, almost abstract in its sculptural serenity. No typography or lettering, no icons, no emoji, no UI, no desktop equipment, no people, no logos, no sun disc, no man-made objects, no watermarks, no lens flare. Photographic, not vector or painterly.
```

## Site and sharing

The [application icon](assets/moji-moji.png) and [favicon](assets/favicon.png) came from the project. The [sharing cards](scripts/cards.mjs) use Orbit, the app icon and keyboard symbols. Run `npm run cards` after building the site with Chromium and FFmpeg (libx264) installed. It captures the [home card](assets/share.png), [launch card](assets/launch.png) and [shortcut card](assets/keys.png) at 1200 × 630.

The homepage offers the [wordmark animation](assets/share.mp4) as Open Graph video. The still shows the heart halfway through the same animation. The regular site build copies both assets and the covers used by published articles.
