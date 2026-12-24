# CamposTV for iPhone and iPad

A native SwiftUI player for Xtream providers. No accounts, no server, no analytics. It ships with no channels and no server addresses.

- Xcode 16 or later, iOS 17 or later
- One dependency, fetched by Xcode: VLCKit 3.6.0 (about 780 MB to download), used only for formats AVPlayer can't open

## Status

**This has never been compiled in Xcode or run on a device.** It was written on Linux.

- `Core/` was compiled and tested there against a fake provider.
- `AppModel` and `PlayerModel` were compiled and tested there with scripted video engines.
- The screens and `Engines.swift` were only type-checked, against hand-written stand-ins for Apple's frameworks.

Expect a few small compile errors and some layout fixes on the first run. Real video playback is untested.

## Put it on Adrian's iPhone

He wants this only for himself, so it needs no App Store listing and no review.

1. In Xcode: Integrate > Clone, and paste this repo's address. Open `CamposTV.xcodeproj` and wait for the package to download.
2. Click the blue CamposTV icon > Signing & Capabilities, and pick your team. Change the bundle identifier if Xcode says it's taken.
3. On developer.apple.com > Devices, register the iPhone identifier (UDID) Adrian sends you.
4. Set the destination to Any iOS Device, then Product > Archive.
5. Distribute App > the option for registered devices (ad hoc). Export, and send Adrian the .ipa. He installs it from his Mac with Apple Configurator, or in Finder by dragging it onto his iPhone.

It works until the provisioning profile expires, one year at most.

TestFlight also works: add him as a user on your App Store Connect team and use **internal** testing. No beta review, but each build lasts 90 days. External testers and the App Store both go through review.

Want to look first? Press Run with any iPhone simulator and choose "Look Around with a Demo". No login needed. It plays Apple's public test stream.

Check on a real phone: demo video, a live channel, an MP4 movie, an MKV movie, resume, next episode, picture in picture, AirPlay, rotation.

## Cloud build

Every push builds the app on a GitHub Mac and takes demo screenshots (Actions tab > Build > result). In a private repo this uses the monthly Actions allowance.

## Before any public release

- **Guideline 5.2.2:** an app that shows content from a third-party service needs permission from that service, and Apple can ask for proof. Don't put a provider's address or login in the app, the screenshots or the review notes unless that provider is licensed.
- **Streaming pages:** remove `Services.swift` and `ServiceView.swift` first. The names are nicknames, but each page still stands for a real company's service, so new labels don't settle guidelines 5.2.1, 5.2.2 or 4.1.
- **Guideline 5.2.1:** `Holidays.json` names real shows and movies. They only appear when they're in the user's own library, but don't use them in screenshots or the description.
- `NSAllowsArbitraryLoads` is on because users type their own server address and many providers only offer http. Apple asks for a reason.
- VLCKit is LGPL 2.1. It's credited in Settings > Licenses. Check that you're happy with the terms.
- Export compliance: answer Apple's encryption question yourself. VLCKit includes its own TLS code.
- You'd also need a privacy policy, a support page and screenshots.

## Where things are

| Folder | What's in it |
| --- | --- |
| `Core` | Provider client, title cleanup, library, search, local stations, holidays, saved state. Foundation only |
| `App` | App state, Keychain and files, pictures |
| `Player` | `PlayerModel` picks an address, reconnects and saves your place. `Engines` wraps AVPlayer and VLCKit |
| `Screens` | SwiftUI |

`PlayerModel` never opens two connections at once, because many providers allow only one.
