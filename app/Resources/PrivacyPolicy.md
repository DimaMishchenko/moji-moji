**Moji Moji for Mac · 31 December 2026**

I’m Dimasike, the developer of Moji Moji. You can email me with privacy questions or requests.

[dimasike.dev@gmail.com](mailto:dimasike.dev@gmail.com)

**What stays on your Mac**

Keyword search works offline and uses your language and keyboard preferences to rank matches. You don’t need a Moji Moji account. Moji Moji doesn’t send your searches to me. It keeps recent cloud results in memory for reuse and doesn’t save a history of typed queries to disk.

Accessibility access lets apps read and change content in other apps. Moji Moji uses it to find the focused field, position the picker and insert your choice. When you open the picker, Search selected text can fill the search field with text selected in another app. This is on by default. Turn it off in **Settings → General**. You can revoke the app’s access in macOS System Settings → Privacy & Security.

To paste, Moji Moji can temporarily read and replace your clipboard. It keeps a copy in memory to restore it when possible. Restoration can fail. Copy deliberately replaces the clipboard. Clipboard managers and receiving apps can retain what you share.

**GIFs and online stickers**

Moji Moji asks before connecting to KLIPY. Once you choose **Browse KLIPY**, opening GIFs or online stickers sends the search you typed in the picker. If the picker opened with selected text from another app, online search starts empty. Empty searches load Trending. The setup walkthrough never contacts KLIPY.

KLIPY receives your IP address, language and region, requests for previews and selected images, and edits to online searches after a short pause. Changing between GIFs and stickers repeats the current search. Requests can start before you press Return.

Moji Moji doesn’t send KLIPY your personal stickers or a user ID. Online results stay out of your library, recents and offline storage. To hide the button and revoke access, turn off **Show GIFs and online stickers** in **Settings → Stickers & GIFs**. Turning it back on restores the first-use prompt.

