# FaithLock — factual source of truth

Versioned factual registry for the SEO site. Public copy may use only claims marked VERIFIED, and must preserve the wording and scope below. Unknown or paywall-dependent details stay unclaimed.

Last verified: 2026-12-23 (pricing and unlock method); 2026-10-23 (everything else)

## Primary sources

| Source | URL | Scope |
|---|---|---|
| Apple App Store listing | https://apps.apple.com/us/app/faith-lock-bible-prayer-focus/id6754208209 | Product name, seller, availability, supported devices, minimum OS, description, feature copy, and current rating/review count |
| Apple iTunes Lookup API | https://itunes.apple.com/lookup?id=6754208209&country=us | Machine-readable verification of the same listing; excludes the homonymous app id6786329834 |
| Official product site | https://www.getfaithlock.com/ | Product positioning and public feature descriptions |
| SEO site privacy page | https://www.getfaithlock.com/privacy | Site-published privacy notice; do not infer stronger privacy claims than the page states |
| SEO site terms page | https://www.getfaithlock.com/terms | Site-published subscription, cancellation, and limitation terms |

## Verified claims

| Claim | Allowed wording / scope | Evidence |
|---|---|---|
| Product identity | “Faith Lock: Bible Prayer Focus” is the App Store listing name; “FaithLock” is the product brand used by the official site. | App Store listing; official product site |
| Seller | Appbiz Studio, LLC | App Store listing / iTunes Lookup |
| Distribution | The verified listing is free to download and offers in-app purchases. | App Store listing / iTunes Lookup |
| Platforms | The verified listing supports iPhone and iPad. Do not claim Android, macOS, Windows, or cross-platform support. | App Store listing / iTunes Lookup (`features: iosUniversal`, supported devices) |
| Minimum OS | iOS 13.0 or later for the verified listing. | iTunes Lookup (`minimumOsVersion`) |
| Core mechanism | FaithLock is a prayer lock app that blocks selected distracting apps and asks users to read Bible verses and pray before access. | App Store description; official product site |
| Unlock method | The user chooses a Bible verse quiz or a prayer (audio or written), each time or as a saved choice. The quiz is optional: never call it required. It shows a verse, asks for a reflection, then a missing word, and draws on 279 selected verses, not on the full 31,102-verse Bible included in the app. | Owner confirmation 2026-12-23; app 1.0.9 code (`unlock_chooser_screen.dart`, `unlock_flow_service.dart`, `prayer_learning_controller.dart`, `bible_database_loader.dart`) |
| Scheduling | The App Store description lists scheduled lock times for prayer, devotion, work, or family time. | App Store description |
| Progress | The App Store description lists prayer streak tracking and faith insights/stats, including screen time saved and verses read. | App Store description |
| Reminders and presentation | The App Store description lists prayer reminders and dark mode. | App Store description |
| Sync | Cloud sync is described as a Premium feature in the App Store listing. Do not call the product fully on-device or claim that all data stays on-device. | App Store description |
| Pricing | Free to download. Premium is $6.99/week or $39.99/year (US App Store). Do not claim a permanent free tier or list what Premium unlocks without a source. | Amounts: App Store listing, read 2026-12-23. Billing periods: owner confirmation 2026-12-23 |
| Privacy and terms | The site exposes `/privacy` and `/terms`. Link to those pages for policy detail; do not convert policy text into broader “private”, “secure”, or “never tracks” marketing claims. | SEO site privacy and terms pages |

## Not verified / prohibited

- $4.99/week, $24.99/year (former prices), or any other price/billing period than the ones in the Pricing row.
- A 3-day free trial as a current offer.
- Android, Windows, macOS, or generic cross-platform availability.
- iOS 16+ as the minimum OS; the verified listing says iOS 13.0+.
- “All data stays on your device”, “private and on-device”, or equivalent; the listing explicitly describes Premium cloud sync.
- User, download, or community totals such as “100k+” unless independently supplied and dated by the owner.
- “Only app blocker”, “unbreakable”, clinical outcomes, or guaranteed battery percentages.
- The homonymous App Store apps `id6786329834` and `id6756815467`.

## Change protocol

When the App Store listing or official product site changes, update this file first with the retrieval date and source URL. Then update `lib/faithlock-data.ts` and affected public pages in the same change. Keep pricing periods and paywall entitlements unknown when the sources do not state them, and never publish a placeholder such as “not stated in the verified sources” in page copy.
