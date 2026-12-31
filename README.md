<h1 align="center">
  <a href="https://mojimoji.dimasike.com/">
    <picture>
      <source media="(prefers-reduced-motion: reduce)" srcset=".github/assets/moji-moji-still.webp">
      <img src=".github/assets/moji-moji.webp" width="100%" alt="In Moji Moji, type “movie night” for 🍿, “brithday” for 🎂 or “ship it” for 🚀">
    </picture>
  </a>
</h1>

<p align="center">
  <img height="19" alt="macOS 26+ on Apple silicon" src="https://img.shields.io/badge/macOS_26%2B-Apple_silicon-ffcf38?style=flat&labelColor=25232e">
  <a href="https://github.com/DimaMishchenko/moji-moji/releases/latest">
    <img height="19" alt="Latest release" src="https://img.shields.io/github/v/release/DimaMishchenko/moji-moji?display_name=tag&label=Latest%20release&color=ffcf38&labelColor=25232e">
  </a>
</p>

<p align="center">
  <strong>A free, open-source emoji picker for Mac.</strong><br>
  Search emoji, text symbols and kaomoji offline in 22 languages.
</p>

<p align="center">
  <a href="https://github.com/DimaMishchenko/moji-moji/releases/latest/download/MojiMoji.dmg">
    <img src=".github/assets/download.svg" alt="Download for Mac" width="238" height="54">
  </a>
</p>

## Search

Press <kbd>⌃ Control</kbd> <kbd>⌘ Command</kbd> <kbd>Space</kbd> and type a word or phrase.
If you’ve already selected text, Moji Moji uses it as the search query.
Choose a result with the arrow keys and press <kbd>Return</kbd> to insert it.

<p align="center">
  <img src=".github/assets/nailed-it.webp" width="640" alt="For “nailed it”, Apple’s emoji picker returned no matches. Moji Moji found 🎯 ✅ 💯 😎 👌 🙌 🎉 💥 👏 🏆."><br>
  <em>English emoji search on macOS 27.3.1 with AI suggestions off.</em>
</p>

Search handles typos like `brithday` and works across languages.
`coffee`, `Kaffee`, `café` and `コーヒー` all find ☕ without changing settings.

Find over 4,000 **kaomoji and ASCII faces** by mood, gesture or slang. Matching emoji appear first. Press <kbd>⌘</kbd> <kbd>2</kbd> to jump to kaomoji or <kbd>⌘</kbd> <kbd>1</kbd> to go back to emoji.

<p align="center">
  <code>idk</code>&nbsp;→&nbsp;🤷&nbsp;<code>¯\_(ツ)_/¯</code> &nbsp; &nbsp;
  <code>ASCII&nbsp;smile</code>&nbsp;→&nbsp;😊&nbsp;<code>:)</code>
</p>

Clear the search and click **(ツ)** or scroll past Flags to browse. Your favorite and recent faces come first.
Kaomoji are on by default. Turn off **Show kaomoji** in Settings → General → Picker to skip loading them.

## Features

🔍 **Offline search** · Find emoji by name, shortcode (`:fire:`) or code point (`U+1F60E`).

💬 **AI suggestions** · Describe a situation and get matching emoji from ChatGPT, OpenAI or Anthropic.

⌘ **Text symbols** · Search for `cmd` to find ⌘ or `bullet point` to find •. Emoji appear first when both match.

⭐ **Favorites** · Save emoji you use often and browse recent picks.

👋🏽 **Skin tones** · Hold an emoji to see variants or choose a default skin tone in Settings.

🖼️ **Copy as image** · Copy an emoji as a transparent PNG with <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>C</kbd>.

🎨 **Stickers and Genmoji** · Search your stickers by name or create Genmoji with Apple Intelligence.

⌨️ **Keyboard shortcuts** · In the picker, press <kbd>⌘</kbd> <kbd>,</kbd> for Settings or <kbd>⌘</kbd> <kbd>/</kbd> for everyday shortcuts. Expand a group or search by action or key. Replay the guided practice from **Settings → General → Onboarding → Replay**.

🎞️ **GIFs and online stickers** · In [builds with KLIPY](app/Documentation/Releases.md#optional-gifs-and-online-stickers), click the button beside search or press <kbd>⌘</kbd> <kbd>3</kbd> for GIFs and <kbd>⌘</kbd> <kbd>4</kbd> for stickers. Visible previews play automatically unless Reduce Motion is on. Your typed search follows you. Clear it for Trending or press Escape to return to emoji. Turn off **Show GIFs and online stickers** in Settings → Stickers & GIFs to hide the button and revoke access.

Searches stay on your Mac by default. If you enable AI suggestions, your provider can receive selected text and edits before you press Return. After you choose **Browse KLIPY**, opening GIFs or online stickers sends KLIPY your typed search and subsequent edits. Text automatically filled from another app stays out of KLIPY searches.
