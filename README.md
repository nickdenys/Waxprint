<p align="center">
  <img src="docs/images/logo.png" alt="Waxprint logo" width="128">
</p>

<h1 align="center">Waxprint</h1>

<p align="center"><strong>Find the exact Discogs release of a vinyl record in about a minute.</strong></p>

Popular albums have hundreds of vinyl versions on Discogs, and picking the one on your shelf means comparing runout codes, countries, and labels by hand. Waxprint does that comparison for you. Scan the barcode, or start from the catalog number or artist and title, then answer a few short questions by voice or tap. Once one release is left, open it in the Discogs app or add it to your collection with its condition and notes.

It's a personal iPhone app, installed through TestFlight. It has no server: the phone talks to Discogs directly.

<p align="center">
  <img src="docs/images/start.png" alt="Start: scan a barcode or search by catalog number or artist and title" width="200">
  <img src="docs/images/question.png" alt="A question: where was this pressing made?" width="200">
  <img src="docs/images/match.png" alt="The match, with the answers that led to it" width="200">
  <img src="docs/images/add.png" alt="Add to collection with folder and condition" width="200">
</p>

## How it works

1. **Find the candidates.** A barcode search usually returns a few releases. A catalog number or an artist and title can return hundreds.
2. **Ask the question that splits them best.** Plain Swift code (the narrowing engine) keeps the list of possible releases and picks the detail that divides it most evenly: country, label, year, vinyl color, pressing plant, or the runout code etched near the label.
3. **Stop at one, or show what's left.** The app never guesses. If Discogs' data can't tell the last releases apart, it shows them side by side so you can pick.

## Status

Barcode scanning, narrowing by tap, and adding to the collection work on the iPhone. Voice answers and starting without a barcode are built but still being tested. The [backlog](docs/backlog.md) has the details per slice.

## Getting started

You need a Mac with Xcode 27 and the iOS 27 simulator. The app uses no third-party packages, so there is nothing to install.

1. Open `Waxprint.xcodeproj` and run the `Waxprint` scheme on an iPhone simulator.
2. Create a Discogs personal access token (Discogs → Settings → Developers) and paste it into the app's Settings. The token is stored in the Keychain.

Debug builds also read a `DISCOGS_TOKEN` environment variable when the Keychain has no token:

```sh
SIMCTL_CHILD_DISCOGS_TOKEN=… xcrun simctl launch booted com.nickdenys.waxprint
```

To see any screen without a token, launch a debug build with `-demo` and a board name, such as `-demo GMatch` or `-demo GQuestion-light`. The boards and their fixture data are in [`Waxprint/Debug/Demo.swift`](Waxprint/Debug/Demo.swift). The screenshots above come from it.

The simulator has no microphone, so voice only works on a real iPhone.

## Tests

```sh
xcodebuild test -project Waxprint.xcodeproj -scheme Waxprint \
  -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO
```

The tests run offline against saved Discogs data for 20 test records from my own collection, the hardest albums in it, with 100 to 778 vinyl versions each. `scripts/fetch-testdata.sh` downloads that data again (it needs `DISCOGS_TOKEN`).

## Project layout

| Folder | What's in it |
| --- | --- |
| `Waxprint/Narrowing` | The narrowing engine, the runout matcher, and the question, match, and comparison screens |
| `Waxprint/Discogs` | The Discogs client and the throttle that keeps it under 50 requests a minute |
| `Waxprint/Voice` | Speaking questions and listening to answers |
| `Waxprint/Collection` | Adding a release to the collection with condition and notes |
| `Waxprint/Design` | The Groove design system: colors, type, and shared parts |
| `Waxprint/Debug` | Demo boards for screenshots, debug builds only |
| `WaxprintTests` | Unit tests and the saved Discogs data in `TestData` |

New files in `Waxprint/` and `WaxprintTests/` join their target automatically.

## Documents

Read these before changing how the app behaves. The design's ADRs (architecture decision records) are binding unless I change them.

- [PRD](docs/prd.md): the problem, goals, scope, and research.
- [Design](docs/design.md): the architecture and its six ADRs.
- [Backlog](docs/backlog.md): the setup checklist, the build slices, and the 20 test records.

## Stack

- SwiftUI, iOS 27 minimum, no third-party packages, no backend.
- [Discogs API](https://www.discogs.com/developers) with a personal access token.
- VisionKit for barcodes, and Speech (`SpeechAnalyzer`) for voice.
