# Reading Moji Moji usage statistics

[Signed builds with reporting configured](Releases.md) offer separate switches for crash reports and usage statistics. A person can enable either, both or neither. Setup, shortcut practice, verification launches, and actions in Settings never count. Cloud search has its own settings. Usage statistics never run extra searches.

## Weekly review

In Sentry, select the Moji Moji project and open Explore → Metrics. Use UTC and **sum** the values of the counters below. One sample can contain many actions. Use the same complete Monday–Sunday week for both sides of each ratio. Leave a ratio blank if its denominator is zero. Show the underlying counts when interpreting small samples.

| Question | Calculation |
| --- | --- |
| How many installations were active? | Sum `active.day` over one UTC day, `active.week` over one ISO week, or `active.month` over one calendar month. |
| How frequently did they use the picker? | Sum of `active.day` for the week divided by `active.week` gives mean days of use. |
| How often did an opening lead to an action? | `picker.used` / `picker.open` |
| How often did a supported paste need the Copy fallback? | `paste.fallback` / (`paste.sent` + `paste.fallback`) |
| How many active installations used a feature? | Each weekly `feature.*` count divided by `active.week`. Features overlap. |
| How often did someone choose a cloud result when shown? | `cloud.chosen` / `cloud.shown` |
| How many cloud choices could we compare with local search? | `cloud.compared` / `cloud.chosen` |
| How often was the chosen emoji missing from completed local results? | `cloud.exclusive` / `cloud.compared` |

These are estimates for participating installations. Reinstalling, resetting preferences, or using several Macs can change the counts. Shipping a new version can change participation. Keep GitHub DMG downloads separate because the website and Sparkle updates use the same release asset. Use Sentry Issues for crashes and freezes. Their reporting population differs from the usage population.

## Counting rules

- An installation becomes active on a successful picker copy or a dispatched paste command. A recipient can ignore that command. Launching at login, opening the picker, canceling a copy or receiving cloud suggestions alone cannot make it active.
- One visible opening contributes at most one `picker.used`, even after repeated copies. The opening and its outcome belong to the day the picker opened. Activity belongs to the day of the action. Outcomes after midnight wait for the next daily batch and keep the opening date.
- A failed eligible paste counts once when Copy is offered. Unsupported targets, missing originals, superseded requests, and individual retries are excluded. Completing a fallback copy can still make the opening useful.
- Weekly actions count once each for `feature.emoji`, `feature.symbol`, `feature.sticker`, `feature.genmoji`, `feature.favorites`, `feature.recents`, and `feature.copy_image`. Copying an emoji as an image from Favorites can contribute to three features.
- `feature.cloud` counts active installations that saw a selectable cloud suggestion that week. The suggestion and the qualifying action may occur in different openings. A configured account or pending request alone never counts.
- `cloud.shown` counts openings with a visible row of selectable cloud suggestions. `cloud.chosen` counts openings with a selection or explicit copy request from a cloud row. Only the first cloud choice in an opening contributes to the comparison. A selection also establishes visibility.
- `cloud.compared` requires all candidate local dictionaries for that search to have finished successfully. `cloud.exclusive` means the same emoji family was absent from those local results. Variants share a base. The same emoji chosen from the local row is a local choice. This comparison measures availability in the picker. It cannot prove a cloud suggestion improved the outcome.

## Privacy and timing

The [counter list](../AppSources/System/UsageStatistics.swift) is closed. Period markers, feature flags and daily totals live in local preferences. A batch is submitted after midnight UTC or on a later launch. Each batch keeps the app version that recorded it, including across updates. Active and weekly feature counts belong to the first qualifying version in the period. Sum across versions for the full audience.

Moji Moji only hands totals from the previous two UTC days to the Sentry SDK. A later action can still count toward the current week and month. Once handed off, the SDK can retry delivery from its offline queue. Changing either sharing choice clears that shared queue. Turning usage sharing off also clears pending daily totals and stops outstanding picker actions from contributing.

The [SDK filter](../AppSources/System/Diagnostics.swift) accepts only positive counters with approved names and a UTC end-of-day timestamp. It replaces trace IDs, strips spans and device and user attributes, and permits only a validated app release as an attribute. Sentry sees network connection metadata. See the [privacy policy](../Resources/PrivacyPolicy.md) for what each switch covers.

[Sentry retains application metrics for 30 days](https://docs.sentry.io/security-legal-pii/security/data-retention-periods/). To preserve longer history, record aggregate totals before expiry. For a 31-day month, save partial sums of `active.month` over disjoint date ranges and add them. Daily or weekly active counts cannot be added to recover unique monthly installations.
