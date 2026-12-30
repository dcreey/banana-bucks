# BananaBucks

A trip budget you share with friends, in any currency. An iPhone app by Riva Reed.

Part of [Useful AI Lab](https://usefulailab.org/projects/bananabucks).

Free, no account, no server, no ads.

## What it does

- **Any currency:** expenses are converted with free exchange rates cached on the phone, so saving one never waits on the network.
- **Share a trip:** friends on the same trip see each other's expenses through iCloud.
- **Spread costs:** spread a flight or hotel across every day of a trip, and set up daily, weekly or monthly repeating expenses.
- **Place stories:** when a week closes, the trip gets a short piece of real history about a place you visited, from Wikipedia.
- English and Spanish.

## Costs nothing to run

The app must never cost money to keep running: no servers, no paid APIs (AI models included), nothing with metered pricing. It uses SwiftData, CloudKit (iCloud), Apple's on-device translation, a free exchange-rate feed and Wikipedia's public API. See [CLAUDE.md](CLAUDE.md).

## Build

Requires Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
xcodegen generate
open Spend.xcodeproj
```

Unit tests, on a Mac without a simulator: `swift test`.

iCloud sync and sharing need an Apple Developer account with the iCloud capability.

## License

[MIT](LICENSE), © 2026 Riva Reed.