[KLIPY privacy policy](https://klipy.com/support/privacy-policy)

**Optional reports and statistics**

You can share crash and freeze reports, usage statistics, both or neither. Both switches start on during first-time setup. Sharing begins only for the options you confirm with **Share and continue** or enable in **Settings → General**. To skip both, switch them off and choose **Continue**. Earlier permission to send crash reports doesn’t enable usage statistics.

**Crash and freeze reports** help me find and fix bugs. macOS can deliver a report later, including on the next launch. Moji Moji discards reports dated before you opted in.

Reports include the time and type of problem, a random report ID, app and macOS versions when available, and a stack trace with code addresses and binary identifiers. Sentry can link reports prepared during the same app run through a random trace ID. It changes when the app restarts.

Reports exclude your searches, selected text, clipboard contents, account details, credentials, screenshots and logs. Moji Moji sends no persistent user or device ID with the report.

**Usage statistics** help me see how often the picker is useful and where pasting needs work. Your Mac counts picker openings, openings that lead to a copy or paste command, paste commands sent and attempts that need a Copy fallback. It also counts active days, weeks and months and weekly use of emoji, symbols, stickers, Genmoji, Favorites, Recents, Copy as Image and cloud search.

If you use cloud search, Moji Moji counts how often cloud suggestions appear and how often you choose one. It compares the choice with completed local results on your Mac to count suggestions available only from the cloud. Sharing statistics never turns on cloud search or makes extra searches.

Moji Moji sends daily totals with the UTC date and app version when available. It keeps period markers on your Mac to avoid counting the same installation twice. Totals can be sent after midnight or on a later launch. They contain no search text, individual emoji or items, clipboard contents, recipient apps, account details or persistent user or device ID. Each counter has a fresh random transmission ID.

**Storage and control**

Sentry stores reports and statistics in the EU. It sees your IP address when connecting. I’ve disabled IP address storage in reports. Sentry may process some data outside the EU under its data processing agreement. Sentry keeps usage statistics for 30 days and error events for 30 days on the Developer plan or up to 90 days on higher plans.

If you’re offline, Sentry’s software can queue reports and totals on this Mac for later delivery. You can withdraw either permission at any time in **Settings → General**. Changing either switch clears the shared delivery queue. Turning off usage statistics also clears pending daily totals. Data already received expires under Sentry’s retention policy.

[Sentry privacy policy](https://sentry.io/privacy/)

[Sentry data retention](https://docs.sentry.io/security-legal-pii/security/data-retention-periods/)

[Sentry data processing agreement](https://sentry.io/legal/dpa/)

**App updates**

Moji Moji uses Sparkle to check GitHub for updates automatically, even if you choose **Keep it local**. GitHub can see your IP address, the time of the request and the versions of Moji Moji and Sparkle. Update checks don’t include your searches, selected text, clipboard contents or cloud credentials.

Automatic installation is off by default. In **Settings → General → Updates**, you can turn on **Automatically install updates** to download updates in the background and install them when you quit. Turning this off leaves update checks on.

[GitHub privacy statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement)

**When you enable cloud search**

Cloud search starts off. If you connect a ChatGPT plan or enable the OpenAI API or Anthropic API, **each enabled provider can receive your search and language after a short pause, before you press Return**. This includes selected text, partial searches and edits. One search can lead to several requests. Avoid selecting or typing sensitive information while cloud search is on.

Requests go directly to the provider with the chosen model and authorization. The provider can also see your IP address and request times. The app doesn’t attach your clipboard, surrounding document, recents or sticker files to search requests. Anything you put in the search field can be sent.

Signing in, verifying a key, fetching model lists and managing access also contact the provider. To check a new key, the app asks the provider to count tokens in a single period (.). ChatGPT sign-in uses your browser and a local callback. OpenAI receives a persistent random installation identifier. Your Mac stores credentials in Keychain and can retain your email, account identifiers, key fingerprints and model preferences.

The provider’s terms, privacy policy and your account or organization settings govern its processing. Retention and use can differ between a ChatGPT plan and an API account.

[OpenAI privacy policy](https://openai.com/policies/privacy-policy/)

[OpenAI API data controls](https://developers.openai.com/api/docs/guides/your-data)

[Anthropic privacy policy](https://www.anthropic.com/legal/privacy)

[Anthropic API retention](https://privacy.claude.com/en/articles/7996866-how-long-do-you-store-my-organization-s-data)

**Your controls**

Choose **Keep it local** during setup or switch providers off in **Settings → Search** to stop future cloud searches. Saved credentials remain available if you enable search again. Use **Remove Key** to delete a saved key from this Mac. Revoke the key with its provider to invalidate it.

For ChatGPT, **Sign Out** ends the local session. **Remove Account** also forgets the saved account. To withdraw provider access, open ChatGPT → Settings → Security and login → Login connections → Sign in with ChatGPT, choose Moji Moji and use Disconnect if available. Local actions cannot recall requests already sent. Contact the provider about data it holds.

[ChatGPT connection controls](https://help.openai.com/en/articles/20001542-using-your-chatgpt-plan-in-other-apps-and-sites)

**Saved items and sharing**

Your Mac stores preferences, favorites, up to 64 recent selections with counts and dates, and imported items with their names and original data. Use **Settings → General → Recents → Clear** and remove saved stickers and Genmoji from their libraries in Settings. Copies can remain in library recovery files and Mac backups. Deleting the app alone may leave these files, preferences and Keychain entries.

Creating Genmoji passes your prompt to macOS. Converted image stickers use a generic description. Original files, including animated GIFs, and native glyphs can carry embedded details such as comments or descriptions to other apps.

[Apple’s privacy policy](https://www.apple.com/legal/privacy/)

**Contact and your rights**

If you contact me, I use your address, message and attachments to reply and resolve the issue. I keep correspondence as needed for that purpose and any legal obligations. I use Gmail for email. GitHub issues and posts on X may be public. Never send keys or private search text. These services may process data in other countries under their own privacy policies.

[Google privacy policy](https://policies.google.com/privacy)

[X privacy policy](https://x.com/en/privacy)

Where European data protection law applies, I handle support requests based on my legitimate interest in providing support or to meet a legal obligation. You can request access, correction, deletion, restriction or portability of data I hold, object to processing or withdraw consent where applicable. You may also contact your local data protection authority. Email me using the address above.
